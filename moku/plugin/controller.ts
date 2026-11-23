/**
 * Runs one board for one notebook: loads it from the board cell, writes it back, turns asks
 * into cells, and keeps cards and cells in step (see {@link reconcile}).
 *
 * React only renders what goes inside the cards (through portals) and the status bar.
 *
 * @module
 */
import { Effect } from "effect";
import { AsyncResult } from "effect/reactivity";
import type * as Notebook from "@moku/core/Notebook";
import type * as Document from "@moku/editor/Document";
import * as Ask from "./ask.ts";
import * as Board from "./board.ts";
import { type CellInfo, codeOf, freshName, reconcile, staleCode } from "./reconcile.ts";
import {
  type Appearance,
  type AskRequest,
  type AskResult,
  type Drawing,
  type EmbedItem,
  Sketcher,
  emptyDrawing,
} from "./sketcher.ts";

/** A card's content element, for React to portal into. */
export interface Card {
  readonly id: string;
  readonly ref: string;
  readonly el: HTMLElement;
}

/** Whether the board has reached the notebook file. */
export type SaveState =
  | { readonly kind: "saved" | "unsaved" | "saving" }
  | { readonly kind: "error"; readonly message: string };

export interface Callbacks {
  readonly cards: (cards: ReadonlyMap<string, Card>) => void;
  readonly save: (state: SaveState) => void;
  /** Something went wrong outside of an ask (running cells, writing the board). */
  readonly problem: (message: string | null) => void;
  /** The board's own light/dark button. */
  readonly appearance: (appearance: Appearance) => void;
  /** A double-click on a card's header. */
  readonly open: (item: EmbedItem) => void;
}

const WRITE_DELAY = 400;
const SAVE_DELAY = 1500;

export class Controller {
  readonly sketcher: Sketcher;
  private readonly registry: Document.Interface["registry"];
  private readonly cards = new Map<string, Card>();
  /** The cards as of the last change, to see what an edit did. */
  private embeds: readonly EmbedItem[];
  /** The board cell's code as last written or read, to tell our writes from others'. */
  private written: string | null;
  private writeTimer = 0;
  private saveTimer = 0;
  private writing = false;
  private applying = false;
  private destroyed = false;
  private readonly unsubscribe: () => void;

  private constructor(
    host: HTMLElement,
    private readonly notebook: Notebook.Interface,
    private readonly document: Document.Interface,
    drawing: Drawing,
    boardCode: string | null,
    appearance: Appearance,
    private readonly callbacks: Callbacks,
    private readonly transport: Ask.Transport,
  ) {
    this.registry = document.registry;
    this.embeds = drawing.embeds;
    this.written = boardCode;
    this.sketcher = new Sketcher(host, {
      drawing,
      appearance,
      fileName: "Drawing",
      onChange: (next) => this.changed(next),
      onAppearanceChange: (a) => callbacks.appearance(a),
      mountEmbed: (item, el) => this.mount(item, el),
      ask: (request) => this.ask(request),
      onEmbedOpen: (item) => callbacks.open(item),
    });
    this.unsubscribe = this.registry.subscribe(document.state, () =>
      this.documentChanged(),
    );
  }

  /** Reads the board cell (if any) and mounts the board in `host`. */
  static async open(options: {
    host: HTMLElement;
    notebook: Notebook.Interface;
    document: Document.Interface;
    appearance: Appearance;
    callbacks: Callbacks;
    transport?: Ask.Transport;
  }): Promise<Controller> {
    const code =
      boardCell(options.document.registry.get(options.document.state))?.code ?? null;
    let drawing = emptyDrawing();
    let problem: string | null = null;
    if (code) {
      try {
        drawing = await Board.decode(code);
      } catch (error) {
        problem = `Couldn't read the board cell, so this is a blank board. ${message(error)}`;
      }
    }
    const controller = new Controller(
      options.host,
      options.notebook,
      options.document,
      drawing,
      problem ? null : code,
      options.appearance,
      options.callbacks,
      options.transport ?? Ask.fetchTransport,
    );
    options.callbacks.problem(problem);
    // Keys (tools, ⌘K) go to the board straight away.
    controller.sketcher.root.focus({ preventScroll: true });
    controller.runOnOpen();
    return controller;
  }

