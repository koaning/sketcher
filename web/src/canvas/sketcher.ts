// The whiteboard component. Everything is scoped to the element it is mounted in, so several
// can live on one page (a notebook with several widgets, say).
import {
  boundsOfIDs, converting, editingLatex, fragment as fragmentOf, inserting, removing, revertingToInk, scaling, translating,
} from "../core/edits";
import { type Point, type Rect, boundsOf, center, contains, distance, outset } from "../core/geometry";
import { mathItemAt, mathItemsInLasso, mathItemsTouched, strokesInLasso, strokesTouched } from "../core/hitTest";
import {
  BACKGROUNDS, type Background, type Drawing, type MathItem, type Stroke, contentBounds, emptyDrawing, isEmpty,
  mathBounds, newID, strokeBounds,
} from "../core/model";
import { smoothPath } from "../core/smoothing";
import { Theme, css } from "../core/theme";
import { Viewport } from "../core/viewport";
import { drawBackground } from "../render/background";
import { renderPNG } from "../render/export";
import { drawMath, fitMath, layoutSize, onMathImageLoad } from "../math/mathRenderer";
import { RecognizerError, type RunClaude, recognizeLatex } from "../math/recognizer";
import { isValidLatex } from "../math/typeset";
import { type Item, drawInk, pathFor } from "../render/renderer";
import { h, isMac, shortcut } from "../ui/dom";
import { MathEditor } from "../ui/mathEditor";
import { ContextMenu, type MenuEntry } from "../ui/menu";
import { Palette } from "../ui/palette";
import { SelectionBar } from "../ui/selectionBar";
import { Toast } from "../ui/toast";
import styles from "../ui/styles.css?inline";
import { type Appearance, systemIsDark, watchSystemAppearance } from "./appearance";
import { copyImage, readFragment, writeFragment } from "./clipboard";
import { ERASER_RADIUS, MIN_POINT_SPACING, type Tool, ToolState } from "./tools";
import { UndoStack } from "./undo";

export type { Appearance } from "./appearance";
export type { Tool } from "./tools";

export interface SketcherOptions {
  drawing?: Drawing;
  appearance?: Appearance;
  /** Called once per committed edit (one gesture, undo, redo, …) with the new drawing. */
  onChange?: (drawing: Drawing, actionName: string) => void;
  /** Called when the board's light/dark toggle sets an explicit appearance. */
  onAppearanceChange?: (appearance: Appearance) => void;
  /** Called on Mod+S. Without it the key is left to the page. */
  onSave?: (drawing: Drawing) => void;
  /** Base name for exported images. */
  fileName?: string;
  /** Runs `claude -p` for Convert to LaTeX (the widget asks the Python kernel). */
  recognize?: RunClaude;
}

/** `p' = p * s + t`: the live preview of a move or resize. */
interface Affine {
  s: number;
  tx: number;
  ty: number;
}
const IDENTITY: Affine = { s: 1, tx: 0, ty: 0 };
const applyRect = (r: Rect, t: Affine): Rect => ({ x: r.x * t.s + t.tx, y: r.y * t.s + t.ty, w: r.w * t.s, h: r.h * t.s });

type Gesture =
  | { kind: "stroke"; pointerId: number; stroke: Stroke }
  | { kind: "erase"; pointerId: number; last: Point }
  | { kind: "lasso"; pointerId: number; points: Point[] }
  | { kind: "move"; pointerId: number; anchor: Point; offset: Point }
  | { kind: "scale"; pointerId: number; anchor: Point; start: Point; factor: number }
  | { kind: "pan"; pointerId: number; last: Point }
  | { kind: "pinch"; last: { center: Point; spread: number } };

const ACCENT = { r: 0, g: 0.478, b: 1, a: 1 };
const RESIZE_HANDLE_RADIUS = 5;
const DOUBLE_CLICK_MS = 400;

export class Sketcher {
  readonly root: HTMLDivElement;
  private readonly canvas: HTMLCanvasElement;
  private readonly ctx: CanvasRenderingContext2D;
  private readonly palette: Palette;
  private readonly selectionBar: SelectionBar;
  private readonly menu: ContextMenu;
  private readonly editor: MathEditor;
  private readonly toast = new Toast();
  private readonly cleanups: (() => void)[] = [];

  private drawing: Drawing;
  private viewport = new Viewport();
  private appearance: Appearance;
  private theme: Theme;
  readonly tools = new ToolState();
  private readonly history = new UndoStack();
  private selection = new Set<string>();
  private erased = new Set<string>();
  /** Hidden layers can't be selected or erased. */
  private showsInk = true;
  private showsMath = true;
  /** Strokes waiting on Claude, by conversion. */
  private readonly pending = new Map<string, Set<string>>();
  private pendingFrame = 0;

  private gesture: Gesture | null = null;
  private readonly touches = new Map<number, Point>();
  private spaceDown = false;
  /** Pointer position in view coordinates while it is over the canvas. */
  private hover: Point | null = null;
  private lastDown: { time: number; p: Point } | null = null;
  private pendingClipboard: "copy" | "cut" | "paste" | null = null;

  private size = { w: 0, h: 0 };
  private dpr = 1;
  private didInitialFit = false;
  private frame = 0;

