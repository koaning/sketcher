import { afterEach, describe, expect, test } from "vitest";
import type { AskRequest, AskResult, SketcherOptions } from "../../src/canvas/sketcher";
import { EMBED_HEADER, embedBounds } from "../../src/core/model";
import { box, drag, key, line, mod, mount, nextFrame } from "./harness";

let cleanup: (() => void) | null = null;
afterEach(() => {
  cleanup?.();
  cleanup = null;
});

/** Mounts a board whose embeds hold a text input inside a shadow root, like marimo outputs do. */
async function setup(options: SketcherOptions = {}, contentHeight = 120) {
  const mounted: string[] = [];
  const unmounted: string[] = [];
  const m = await mount({
    mountEmbed(item, el) {
      mounted.push(item.ref);
      const host = document.createElement("div");
      const shadow = host.attachShadow({ mode: "open" });
      const input = document.createElement("input");
      input.style.display = "block";
      const filler = document.createElement("div");
      filler.style.height = `${contentHeight}px`;
      shadow.append(input, filler);
      el.append(host);
      return () => unmounted.push(item.ref);
    },
    ...options,
  });
  cleanup = m.cleanup;
  return { ...m, mounted, unmounted };
}

const cardOf = (root: HTMLElement, ref: string) => root.querySelector<HTMLElement>(`.sk-embed[data-ref="${ref}"]`)!;
const inputOf = (root: HTMLElement, ref: string) =>
  cardOf(root, ref).querySelector(".sk-embed-body > div")!.shadowRoot!.querySelector("input")!;

function deferred<T>() {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((r) => (resolve = r));
  return { promise, resolve };
}

async function until(check: () => boolean, ms = 2000) {
  const start = performance.now();
  while (!check()) {
    if (performance.now() - start > ms) throw new Error("timed out");
    await new Promise((r) => setTimeout(r, 10));
  }
}