  destroy(): void {
    this.destroyed = true;
    clearTimeout(this.writeTimer);
    clearTimeout(this.saveTimer);
    this.unsubscribe();
    // Don't lose the last few strokes.
    if (this.writeTimer) void this.write();
    this.sketcher.destroy();
  }

  /** Selects a card and asks Claude to fix its error. */
  fix(id: string, error: string): void {
    this.sketcher.setSelection([id]);
    void this.sketcher.ask(`This cell fails with the error below. Fix it.\n\n${error}`);
  }

  /** Brings back a card's cell from the code the board kept. */
  recreate(id: string): void {
    const item = this.sketcher.getEmbeds().find((e) => e.id === id);
    if (!item) return;
    const code = codeOf(item);
    if (code === null) return;
    this.applyOps([{ kind: "create", name: item.ref, code }]);
    void this.runCells([item.ref]);
  }

  remove(id: string): void {
    this.sketcher.setSelection([id]);
    this.sketcher.deleteSelection();
  }

  /** Runs every cell, e.g. after the runtime restarted. */
  runAll(): void {
    void this.runCells(null);
  }

  // MARK: Cards

  private mount(item: EmbedItem, el: HTMLElement): () => void {
    this.cards.set(item.id, { id: item.id, ref: item.ref, el });
    this.callbacks.cards(new Map(this.cards));
    return () => {
      if (this.cards.get(item.id)?.el !== el) return;
      this.cards.delete(item.id);
      if (!this.destroyed) this.callbacks.cards(new Map(this.cards));
    };
  }

  private changed(drawing: Drawing): void {
    const prev = this.embeds;
    this.embeds = drawing.embeds;
    const cells = this.cellsByName();
    const plan = reconcile(
      prev,
      drawing.embeds,
      cells,
      (name) => name === Board.CELL_NAME,
    );
    this.applying = true;
    try {
      this.applyOps(plan.ops);
    } finally {
      this.applying = false;
    }
    for (const { id, ref } of plan.renames) {
      this.sketcher.updateEmbed(id, { ref }, { undoable: false, name: "Rename" });
    }
    if (plan.run.length > 0) void this.runCells(plan.run);
    this.scheduleWrite();
  }

  private applyOps(ops: ReturnType<typeof reconcile>["ops"]): void {
    if (ops.length === 0) return;
    const doc = this.registry.get(this.document.state).document;
    if (!doc) return;
    const byName = new Map([...doc.cells.values()].map((c) => [c.name, c.id]));
    const board = byName.get(Board.CELL_NAME);
    this.document.edit((edit) => {
      for (const op of ops) {
        const id = byName.get(op.name);
        if (op.kind === "delete") {
          if (id) edit.deleteCell(id);
        } else if (id) {
          edit.setCode(id, op.code);
        } else {
          // New cells go above the board cell, which stays last.
          const created = edit.createCell(
            { code: op.code, name: op.name },
            board ? { before: board } : {},
          );
          byName.set(op.name, created);
        }
      }
    });
  }

  /** Edits made in other views flow back into the cards, so undo can restore them. */
  private documentChanged(): void {
    if (this.applying || this.destroyed) return;
    const state = this.registry.get(this.document.state);
    const code = boardCell(state)?.code ?? null;
    if (
      code !== null &&
      code !== this.written &&
      !this.writing &&
      !this.writeTimer &&
      !this.sketcher.isConverting
    ) {
      // Someone else changed the board (another client, or the file was reverted).
      this.written = code;
      Board.decode(code).then(
        (drawing) => {
          if (this.destroyed || this.written !== code) return;
          this.embeds = drawing.embeds;
          this.sketcher.setDrawing(drawing);
        },
        () => {},
      );
      return;
    }
    for (const { id, code: fresh } of staleCode(
      this.sketcher.getEmbeds(),
      this.cellsByName(),
    )) {
      const item = this.sketcher.getEmbeds().find((e) => e.id === id)!;
      this.sketcher.updateEmbed(
        id,
        { data: { ...item.data, code: fresh } },
        { undoable: false, name: "Sync Code" },
      );
    }
  }