  constructor(
    host: HTMLElement,
    private readonly options: SketcherOptions = {},
  ) {
    this.drawing = options.drawing ?? emptyDrawing();
    this.appearance = options.appearance ?? "system";
    this.theme = this.resolveTheme();

    this.root = h("div", {
      class: "sk-root",
      tabindex: "0",
      // Lumino (JupyterLab) skips its keyboard shortcuts inside elements marked like this.
      "data-lm-suppress-shortcuts": "true",
      "data-p-suppress-shortcuts": "true",
    });
    const style = h("style", {}, [styles]);
    this.canvas = h("canvas", { class: "sk-canvas" });
    this.ctx = this.canvas.getContext("2d")!;
    this.palette = new Palette({
      setTool: (t) => this.setTool(t),
      setWidth: (i) => {
        this.tools.widthIndex = i;
        this.toolsChanged();
      },
      setSwatch: (i) => this.selectSwatch(i),
      cycleBackground: () => {
        const i = BACKGROUNDS.indexOf(this.drawing.background);
        this.setBackground(BACKGROUNDS[(i + 1) % BACKGROUNDS.length]);
      },
      toggleTheme: () => {
        const next = this.theme.isDark ? "light" : "dark";
        this.setAppearance(next);
        this.options.onAppearanceChange?.(next);
      },
      undo: () => this.undo(),
      redo: () => this.redo(),
    });
    this.selectionBar = new SelectionBar({
      convert: () => void this.convertToLatex(),
      edit: () => this.editLatex(),
      revert: () => this.revertToInk(),
      copyLatex: () => this.copyLatex(),
      delete: () => this.deleteSelection(),
    });
    this.menu = new ContextMenu(this.root);
    this.editor = new MathEditor(this.root, {
      commit: (latex) => this.commitLatexEdit(latex),
      cancel: () => this.closeEditor(),
    });
    this.root.append(
      style, this.canvas, this.palette.el, this.selectionBar.el, this.editor.el, this.menu.el, this.toast.el,
    );
    host.append(this.root);

    this.listen();
    this.toolsChanged();
  }

  // MARK: Public API

  getDrawing(): Drawing {
    return this.drawing;
  }

  getSelection(): ReadonlySet<string> {
    return this.selection;
  }

  getViewport(): Viewport {
    return this.viewport;
  }

  /** Replaces the board, e.g. when a file is opened or Python sets it. Clears undo history. */
  setDrawing(drawing: Drawing, { fit = false } = {}): void {
    this.cancelGesture();
    this.drawing = drawing;
    this.history.clear();
    this.pruneSelection();
    if (fit) this.zoomToFit();
    this.toolsChanged();
  }

  setAppearance(appearance: Appearance): void {
    this.appearance = appearance;
    this.themeChanged();
  }

  setTool(tool: Tool): void {
    if (tool !== "select") this.selection.clear();
    this.tools.tool = tool;
    this.toolsChanged();
  }

  selectSwatch(index: number): void {
    this.tools.selectSwatch(index);
    if (this.tools.tool !== "select") this.selection.clear();
    this.toolsChanged();
  }

  setBackground(background: Background): void {
    if (background === this.drawing.background) return;
    this.commit({ ...this.drawing, background }, "Change Background");
  }

  undo(): void {
    const step = this.history.undo(this.drawing);
    if (step) this.applyHistory(step.drawing, `Undo ${step.name}`);
  }

  redo(): void {
    const step = this.history.redo(this.drawing);
    if (step) this.applyHistory(step.drawing, `Redo ${step.name}`);
  }

  zoomToFit(): void {
    this.viewport = Viewport.fitting(contentBounds(this.drawing), this.size);
    this.requestRender();
  }

  zoomToActualSize(): void {
    this.viewport = this.viewport.zoomedTo(1, this.viewCenter);
    this.requestRender();
  }

  zoomBy(factor: number): void {
    this.viewport = this.viewport.zoomed(factor, this.viewCenter);
    this.requestRender();
  }

  selectAll(): void {
    this.tools.tool = "select";
    this.selection = new Set([...this.visibleStrokes.map((s) => s.id), ...this.visibleMath.map((m) => m.id)]);
    this.toolsChanged();
  }

  clearCanvas(): void {
    if (isEmpty(this.drawing)) return;
    this.selection.clear();
    this.commit({ ...this.drawing, strokes: [], math: [] }, "Clear Canvas");
  }

  deleteSelection(): void {
    if (this.selection.size === 0) return;
    const next = removing(this.drawing, this.selection);
    this.selection.clear();
    this.commit(next, "Delete");
  }

  /** PNG of the selection, or of the whole board. */
  imagePNG(): Promise<Blob | null> {
    return renderPNG(this.exportDrawing, this.theme);
  }

  async exportPNG(): Promise<void> {
    const blob = await renderPNG(this.drawing, this.theme);
    if (!blob) return;
    const url = URL.createObjectURL(blob);
    const a = h("a", { href: url, download: `${this.options.fileName ?? "Sketch"}.png` });
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }

  copyAsImage(): void {
    copyImage(this.imagePNG()).catch(() => {});
  }

  /** Shows or hides the ink and math layers. Hidden things can't be selected or erased. */
  setLayerVisibility({ ink = this.showsInk, math = this.showsMath }: { ink?: boolean; math?: boolean }): void {
    this.showsInk = ink;
    this.showsMath = math;
    this.pruneSelection();
    this.toolsChanged();
  }

  getLayerVisibility(): { ink: boolean; math: boolean } {
    return { ink: this.showsInk, math: this.showsMath };
  }

  // MARK: Math

  private get selectedStrokeIDs(): Set<string> {
    return new Set(this.drawing.strokes.filter((s) => this.selection.has(s.id)).map((s) => s.id));
  }

  private get selectedMath(): MathItem[] {
    return this.drawing.math.filter((m) => this.selection.has(m.id));
  }

  /** Whether Convert to LaTeX is waiting on Claude. */
  get isConverting(): boolean {
    return this.pending.size > 0;
  }

  /** Sends the selected handwriting to Claude and replaces it with typeset math. */
  async convertToLatex(): Promise<void> {
    const ids = this.selectedStrokeIDs;
    if (ids.size === 0) return;
    if ([...this.pending.values()].some((p) => [...ids].some((id) => p.has(id)))) return;
    const recognize = this.options.recognize;
    if (!recognize) {
      this.toast.show(new RecognizerError("unavailable").message);
      return;
    }
    const strokes = this.drawing.strokes.filter((s) => ids.has(s.id));
    const content = contentBounds({ strokes, math: [] })!;
    // Plain light paper, about 1600 px on the long side.
    const scale = Math.min(2, Math.max(0.5, 1600 / Math.max(content.w, content.h, 1)));
    const png = await renderPNG({ ...emptyDrawing("plain"), strokes }, Theme.light, scale, 24);
    if (!png) return;

    const key = newID();
    this.pending.set(key, ids);
    this.selection.clear();
    this.animatePending();
    this.toolsChanged();
    try {
      const latex = await recognizeLatex(await base64(png), recognize, isValidLatex);
      // Erased while Claude was reading it: leave the rest alone.
      if (this.drawing.strokes.filter((s) => ids.has(s.id)).length !== ids.size) {
        this.toast.show("Some of the handwriting was erased while Claude read it, so nothing was converted.");
        return;
      }
      const { fontSize, frame } = fitMath(latex, boundsOfIDs(this.drawing, ids)!);
      const result = converting(this.drawing, ids, latex, fontSize, frame);
      if (!result) return;
      if (this.tools.tool === "select") this.selection = new Set([result.id]);
      this.commit(result.drawing, "Convert to LaTeX");
    } catch (error) {
      this.toast.show(`Couldn't convert to LaTeX. ${error instanceof Error ? error.message : String(error)}`.trim());
    } finally {
      this.pending.delete(key);
      this.requestRender();
    }
  }