describe("embeds", () => {
  test("cards follow pan and zoom", async () => {
    const { sketcher: s } = await setup();
    s.insertEmbed({ ref: "a", title: "A", data: null }, { origin: { x: 100, y: 80 }, size: { w: 300, h: 200 } });
    s.zoomBy(1.5);
    s.render();
    await nextFrame();
    const item = s.getEmbeds()[0];
    const expected = s.getViewport().rectToView(embedBounds(item));
    const actual = cardOf(s.root, "a").getBoundingClientRect();
    expect(actual.x).toBeCloseTo(expected.x, 0);
    expect(actual.y).toBeCloseTo(expected.y, 0);
    expect(actual.width).toBeCloseTo(expected.w, 0);
    expect(actual.height).toBeCloseTo(expected.h, 0);
  });

  test("mounted once, cleaned up when removed, mounted again on undo", async () => {
    const { sketcher: s, mounted, unmounted } = await setup();
    s.insertEmbed({ ref: "a", title: "A", data: null }, { origin: { x: 100, y: 80 } });
    s.render();
    s.render();
    expect(mounted).toEqual(["a"]);
    s.deleteSelection();
    s.render();
    expect(unmounted).toEqual(["a"]);
    expect(cardOf(s.root, "a")).toBeNull();
    key(s, "z", mod());
    s.render();
    expect(mounted).toEqual(["a", "a"]);
    expect(cardOf(s.root, "a")).not.toBeNull();
  });

  test("cards fit their content's height", async () => {
    const { sketcher: s, changes } = await setup({}, 400);
    s.insertEmbed({ ref: "a", title: "A", data: null }, { origin: { x: 100, y: 80 }, size: { w: 300, h: 100 } });
    s.render();
    await until(() => s.getEmbeds()[0].size.h > 400);
    expect(changes).toEqual(["Insert", "Fit Embed"]);
    // Fitting isn't something to undo.
    key(s, "z", mod());
    expect(s.getEmbeds()).toHaveLength(0);
  });

  test("cards widen for wider content, but not for content that fills them", async () => {
    const m = await mount({
      mountEmbed(item, el) {
        // "wide" scrolls in a box of its own, like marimo's tables; "fill" fits whatever it gets.
        const scroller = document.createElement("div");
        scroller.style.cssText = "width:100%;overflow:auto";
        const content = document.createElement("div");
        content.style.cssText = `height:100px;width:${item.ref === "wide" ? "640px" : "100%"}`;
        scroller.append(content);
        el.append(scroller);
      },
    });
    cleanup = m.cleanup;
    const s = m.sketcher;
    s.insertEmbed({ ref: "wide", title: "Wide", data: null }, { origin: { x: 100, y: 80 }, size: { w: 300, h: 100 } });
    s.insertEmbed({ ref: "fill", title: "Fill", data: null }, { origin: { x: 100, y: 400 }, size: { w: 300, h: 100 } });
    s.render();
    const size = (ref: string) => s.getEmbeds().find((e) => e.ref === ref)!.size;
    await until(() => size("wide").w > 600);
    await new Promise((r) => setTimeout(r, 100));
    expect(size("wide").w).toBeLessThan(700);
    expect(size("fill").w).toBe(300);
  });

  test("typing in a card doesn't reach the board", async () => {
    const { sketcher: s } = await setup();
    s.insertEmbed({ ref: "a", title: "A", data: null }, { origin: { x: 100, y: 80 } });
    s.render();
    const input = inputOf(s.root, "a");
    input.focus();
    for (const k of ["p", "Backspace", "e"]) {
      input.dispatchEvent(new KeyboardEvent("keydown", { key: k, code: k.length === 1 ? `Key${k.toUpperCase()}` : k, bubbles: true, composed: true, cancelable: true }));
    }
    expect(s.tools.tool).toBe("select");
    expect(s.getEmbeds()).toHaveLength(1);
    expect(s.getSelection().size).toBe(1);
    const paste = new ClipboardEvent("paste", { clipboardData: new DataTransfer(), bubbles: true, composed: true, cancelable: true });
    input.dispatchEvent(paste);
    expect(paste.defaultPrevented).toBe(false);
  });

  test("the pen draws over cards; the select tool lets their content take the pointer", async () => {
    const { sketcher: s, canvas } = await setup();
    s.insertEmbed({ ref: "a", title: "A", data: null }, { origin: { x: 100, y: 80 }, size: { w: 400, h: 300 } });
    s.render();
    const inside = { x: 300, y: 250 };
    expect(cardOf(s.root, "a").contains(document.elementFromPoint(inside.x, inside.y))).toBe(true);
    key(s, "p");
    s.render();
    expect(document.elementFromPoint(inside.x, inside.y)).toBe(canvas);
    drag(s, line({ x: 200, y: 200 }, { x: 400, y: 300 }));
    expect(s.getDrawing().strokes).toHaveLength(1);
    // Ink over a card is drawn again above it.
    s.render();
    const overlay = s.root.querySelector<HTMLCanvasElement>(".sk-overlay")!;
    const dpr = window.devicePixelRatio || 1;
    const px = overlay.getContext("2d")!.getImageData(300 * dpr, 250 * dpr, 1, 1).data;
    expect(px[3]).toBeGreaterThan(0);
  });

  test("drag a card by its header, resize it, lasso it", async () => {
    const { sketcher: s, changes } = await setup();
    s.insertEmbed({ ref: "a", title: "A", data: null }, { origin: { x: 100, y: 80 }, size: { w: 300, h: 200 }, select: false });
    s.render();
    key(s, "s");
    drag(s, line({ x: 200, y: 90 }, { x: 260, y: 130 }, 5));
    expect(changes.at(-1)).toBe("Move");
    expect(s.getEmbeds()[0].origin).toEqual({ x: 160, y: 120 });

    // The resize handle sits just outside the bottom-right corner.
    const b = embedBounds(s.getEmbeds()[0]);
    const corner = { x: b.x + b.w + 6, y: b.y + b.h + 6 };
    drag(s, line(corner, { x: corner.x + b.w + 12, y: corner.y + b.h + 12 }, 5));
    expect(changes.at(-1)).toBe("Resize");
    expect(s.getEmbeds()[0].scale).toBeCloseTo(2, 1);
    expect(s.getEmbeds()[0].size).toEqual({ w: 300, h: 200 });

    s.getSelection();
    key(s, "Escape");
    drag(s, box({ x: 120, y: 100, w: 700, h: 500 }));
    expect([...s.getSelection()]).toEqual([s.getEmbeds()[0].id]);
  });

  test("Ask turns handwriting into a card, keeps the ink for Revert, and can be undone", async () => {
    const answer = deferred<AskResult>();
    const requests: AskRequest[] = [];
    const { sketcher: s, changes } = await setup({
      ask: (req) => {
        requests.push(req);
        return answer.promise;
      },
    });
    drag(s, line({ x: 200, y: 200 }, { x: 500, y: 260 }, 20, 4));
    const stroke = s.getDrawing().strokes[0];
    key(s, "s");
    drag(s, box({ x: 180, y: 160, w: 360, h: 140 }));
    const done = s.ask("a slider");
    await until(() => requests.length === 1);
    expect(s.isConverting).toBe(true);
    expect(requests[0].prompt).toBe("a slider");
    expect(requests[0].strokes.map((x) => x.id)).toEqual([stroke.id]);
    expect(requests[0].png.length).toBeGreaterThan(100);
    expect(requests[0].size.w).toBeGreaterThanOrEqual(300);

    answer.resolve({ kind: "insert", ref: "slider", title: "Slider", data: { code: "s = 1" } });
    await done;
    expect(s.isConverting).toBe(false);
    expect(changes.at(-1)).toBe("Ask Claude");
    const [card] = s.getEmbeds();
    expect(card).toMatchObject({ ref: "slider", title: "Slider", data: { code: "s = 1" } });
    expect(card.ink.map((x) => x.id)).toEqual([stroke.id]);
    expect(s.getDrawing().strokes).toHaveLength(0);
    expect(card.origin.x).toBeLessThanOrEqual(200);

    s.revertToInk();
    expect(s.getEmbeds()).toHaveLength(0);
    expect(s.getDrawing().strokes.map((x) => x.id)).toEqual([stroke.id]);
    key(s, "z", mod());
    key(s, "z", mod());
    expect(s.getEmbeds()).toHaveLength(0);
    expect(s.getDrawing().strokes).toHaveLength(1);
  });

  test("Ask with a card and a note refines the card", async () => {
    let request: AskRequest | null = null;
    const { sketcher: s, changes } = await setup({
      ask: async (req) => {
        request = req;
        return { kind: "update", id: req.embeds[0].id, data: { code: "red" }, title: "Red" };
      },
    });
    s.insertEmbed({ ref: "plot", title: "Plot", data: { code: "blue" } }, { origin: { x: 100, y: 80 }, size: { w: 300, h: 200 } });
    key(s, "p");
    drag(s, line({ x: 420, y: 150 }, { x: 520, y: 150 }));
    s.selectAll();
    await s.ask("make it red");
    expect(request!.embeds.map((e) => e.ref)).toEqual(["plot"]);
    // A refine keeps the card's size, whatever the size of the note.
    expect(request!.size).toEqual({ w: 300, h: 200 - EMBED_HEADER });
    expect(changes.at(-1)).toBe("Refine with Claude");
    expect(s.getEmbeds()[0]).toMatchObject({ ref: "plot", title: "Red", data: { code: "red" } });
    expect(s.getEmbeds()[0].ink).toHaveLength(1);
    expect(s.getDrawing().strokes).toHaveLength(0);
  });

  test("Ask replaces only the selection, and shows Claude the whole board around it", async () => {
    let request: AskRequest | null = null;
    const { sketcher: s } = await setup({
      ask: async (req) => {
        request = req;
        return { kind: "insert", ref: "number", title: "Number", data: { code: "n" } };
      },
    });
    s.insertEmbed({ ref: "slider", title: "Slider", data: { code: "s" } }, { origin: { x: 100, y: 100 }, size: { w: 300, h: 100 } });
    key(s, "p");
    drag(s, line({ x: 410, y: 150 }, { x: 560, y: 150 }));
    drag(s, box({ x: 600, y: 100, w: 160, h: 100 }));
    const [arrow, sketch] = s.getDrawing().strokes;
    // Lasso just the box the arrow points at.
    key(s, "s");
    drag(s, box({ x: 585, y: 85, w: 190, h: 130 }));
    expect([...s.getSelection()]).toEqual([sketch.id]);
    await s.ask("");
    expect(request!.strokes.map((x) => x.id)).toEqual([sketch.id]);
    expect(request!.embeds).toHaveLength(0);
    // The board picture is bigger than the selection's: it has the slider and the arrow too.
    expect(request!.context.length).toBeGreaterThan(request!.png.length);
    expect(s.getEmbeds().map((e) => e.ref).sort()).toEqual(["number", "slider"]);
    expect(s.getDrawing().strokes.map((x) => x.id)).toEqual([arrow.id]);
  });

  test("an answer can rewire other cards in the same undo step", async () => {
    const { sketcher: s, changes } = await setup({
      ask: async () => ({
        kind: "insert", ref: "picker", title: "Picker", data: { code: "picker = 1" },
        updates: [{ id: s.getEmbeds()[0].id, data: { code: "chart(picker)" } }],
      }),
    });
    s.insertEmbed({ ref: "chart", title: "Chart", data: { code: "chart()" } }, { origin: { x: 500, y: 100 }, size: { w: 300, h: 200 } });
    key(s, "p");
    drag(s, line({ x: 100, y: 400 }, { x: 300, y: 400 }));
    key(s, "s");
    drag(s, box({ x: 80, y: 380, w: 240, h: 40 }));
    const before = changes.length;
    await s.ask("");
    expect(changes.slice(before).filter((c) => c !== "Fit Embed")).toEqual(["Ask Claude"]);
    expect(s.getEmbeds().map((e) => [e.ref, e.data?.code])).toEqual([["chart", "chart(picker)"], ["picker", "picker = 1"]]);
    key(s, "z", mod());
    expect(s.getEmbeds().map((e) => [e.ref, e.data?.code])).toEqual([["chart", "chart()"]]);
  });

  test("Ask takes one card at a time", async () => {
    let asked = 0;
    const { sketcher: s } = await setup({ ask: async () => (asked++, { kind: "none" }) });
    s.insertEmbed({ ref: "a", title: "A", data: null }, { origin: { x: 100, y: 100 }, size: { w: 200, h: 100 } });
    s.insertEmbed({ ref: "b", title: "B", data: null }, { origin: { x: 400, y: 100 }, size: { w: 200, h: 100 } });
    s.selectAll();
    key(s, "k", mod());
    expect(s.root.querySelector<HTMLElement>(".sk-ask")!.hidden).toBe(true);
    await s.ask("combine them");
    expect(asked).toBe(0);
  });

  test("nothing changes if the handwriting is erased mid-ask, or the ask is cancelled", async () => {
    const first = deferred<AskResult>();
    const signals: AbortSignal[] = [];
    const { sketcher: s } = await setup({
      ask: (req) => {
        signals.push(req.signal);
        return signals.length === 1 ? first.promise : new Promise<AskResult>(() => {});
      },
    });
    drag(s, line({ x: 200, y: 200 }, { x: 500, y: 200 }));
    s.selectAll();
    const done = s.ask("x");
    await until(() => signals.length === 1);
    key(s, "e");
    drag(s, line({ x: 300, y: 150 }, { x: 300, y: 250 }));
    first.resolve({ kind: "insert", ref: "x", title: "X", data: null });
    await done;
    expect(s.getEmbeds()).toHaveLength(0);

    key(s, "z", mod());
    s.selectAll();
    const second = s.ask("y");
    await until(() => signals.length === 2);
    key(s, "Escape");
    expect(signals[1].aborted).toBe(true);
    expect(s.isConverting).toBe(false);
    await second;
  });

  test("the Ask prompt opens from the selection bar shortcut", async () => {
    const { sketcher: s } = await setup({ ask: async () => ({ kind: "none" }) });
    drag(s, line({ x: 200, y: 200 }, { x: 500, y: 200 }));
    s.selectAll();
    key(s, "k", mod());
    const prompt = s.root.querySelector<HTMLElement>(".sk-ask")!;
    expect(prompt.hidden).toBe(false);
    const text = prompt.querySelector("textarea")!;
    expect(document.activeElement === text || s.root.contains(document.activeElement)).toBe(true);
    text.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    expect(prompt.hidden).toBe(true);
  });

  test("↩ with nothing typed sends the sketch alone; only a failed prompt is offered again", async () => {
    const prompts: string[] = [];
    let fail = false;
    const { sketcher: s } = await setup({
      ask: async (req) => {
        prompts.push(req.prompt);
        if (fail) throw new Error("nope");
        return { kind: "insert", ref: `c${prompts.length}`, title: "C", data: null };
      },
    });
    const prompt = s.root.querySelector<HTMLElement>(".sk-ask")!;
    const text = prompt.querySelector("textarea")!;
    const enter = () => text.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    const sketchAndOpen = (y: number) => {
      key(s, "p");
      drag(s, line({ x: 200, y }, { x: 500, y }));
      key(s, "s");
      drag(s, box({ x: 180, y: y - 20, w: 340, h: 40 }));
      key(s, "k", mod());
    };

    sketchAndOpen(100);
    expect(text.value).toBe("");
    enter();
    await until(() => !s.isConverting && s.getEmbeds().length === 1);
    expect(prompts).toEqual([""]);

    sketchAndOpen(400);
    text.value = "a slider";
    enter();
    await until(() => !s.isConverting && s.getEmbeds().length === 2);
    // It worked, so the next sketch starts from an empty prompt rather than repeating it.
    sketchAndOpen(600);
    expect(text.value).toBe("");
    fail = true;
    text.value = "a dropdown";
    enter();
    await until(() => prompts.length === 3 && !s.isConverting);
    s.selectAll();
    key(s, "k", mod());
    expect(text.value).toBe("a dropdown");
  });
});