  // MARK: Asking

  private async ask(request: AskRequest): Promise<AskResult> {
    const state = this.notebookState();
    const cells = this.cellContexts(state);
    const card = request.embeds.length === 1 ? request.embeds[0] : null;
    const target = card ? (cells.find((c) => c.name === card.ref) ?? null) : null;
    const answer = await Ask.run(
      {
        prompt: request.prompt,
        png: request.png,
        context: request.context,
        size: request.size,
        cells,
        variables: Object.values(state?.variables ?? {}).map((v) => ({
          name: v.name,
          type: v.type,
          preview: v.preview,
        })),
        target,
        selected: request.embeds.map((e) => e.ref),
        arrows: request.arrows.map((a) => ({
          from: a.from?.ref ?? null,
          to: a.to?.ref ?? null,
        })),
      },
      this.transport,
      request.signal,
      () => this.cellContexts(this.notebookState()),
    );
    const askId = crypto.randomUUID();
    // Other cards the answer rewires (an arrow from the new cell into them). Cells without a
    // card aren't the board's to change.
    const updates = (answer.updates ?? []).flatMap((u) => {
      const item = this.sketcher
        .getEmbeds()
        .find((e) => e.ref === u.name && e.id !== card?.id);
      if (!item || !u.code.trim()) return [];
      return [
        {
          id: item.id,
          data: {
            ...item.data,
            code: u.code,
            askId: crypto.randomUUID(),
            prompt: request.prompt,
          },
        },
      ];
    });
    if (card && target && answer.action === "edit") {
      return {
        kind: "update",
        updates,
        id: card.id,
        title: answer.title.trim() || card.title,
        data: {
          ...card.data,
          code: answer.code,
          defines: answer.defines,
          askId,
          prompt: request.prompt,
        },
      };
    }
    const taken = new Set([
      ...this.cellsByName().keys(),
      ...this.sketcher.getEmbeds().map((e) => e.ref),
      Board.CELL_NAME,
    ]);
    const name = freshName(Ask.cellName(answer.name), (n) => taken.has(n));
    return {
      kind: "insert",
      updates,
      ref: name,
      title: answer.title.trim() || name,
      data: {
        code: answer.code,
        defines: answer.defines,
        askId,
        prompt: request.prompt,
      },
    };
  }

  private cellContexts(state: Notebook.State | null): Ask.CellContext[] {
    const doc = this.registry.get(this.document.state).document;
    if (!doc) return [];
    const analysis = state?.analysis?.cells ?? {};
    // A cell an ask just created isn't analysed yet; its card knows what it defines.
    const answered = new Map(
      this.sketcher
        .getEmbeds()
        .map((e) => [e.ref, e.data?.defines] as const)
        .filter((entry): entry is readonly [string, string[]] =>
          Array.isArray(entry[1]),
        ),
    );
    const out: Ask.CellContext[] = [];
    for (const id of doc.order) {
      const cell = doc.cells.get(id);
      if (
        !cell ||
        cell.code === null ||
        cell.name === Board.CELL_NAME ||
        Board.isBoard(cell.code)
      )
        continue;
      out.push({
        name: cell.name === "_" ? `(unnamed ${id})` : cell.name,
        code: cell.code,
        defs: analysis[id]?.defs ?? answered.get(cell.name) ?? [],
        refs: analysis[id]?.refs ?? [],
      });
    }
    return out;
  }

  // MARK: Running

  /** Runs these cells (by name), or all of them. Starts the runtime if needed. */
  private async runCells(names: readonly string[] | null): Promise<void> {
    const { document, notebook } = this;
    const program = Effect.gen(function* () {
      yield* document.flush;
      yield* notebook.ensureRunning;
      const confirmed = yield* document.flush;
      const cells =
        names === null
          ? confirmed.cells.filter((c) => !c.config.disabled)
          : confirmed.cells.filter((c) => names.includes(c.name));
      if (cells.length === 0) return;
      yield* notebook.runtime.run({ cells });
    });
    try {
      await Effect.runPromise(program);
      this.callbacks.problem(null);
    } catch (error) {
      if (!this.destroyed)
        this.callbacks.problem(`Couldn't run the cells. ${message(error)}`);
    }
  }