  /** Opens the LaTeX editor for the selected math item (or `id`). */
  editLatex(id?: string): void {
    const item = id ? this.drawing.math.find((m) => m.id === id) : this.selectedMath.length === 1 ? this.selectedMath[0] : null;
    if (!item) return;
    this.selection = new Set([item.id]);
    this.menu.close();
    this.editor.open(item.id, item.latex, this.viewport.rectToView(mathBounds(item)), this.theme, this.theme.mathColor(item));
    this.requestRender();
  }

  private commitLatexEdit(text: string): void {
    const id = this.editor.id;
    this.closeEditor();
    const item = this.drawing.math.find((m) => m.id === id);
    const latex = text.trim();
    if (!item || !latex || latex === item.latex) return;
    this.commit(editingLatex(this.drawing, item.id, latex, layoutSize(latex, item.fontSize)), "Edit LaTeX");
  }

  private closeEditor(): void {
    if (!this.editor.isOpen) return;
    this.editor.close();
    this.root.focus({ preventScroll: true });
  }

  /** Puts converted math back as the handwriting it came from. */
  revertToInk(): void {
    let drawing = this.drawing;
    const restored = new Set<string>();
    for (const item of this.selectedMath) {
      const r = revertingToInk(drawing, item.id);
      if (!r) continue;
      drawing = r.drawing;
      for (const id of r.ids) restored.add(id);
    }
    if (restored.size === 0) return;
    this.selection = restored;
    this.commit(drawing, "Revert to Ink");
  }

  /** Copies the selected items' LaTeX source, one per line. */
  copyLatex(): void {
    const latex = this.selectedMath.map((m) => m.latex).join("\n");
    if (!latex) return;
    navigator.clipboard?.writeText(latex).then(
      () => this.toast.show("LaTeX copied", 1800),
      () => this.toast.show("Couldn't copy to the clipboard."),
    );
  }

  private animatePending(): void {
    if (this.pendingFrame) return;
    const tick = () => {
      this.pendingFrame = this.pending.size > 0 ? requestAnimationFrame(tick) : 0;
      this.render();
    };
    this.pendingFrame = requestAnimationFrame(tick);
  }

  destroy(): void {
    cancelAnimationFrame(this.frame);
    cancelAnimationFrame(this.pendingFrame);
    for (const cleanup of this.cleanups) cleanup();
    this.root.remove();
  }

  // MARK: State helpers

  private get viewCenter(): Point {
    return { x: this.size.w / 2, y: this.size.h / 2 };
  }

  private get visibleStrokes(): Stroke[] {
    return this.showsInk ? this.drawing.strokes : [];
  }

  private get visibleMath(): MathItem[] {
    return this.showsMath ? this.drawing.math : [];
  }

  private get selectionBounds(): Rect | null {
    return boundsOfIDs(this.drawing, this.selection);
  }

  private get exportDrawing(): Drawing {
    if (this.selection.size === 0) return this.drawing;
    return { ...this.drawing, ...fragmentOf(this.drawing, this.selection) };
  }

  private resolveTheme(): Theme {
    return Theme.of(this.appearance === "system" ? systemIsDark() : this.appearance === "dark");
  }

  private themeChanged(): void {
    const theme = this.resolveTheme();
    if (theme === this.theme) return;
    this.theme = theme;
    this.toolsChanged();
  }

  /** Records an edit for undo and tells the host. */
  private commit(next: Drawing, name: string): void {
    this.history.push(this.drawing, name);
    this.drawing = next;
    this.pruneSelection();
    this.toolsChanged();
    this.options.onChange?.(next, name);
  }

  private applyHistory(drawing: Drawing, name: string): void {
    this.cancelGesture();
    this.drawing = drawing;
    this.pruneSelection();
    this.toolsChanged();
    this.options.onChange?.(drawing, name);
  }

  /** Hidden or deleted things can't stay selected. */
  private pruneSelection(): void {
    if (this.selection.size === 0) return;
    const available = new Set([...this.visibleStrokes.map((s) => s.id), ...this.visibleMath.map((m) => m.id)]);
    for (const id of this.selection) if (!available.has(id)) this.selection.delete(id);
  }

  /** Refreshes everything that depends on tools, theme or selection. */
  private toolsChanged(): void {
    this.root.classList.toggle("sk-dark", this.theme.isDark);
    this.palette.update({
      tool: this.tools.tool,
      widthIndex: this.tools.widthIndex,
      swatch: this.tools.swatch,
      theme: this.theme,
      background: this.drawing.background,
      canUndo: this.history.canUndo,
      canRedo: this.history.canRedo,
    });
    this.requestRender();
  }

  // MARK: Events

  private listen(): void {
    const on = <K extends keyof HTMLElementEventMap>(
      target: HTMLElement, type: K, fn: (e: HTMLElementEventMap[K]) => void, opts?: AddEventListenerOptions,
    ) => {
      target.addEventListener(type, fn as EventListener, opts);
      this.cleanups.push(() => target.removeEventListener(type, fn as EventListener, opts));
    };
    on(this.canvas, "pointerdown", (e) => this.pointerDown(e));
    on(this.canvas, "pointermove", (e) => this.pointerMove(e));
    on(this.canvas, "pointerup", (e) => this.pointerUp(e));
    on(this.canvas, "pointercancel", (e) => this.pointerCancel(e));
    on(this.canvas, "pointerleave", () => {
      if (!this.gesture) this.hover = null;
    });
    on(this.canvas, "wheel", (e) => this.wheel(e), { passive: false });
    on(this.canvas, "contextmenu", (e) => this.contextMenu(e));
    on(this.root, "keydown", (e) => this.keyDown(e));
    on(this.root, "keyup", (e) => this.keyUp(e));
    on(this.root, "blur", () => {
      this.spaceDown = false;
      this.requestRender();
    });
    // Safari's trackpad pinch arrives as gesture events; the wheel handler covers the rest.
    on(this.root, "gesturestart" as keyof HTMLElementEventMap, (e) => e.preventDefault());

    // Clipboard events go to the document; act on them only while the board has focus.
    const clip = (type: "copy" | "cut" | "paste") => (e: ClipboardEvent) => {
      if (!this.hasFocus) return;
      e.preventDefault();
      this.pendingClipboard = null;
      if (type === "paste") this.paste(e.clipboardData);
      else this.copy(type, e.clipboardData);
    };
    for (const type of ["copy", "cut", "paste"] as const) {
      const fn = clip(type);
      document.addEventListener(type, fn);
      this.cleanups.push(() => document.removeEventListener(type, fn));
    }

    const resize = new ResizeObserver(() => this.resized());
    resize.observe(this.root);
    this.cleanups.push(() => resize.disconnect());
    this.cleanups.push(watchSystemAppearance(() => this.themeChanged()));
    this.cleanups.push(onMathImageLoad(() => this.requestRender()));
  }

  private get hasFocus(): boolean {
    const active = (this.root.getRootNode() as Document | ShadowRoot).activeElement;
    return !!active && this.root.contains(active);
  }

  private resized(): void {
    const w = this.root.clientWidth, hgt = this.root.clientHeight;
    if (w === this.size.w && hgt === this.size.h) return;
    this.size = { w, h: hgt };
    if (!this.didInitialFit && w > 0 && hgt > 0) {
      this.didInitialFit = true;
      if (!isEmpty(this.drawing)) this.viewport = Viewport.fitting(contentBounds(this.drawing), this.size);
    }
    this.render();
  }

  private viewPoint(e: MouseEvent): Point {
    const r = this.canvas.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }

  private pointerDown(e: PointerEvent): void {
    this.menu.close();
    this.closeEditor();
    this.root.focus({ preventScroll: true });
    const v = this.viewPoint(e);
    this.hover = v;

    if (e.pointerType === "touch") {
      this.touches.set(e.pointerId, v);
      if (this.touches.size === 2) {
        // A second finger turns whatever the first one started into pan/zoom.
        this.cancelGesture();
        this.gesture = { kind: "pinch", last: this.pinchState() };
        return;
      }
      if (this.touches.size > 2) return;
    }
    if (this.gesture) return;
    if (e.button === 2) return; // the context menu handles right-clicks
    try {
      this.canvas.setPointerCapture(e.pointerId);
    } catch {
      // Synthetic pointers (tests) can't be captured.
    }

    if (e.button === 1 || this.spaceDown) {
      this.gesture = { kind: "pan", pointerId: e.pointerId, last: v };
      e.preventDefault();
      this.requestRender();
      return;
    }
    if (e.button !== 0) return;

    const p = this.viewport.toCanvas(v);
    // A pen's eraser end reports the eraser button.
    const tool = e.pointerType === "pen" && e.buttons & 32 ? "eraser" : this.tools.tool;
    switch (tool) {
      case "pen":
      case "marker":
        this.gesture = {
          kind: "stroke",
          pointerId: e.pointerId,
          stroke: {
            id: newID(),
            tool,
            color: this.theme.palette[this.tools.swatch],
            swatch: this.tools.swatch,
            width: this.tools.screenWidth / this.viewport.scale,
            points: [p],
          },
        };
        break;
      case "eraser":
        this.erased = new Set();
        this.gesture = { kind: "erase", pointerId: e.pointerId, last: p };
        this.erase(p, p);
        break;
      case "select": {
        const now = performance.now();
        const double = !!this.lastDown && now - this.lastDown.time < DOUBLE_CLICK_MS && distance(this.lastDown.p, v) < 5;
        this.lastDown = double ? null : { time: now, p: v };
        this.selectDown(e.pointerId, p, double);
        break;
      }
    }
    this.requestRender();
  }

  private pointerMove(e: PointerEvent): void {
    const v = this.viewPoint(e);
    this.hover = v;
    const g = this.gesture;
    if (e.pointerType === "touch" && this.touches.has(e.pointerId)) {
      this.touches.set(e.pointerId, v);
      if (g?.kind === "pinch") {
        const next = this.pinchState();
        let vp = this.viewport.panned(next.center.x - g.last.center.x, next.center.y - g.last.center.y);
        if (g.last.spread > 0 && next.spread > 0) vp = vp.zoomed(next.spread / g.last.spread, next.center);
        this.viewport = vp;
        g.last = next;
        this.requestRender();
        return;
      }
    }
    if (!g) {
      this.updateCursor();
      return;
    }
    if (g.kind === "pinch" || g.pointerId !== e.pointerId) return;

    if (g.kind === "pan") {
      this.viewport = this.viewport.panned(v.x - g.last.x, v.y - g.last.y);
      g.last = v;
      this.requestRender();
      return;
    }
    // Every sample counts for ink; browsers otherwise deliver one move per frame.
    const samples = e.getCoalescedEvents?.() ?? [];
    const points = (samples.length > 0 ? samples : [e]).map((s) => this.viewport.toCanvas(this.viewPoint(s)));
    const spacing = MIN_POINT_SPACING / this.viewport.scale;
    for (const p of points) {
      switch (g.kind) {
        case "stroke": {
          const pts = g.stroke.points;
          if (distance(pts[pts.length - 1], p) >= spacing) pts.push(p);
          break;
        }
        case "erase":
          this.erase(g.last, p);
          g.last = p;
          break;
        case "lasso": {
          if (distance(g.points[g.points.length - 1], p) >= spacing) g.points.push(p);
          break;
        }
        case "scale": {
          // Project the pointer onto the diagonal so the scale stays uniform.
          const dx = g.start.x - g.anchor.x, dy = g.start.y - g.anchor.y;
          const lengthSq = dx * dx + dy * dy;
          if (lengthSq > 0) {
            const t = ((p.x - g.anchor.x) * dx + (p.y - g.anchor.y) * dy) / lengthSq;
            g.factor = Math.max(0.05, Math.min(20, t));
          }
          break;
        }
        case "move":
          g.offset = { x: p.x - g.anchor.x, y: p.y - g.anchor.y };
          break;
      }
    }
    this.requestRender();
  }