  /** Cards need outputs: on opening a board whose cells haven't run in this runtime, run them all. */
  private runOnOpen(): void {
    if (this.sketcher.getEmbeds().length === 0) return;
    const state = this.notebookState();
    const byName = this.cellsByName();
    const ran = new Set<string | null>(
      Object.values(state?.executions ?? {})
        .filter((e) => e.runtime_id !== null && e.runtime_id === state?.runtime?.id)
        .map((e) => e.cell_id),
    );
    if (this.sketcher.getEmbeds().some((e) => !ran.has(byName.get(e.ref)?.id ?? "")))
      this.runAll();
  }

  // MARK: Writing the board

  private scheduleWrite(): void {
    clearTimeout(this.writeTimer);
    this.callbacks.save({ kind: "unsaved" });
    this.writeTimer = window.setTimeout(() => void this.write(), WRITE_DELAY);
  }

  private async write(): Promise<void> {
    this.writeTimer = 0;
    this.writing = true;
    try {
      const code = await Board.encode(this.sketcher.getDrawing());
      if (code.length > Board.LARGE_BOARD) {
        this.callbacks.problem(
          "This board is getting large for a notebook file. Consider clearing old ink.",
        );
      }
      if (code === this.written) {
        // Nothing new (a card re-fitting itself on load, say).
        if (!this.saveTimer) this.callbacks.save({ kind: "saved" });
        return;
      }
      const doc = this.registry.get(this.document.state).document;
      if (!doc) return;
      const existing = boardCell(this.registry.get(this.document.state));
      this.document.edit((edit) => {
        if (existing) edit.setCode(existing.id, code);
        else
          edit.createCell({
            code,
            name: Board.CELL_NAME,
            config: { disabled: true, hide_code: true },
          });
      });
      this.written = code;
      this.scheduleSave();
    } catch (error) {
      this.callbacks.save({
        kind: "error",
        message: `Couldn't write the board. ${message(error)}`,
      });
    } finally {
      this.writing = false;
    }
  }

  private scheduleSave(): void {
    clearTimeout(this.saveTimer);
    if (this.destroyed) {
      void this.save();
      return;
    }
    this.saveTimer = window.setTimeout(() => {
      this.saveTimer = 0;
      void this.save();
    }, SAVE_DELAY);
  }

  /** Writes the notebook file, if the host allows it. */
  private async save(): Promise<void> {
    if (!this.notebookState()?.notebook?.operations.includes("notebook.save")) {
      this.callbacks.save({ kind: "unsaved" });
      return;
    }
    const { document, notebook } = this;
    this.callbacks.save({ kind: "saving" });
    try {
      await Effect.runPromise(
        Effect.gen(function* () {
          const confirmed = yield* document.flush;
          return yield* notebook.save(confirmed);
        }),
      );
      if (!this.writeTimer && !this.writing) this.callbacks.save({ kind: "saved" });
    } catch (error) {
      this.callbacks.save({
        kind: "error",
        message: `Couldn't save the notebook. ${message(error)}`,
      });
    }
  }

  // MARK: Helpers

  private notebookState(): Notebook.State | null {
    return AsyncResult.getOrElse(this.registry.get(this.notebook.state), () => null);
  }

  private cellsByName(): Map<string, CellInfo> {
    const doc = this.registry.get(this.document.state).document;
    const out = new Map<string, CellInfo>();
    for (const cell of doc?.cells.values() ?? []) {
      if (cell.name !== "_") out.set(cell.name, { id: cell.id, code: cell.code });
    }
    return out;
  }
}

function boardCell(state: Document.State): { id: string; code: string | null } | null {
  for (const cell of state.document?.cells.values() ?? []) {
    if (cell.name === Board.CELL_NAME) return { id: cell.id, code: cell.code };
  }
  return null;
}

function message(error: unknown): string {
  if (error instanceof Error) return error.message;
  if (error && typeof error === "object" && "message" in error)
    return String(error.message);
  return String(error);
}