  private pointerUp(e: PointerEvent): void {
    if (e.pointerType === "touch") {
      this.touches.delete(e.pointerId);
      if (this.gesture?.kind === "pinch") {
        if (this.touches.size < 2) this.gesture = null;
        return;
      }
    }
    const g = this.gesture;
    if (!g || g.kind === "pinch" || g.pointerId !== e.pointerId) return;
    this.gesture = null;
    const p = this.viewport.toCanvas(this.viewPoint(e));

    switch (g.kind) {
      case "pan":
        break;
      case "stroke": {
        const pts = g.stroke.points;
        const last = pts[pts.length - 1];
        if (last.x !== p.x || last.y !== p.y) pts.push(p);
        this.commit(
          { ...this.drawing, strokes: [...this.drawing.strokes, g.stroke] },
          g.stroke.tool === "marker" ? "Marker Stroke" : "Pen Stroke",
        );
        break;
      }
      case "erase": {
        const ids = this.erased;
        this.erased = new Set();
        if (ids.size > 0) this.commit(removing(this.drawing, ids), "Erase");
        break;
      }
      case "lasso": {
        const box = boundsOf(g.points)!;
        // A click (not a drag) just clears the selection.
        if (Math.max(box.w, box.h) * this.viewport.scale > 4) {
          this.selection = new Set([
            ...strokesInLasso(g.points, this.visibleStrokes),
            ...mathItemsInLasso(g.points, this.visibleMath),
          ]);
        }
        break;
      }
      case "move":
        if (Math.hypot(g.offset.x, g.offset.y) > 0.01) {
          this.commit(translating(this.drawing, this.selection, { dx: g.offset.x, dy: g.offset.y }), "Move");
        }
        break;
      case "scale":
        if (Math.abs(g.factor - 1) > 0.001) {
          this.commit(scaling(this.drawing, this.selection, g.factor, g.anchor), "Resize");
        }
        break;
    }
    this.requestRender();
  }

  private pointerCancel(e: PointerEvent): void {
    this.touches.delete(e.pointerId);
    if (this.gesture?.kind === "pinch" && this.touches.size < 2) this.gesture = null;
    else if (this.gesture && this.gesture.kind !== "pinch" && this.gesture.pointerId === e.pointerId) {
      this.cancelGesture();
    }
  }

  private pinchState(): { center: Point; spread: number } {
    const [a, b] = [...this.touches.values()];
    return { center: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }, spread: distance(a, b) };
  }

  /** Drops an in-progress gesture without committing it (Esc, a second finger, a cancelled pointer). */
  private cancelGesture(): void {
    this.gesture = null;
    this.erased = new Set();
    this.requestRender();
  }

  private erase(a: Point, b: Point): void {
    const radius = ERASER_RADIUS / this.viewport.scale;
    const strokes = this.visibleStrokes.filter((s) => !this.erased.has(s.id));
    const math = this.visibleMath.filter((m) => !this.erased.has(m.id));
    for (const id of strokesTouched(strokes, a, b, radius)) this.erased.add(id);
    for (const id of mathItemsTouched(math, a, b, radius)) this.erased.add(id);
  }

  // MARK: Select tool

  private get resizeHandleCenter(): Point | null {
    const bounds = this.selectionBounds;
    if (!bounds || this.tools.tool !== "select") return null;
    const r = outset(this.viewport.rectToView(applyRect(bounds, this.previewTransform)), 6);
    return { x: r.x + r.w, y: r.y + r.h };
  }

  private selectDown(pointerId: number, p: Point, double: boolean): void {
    const slack = 4 / this.viewport.scale;
    const handle = this.resizeHandleCenter;
    if (handle && distance(this.viewport.toView(p), handle) <= RESIZE_HANDLE_RADIUS + 6) {
      const b = this.selectionBounds!;
      if (b.w > 0 || b.h > 0) {
        this.gesture = { kind: "scale", pointerId, anchor: { x: b.x, y: b.y }, start: p, factor: 1 };
        return;
      }
    }
    const hit = mathItemAt(p, this.visibleMath, slack);
    if (double && hit) {
      this.editLatex(hit);
      return;
    }
    const bounds = this.selectionBounds;
    if (bounds && this.selection.size > 0 && contains(outset(bounds, 8 / this.viewport.scale), p)) {
      this.gesture = { kind: "move", pointerId, anchor: p, offset: { x: 0, y: 0 } };
      return;
    }
    // Math items can be grabbed directly, without lassoing them first.
    if (hit) {
      this.selection = new Set([hit]);
      this.gesture = { kind: "move", pointerId, anchor: p, offset: { x: 0, y: 0 } };
      return;
    }
    this.selection = new Set();
    this.gesture = { kind: "lasso", pointerId, points: [p] };
  }

  private get previewTransform(): Affine {
    const g = this.gesture;
    if (g?.kind === "move") return { s: 1, tx: g.offset.x, ty: g.offset.y };
    if (g?.kind === "scale") return { s: g.factor, tx: g.anchor.x * (1 - g.factor), ty: g.anchor.y * (1 - g.factor) };
    return IDENTITY;
  }

  private copy(kind: "copy" | "cut", data: DataTransfer | null): void {
    if (this.selection.size === 0) return;
    const fragment = fragmentOf(this.drawing, this.selection);
    // Math on its own also goes out as LaTeX text, for pasting into papers and notebooks.
    const text = fragment.strokes.length === 0 ? fragment.math.map((m) => m.latex).join("\n") : undefined;
    writeFragment(fragment, data, text);
    if (kind === "cut") {
      const next = removing(this.drawing, this.selection);
      this.selection.clear();
      this.commit(next, "Cut");
    }
  }

  private paste(data: DataTransfer | null): void {
    const fragment = readFragment(data);
    if (!fragment || (fragment.strokes.length === 0 && fragment.math.length === 0)) return;
    const bounds = contentBounds(fragment);
    // Paste under the pointer if it is over the canvas, else just next to the original.
    let offset = { dx: 16 / this.viewport.scale, dy: 16 / this.viewport.scale };
    if (this.hover && bounds) {
      const target = this.viewport.toCanvas(this.hover);
      const c = center(bounds);
      offset = { dx: target.x - c.x, dy: target.y - c.y };
    }
    const { drawing, ids } = inserting(this.drawing, fragment, offset);
    this.tools.tool = "select";
    this.selection = ids;
    this.commit(drawing, "Paste");
  }

  // MARK: Wheel, keys, menu

  private wheel(e: WheelEvent): void {
    e.preventDefault();
    this.menu.close();
    const v = this.viewPoint(e);
    const lines = e.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : e.deltaMode === WheelEvent.DOM_DELTA_PAGE ? 400 : 1;
    // Trackpad pinches arrive as ctrl+wheel; ⌘-scroll zooms too.
    if (e.ctrlKey || e.metaKey) {
      this.viewport = this.viewport.zoomed(Math.exp(-e.deltaY * lines * 0.01), v);
    } else {
      this.viewport = this.viewport.panned(-e.deltaX * lines, -e.deltaY * lines);
    }
    this.requestRender();
  }

  private keyDown(e: KeyboardEvent): void {
    const target = e.target as HTMLElement;
    if (target.closest("input, textarea, [contenteditable]")) return;
    // Keep notebook and page shortcuts (m, e, a, …) away while the board has focus.
    e.stopPropagation();
    const mod = isMac ? e.metaKey : e.ctrlKey;
    const key = e.key.toLowerCase();

    if (mod && e.altKey && e.code === "KeyC") {
      e.preventDefault();
      this.copyLatex();
      return;
    }
    if (mod) {
      const handled = this.modKey(key, e);
      if (handled) e.preventDefault();
      return;
    }
    if (e.metaKey || e.ctrlKey || e.altKey) return;

    if (e.key === "Escape") {
      if (this.menu.isOpen) this.menu.close();
      else if (this.gesture && this.gesture.kind !== "pan" && this.gesture.kind !== "pinch") this.cancelGesture();
      else {
        this.selection.clear();
        this.requestRender();
      }
      return;
    }
    if (e.key === "Enter") {
      if (this.selectedMath.length === 1 && this.selectedStrokeIDs.size === 0) {
        e.preventDefault();
        this.editLatex();
      }
      return;
    }
    if (e.key === "Backspace" || e.key === "Delete") {
      if (this.selection.size > 0) {
        e.preventDefault();
        this.deleteSelection();
      }
      return;
    }
    if (e.key === " ") {
      e.preventDefault();
      if (!e.repeat) {
        this.spaceDown = true;
        this.updateCursor();
      }
      return;
    }
    // Shift+0 stands in for ⌘1, which browsers keep for switching tabs.
    if (e.shiftKey && e.code === "Digit0") return this.zoomToActualSize();
    const digit = /^Digit([1-6])$/.exec(e.code);
    if (digit) return this.selectSwatch(Number(digit[1]) - 1);
    switch (key) {
      case "p":
      case "b":
        return this.setTool("pen");
      case "m":
      case "h":
        return this.setTool("marker");
      case "e":
        return this.setTool("eraser");
      case "s":
        return this.setTool("select");
      case "[":
        this.tools.adjustWidth(-1);
        return this.toolsChanged();
      case "]":
        this.tools.adjustWidth(1);
        return this.toolsChanged();
    }
  }

  /** ⌘ (or Ctrl) shortcuts. Returns whether the key was used. */
  private modKey(key: string, e: KeyboardEvent): boolean {
    switch (key) {
      case "z":
        if (e.shiftKey) this.redo();
        else this.undo();
        return true;
      case "y":
        if (isMac) return false;
        this.redo();
        return true;
      case "a":
        this.selectAll();
        return true;
      case "=":
      case "+":
        this.zoomBy(1.25);
        return true;
      case "-":
      case "_":
        this.zoomBy(0.8);
        return true;
      case "0":
        this.zoomToFit();
        return true;
      case "backspace":
      case "delete":
        if (!e.shiftKey) return false;
        this.clearCanvas();
        return true;
      case "e":
        if (!e.shiftKey) return false;
        void this.exportPNG();
        return true;
      case "s":
        if (!this.options.onSave) return false;
        this.options.onSave(this.drawing);
        return true;
      case "l":
        void this.convertToLatex();
        return true;
      case "c":
      case "x":
      case "v":
        if (key === "c" && e.shiftKey) {
          this.copyAsImage();
          return true;
        }
        // Let the browser fire its clipboard event; if it doesn't, use the in-page clipboard.
        this.pendingClipboard = key === "c" ? "copy" : key === "x" ? "cut" : "paste";
        setTimeout(() => {
          const pending = this.pendingClipboard;
          this.pendingClipboard = null;
          if (pending === "paste") this.paste(null);
          else if (pending) this.copy(pending, null);
        });
        return false;
    }
    return false;
  }

  private keyUp(e: KeyboardEvent): void {
    e.stopPropagation();
    if (e.key === " ") {
      this.spaceDown = false;
      this.updateCursor();
    }
  }

  private contextMenu(e: MouseEvent): void {
    e.preventDefault();
    this.cancelGesture();
    const v = this.viewPoint(e);
    const p = this.viewport.toCanvas(v);
    const hit = mathItemAt(p, this.visibleMath, 4 / this.viewport.scale);
    if (hit && !this.selection.has(hit)) this.selection = new Set([hit]);
    const empty = isEmpty(this.drawing);
    const math = this.selectedMath;
    const strokes = this.selectedStrokeIDs;
    const mathEntries: MenuEntry[] = [
      ...(strokes.size > 0 ? [{ label: "Convert to LaTeX", shortcut: shortcut("L"), action: () => void this.convertToLatex() }] : []),
      ...(math.length === 1 && strokes.size === 0 ? [{ label: "Edit LaTeX…", shortcut: "↩", action: () => this.editLatex() }] : []),
      ...(math.some((m) => m.ink.length > 0) ? [{ label: "Revert to Ink", action: () => this.revertToInk() }] : []),
      ...(math.length > 0 ? [{ label: "Copy LaTeX", shortcut: isMac ? "⌥⌘C" : "Ctrl+Alt+C", action: () => this.copyLatex() }] : []),
    ];
    const entries: MenuEntry[] =
      this.selection.size > 0
        ? [
            ...mathEntries,
            ...(mathEntries.length > 0 ? ["separator" as const] : []),
            { label: "Cut", shortcut: shortcut("X"), action: () => this.copy("cut", null) },
            { label: "Copy", shortcut: shortcut("C"), action: () => this.copy("copy", null) },
            { label: "Copy as Image", shortcut: shortcut("C", { shift: true }), action: () => this.copyAsImage() },
            "separator",
            { label: "Delete", shortcut: "⌫", action: () => this.deleteSelection() },
          ]
        : [
            { label: "Paste", shortcut: shortcut("V"), action: () => this.paste(null) },
            { label: "Select All", shortcut: shortcut("A"), disabled: empty, action: () => this.selectAll() },
            "separator",
            { label: "Zoom to Fit", shortcut: shortcut("0"), action: () => this.zoomToFit() },
            { label: "Actual Size", shortcut: shortcut("0", { shift: true, mod: false }), action: () => this.zoomToActualSize() },
            "separator",
            { label: "Copy as Image", shortcut: shortcut("C", { shift: true }), disabled: empty, action: () => this.copyAsImage() },
            { label: "Export as PNG…", shortcut: shortcut("E", { shift: true }), disabled: empty, action: () => void this.exportPNG() },
            "separator",
            { label: "Show Math Layer", checked: this.showsMath, action: () => this.setLayerVisibility({ math: !this.showsMath }) },
            { label: "Show Ink Layer", checked: this.showsInk, action: () => this.setLayerVisibility({ ink: !this.showsInk }) },
            "separator",
            { label: "Clear Canvas", shortcut: shortcut("⌫", { shift: true }), disabled: empty, action: () => this.clearCanvas() },
          ];
    this.menu.open(v.x, v.y, entries);
    this.requestRender();
  }

  // MARK: Rendering

  private requestRender(): void {
    if (this.frame) return;
    this.frame = requestAnimationFrame(() => {
      this.frame = 0;
      this.render();
    });
  }

  /** Draws the board now. Public so tests can render synchronously. */
  render(): void {
    const { w, h: hgt } = this.size;
    const dpr = window.devicePixelRatio || 1;
    if (this.canvas.width !== Math.round(w * dpr) || this.canvas.height !== Math.round(hgt * dpr) || dpr !== this.dpr) {
      this.dpr = dpr;
      this.canvas.width = Math.round(w * dpr);
      this.canvas.height = Math.round(hgt * dpr);
    }
    const ctx = this.ctx;
    const theme = this.theme;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.globalCompositeOperation = "source-over";
    ctx.globalAlpha = 1;
    ctx.fillStyle = css(theme.paper);
    ctx.fillRect(0, 0, w, hgt);
    drawBackground(ctx, this.drawing.background, this.viewport, theme, this.size);

    const vp = this.viewport;
    ctx.setTransform(dpr * vp.scale, 0, 0, dpr * vp.scale, dpr * vp.offset.x, dpr * vp.offset.y);
    const visible = vp.rectToCanvas({ x: 0, y: 0, w, h: hgt });
    const preview = this.previewTransform;
    const transforming = preview !== IDENTITY;
    const overlaps = (r: Rect | null) =>
      !!r && r.x <= visible.x + visible.w && visible.x <= r.x + r.w && r.y <= visible.y + visible.h && visible.y <= r.y + r.h;

    // Math layer, underneath.
    for (let item of this.visibleMath) {
      if (this.erased.has(item.id)) continue;
      if (transforming && this.selection.has(item.id)) {
        // Mid move/resize the frame follows the pointer; the font size settles on release.
        const frame = applyRect(mathBounds(item), preview);
        item = { ...item, origin: { x: frame.x, y: frame.y }, size: { w: frame.w, h: frame.h }, fontSize: item.fontSize * preview.s };
      }
      if (overlaps(mathBounds(item))) drawMath(ctx, item, theme);
    }

    // Ink layer on top, drawn in one batch so same-color highlights stay flat.
    const items: Item[] = [];
    const px = 1 / vp.scale;
    for (const stroke of this.visibleStrokes) {
      if (this.erased.has(stroke.id)) continue;
      const selected = this.selection.has(stroke.id);
      let item: Item = { stroke, path: pathFor(stroke) };
      let bounds = strokeBounds(stroke);
      if (selected && transforming) {
        const path = new Path2D();
        path.addPath(item.path, new DOMMatrix([preview.s, 0, 0, preview.s, preview.tx, preview.ty]));
        item = { stroke: { ...stroke, width: stroke.width * preview.s }, path };
        bounds = bounds && applyRect(bounds, preview);
      }
      if (!overlaps(bounds)) continue;
      if (selected) {
        ctx.save();
        ctx.strokeStyle = css(ACCENT, 0.28);
        ctx.lineWidth = item.stroke.width + 7 * px;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        ctx.stroke(item.path);
        ctx.restore();
      }
      items.push(item);
    }
    const g = this.gesture;
    if (g?.kind === "stroke") items.push({ stroke: g.stroke, path: smoothPath(g.stroke.points, new Path2D()) });
    drawInk(ctx, items, theme);

    this.drawSelectionChrome(ctx, preview, px);
    this.drawPending(ctx, px);
    if (this.editor.isOpen) {
      const item = this.drawing.math.find((m) => m.id === this.editor.id);
      if (item) this.editor.position(vp.rectToView(mathBounds(item)));
      else this.editor.close();
    }
    this.updateSelectionBar();
    this.updateCursor();
  }

  private drawSelectionChrome(ctx: CanvasRenderingContext2D, preview: Affine, px: number): void {
    const g = this.gesture;
    if (g?.kind === "lasso" && g.points.length > 1) {
      ctx.save();
      ctx.beginPath();
      g.points.forEach((p, i) => (i === 0 ? ctx.moveTo(p.x, p.y) : ctx.lineTo(p.x, p.y)));
      ctx.closePath();
      ctx.fillStyle = css(ACCENT, 0.06);
      ctx.fill();
      ctx.strokeStyle = css(ACCENT);
      ctx.lineWidth = 1.25 * px;
      ctx.setLineDash([5 * px, 4 * px]);
      ctx.stroke();
      ctx.restore();
    }
    const bounds = this.selectionBounds;
    if (!bounds) return;
    const rect = outset(applyRect(bounds, preview), 6 * px);
    ctx.save();
    ctx.beginPath();
    ctx.roundRect(rect.x, rect.y, rect.w, rect.h, 6 * px);
    ctx.strokeStyle = css(ACCENT, 0.8);
    ctx.lineWidth = px;
    ctx.setLineDash([4 * px, 3 * px]);
    ctx.stroke();
    // Math items show their own box so a single item reads as "an object".
    ctx.fillStyle = css(ACCENT, 0.07);
    for (const m of this.drawing.math) {
      if (!this.selection.has(m.id)) continue;
      const r = applyRect(mathBounds(m), preview);
      ctx.fillRect(r.x, r.y, r.w, r.h);
    }
    ctx.restore();
    if (this.tools.tool === "select") {
      const r = RESIZE_HANDLE_RADIUS * px;
      ctx.save();
      ctx.beginPath();
      ctx.arc(rect.x + rect.w, rect.y + rect.h, r, 0, Math.PI * 2);
      ctx.fillStyle = css(this.theme.paper);
      ctx.fill();
      ctx.strokeStyle = css(ACCENT);
      ctx.lineWidth = 1.5 * px;
      ctx.stroke();
      ctx.restore();
    }
  }

  /** Selections waiting on Claude get a marching outline. */
  private drawPending(ctx: CanvasRenderingContext2D, px: number): void {
    const phase = -performance.now() * 0.018;
    for (const ids of this.pending.values()) {
      const bounds = boundsOfIDs(this.drawing, ids);
      if (!bounds) continue;
      const r = outset(bounds, 8 * px);
      ctx.save();
      ctx.beginPath();
      ctx.roundRect(r.x, r.y, r.w, r.h, 8 * px);
      ctx.fillStyle = css(ACCENT, 0.05 + 0.04 * Math.sin(phase / 4));
      ctx.fill();
      ctx.strokeStyle = css(ACCENT);
      ctx.lineWidth = 1.5 * px;
      ctx.setLineDash([6 * px, 4 * px]);
      ctx.lineDashOffset = phase * px;
      ctx.stroke();
      ctx.restore();
    }
  }

  private updateSelectionBar(): void {
    const math = this.selectedMath;
    const strokes = this.selectedStrokeIDs;
    this.selectionBar.update({
      canConvert: strokes.size > 0,
      canEdit: math.length === 1 && strokes.size === 0,
      canRevert: math.some((m) => m.ink.length > 0),
      canCopyLatex: math.length > 0,
    });
    const bar = this.selectionBar.el;
    const bounds = this.selectionBounds;
    const busy = (!!this.gesture && this.gesture.kind !== "pan" && this.gesture.kind !== "pinch") || this.editor.isOpen;
    if (!bounds || busy) {
      bar.hidden = true;
      return;
    }
    bar.hidden = false;
    const bw = bar.offsetWidth, bh = bar.offsetHeight;
    const r = this.viewport.rectToView(bounds);
    let x = r.x + r.w / 2 - bw / 2;
    let y = r.y - bh - 14;
    if (y < 8) y = r.y + r.h + 14;
    x = Math.max(8, Math.min(this.size.w - bw - 8, x));
    y = Math.max(8, Math.min(this.size.h - bh - 8, y));
    bar.style.left = `${x}px`;
    bar.style.top = `${y}px`;
  }

  private updateCursor(): void {
    const cursor = this.cursor();
    if (this.canvas.style.cursor !== cursor) this.canvas.style.cursor = cursor;
  }

  private cursor(): string {
    const g = this.gesture;
    if (g?.kind === "pan") return "grabbing";
    if (this.spaceDown) return "grab";
    if (g?.kind === "move") return "grabbing";
    if (g?.kind === "scale") return "nwse-resize";
    switch (this.tools.tool) {
      case "eraser":
        return circleCursor(ERASER_RADIUS * 2, null);
      case "pen":
      case "marker": {
        const color = this.theme.palette[this.tools.swatch];
        return circleCursor(
          Math.max(this.tools.screenWidth, 4),
          this.tools.tool === "marker" ? css(color, this.theme.markerAlpha) : css(color),
        );
      }
      case "select": {
        const handle = this.resizeHandleCenter;
        if (handle && this.hover && distance(this.hover, handle) <= RESIZE_HANDLE_RADIUS + 6) return "nwse-resize";
        return "crosshair";
      }
    }
  }
}

const cursorCache = new Map<string, string>();

/** A round cursor with a light and a dark outline, so it shows on any ink. */
function circleCursor(diameter: number, fill: string | null): string {
  const key = `${diameter}|${fill}`;
  let cursor = cursorCache.get(key);
  if (!cursor) {
    const size = Math.ceil(diameter + 4);
    const c = size / 2, r = diameter / 2;
    const svg =
      `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}">` +
      (fill ? `<circle cx="${c}" cy="${c}" r="${r}" fill="${fill}"/>` : "") +
      `<circle cx="${c}" cy="${c}" r="${r}" fill="none" stroke="rgba(255,255,255,0.9)" stroke-width="2"/>` +
      `<circle cx="${c}" cy="${c}" r="${r}" fill="none" stroke="rgba(0,0,0,0.6)" stroke-width="1"/></svg>`;
    cursor = `url("data:image/svg+xml,${encodeURIComponent(svg)}") ${Math.round(c)} ${Math.round(c)}, crosshair`;
    cursorCache.set(key, cursor);
  }
  return cursor;
}

/** Mounts a sketcher into `el`. */
export function createSketcher(el: HTMLElement, options: SketcherOptions = {}): Sketcher {
  return new Sketcher(el, options);
}

function base64(blob: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).replace(/^data:[^,]*,/, ""));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}
