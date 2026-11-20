import { afterEach, describe, expect, test } from "vitest";
import type { Sketcher } from "../../src/canvas/sketcher";
import { boundsOfIDs } from "../../src/core/edits";
import { type Drawing, emptyDrawing, newID, rgba } from "../../src/core/model";
import type { ClaudeReply, RunClaude } from "../../src/math/recognizer";
import { box, click, drag, key, line, mod, mount } from "./harness";

let cleanup: (() => void) | null = null;
afterEach(() => {
  cleanup?.();
  cleanup = null;
});

async function setup(drawing?: Drawing) {
  const m = await mount({ drawing });
  cleanup = m.cleanup;
  return m;
}

/** Two strokes, side by side, in view coordinates at scale 1. */
function drawTwo(s: Sketcher) {
  drag(s, line({ x: 200, y: 200 }, { x: 400, y: 200 }, 20, 3));
  drag(s, line({ x: 600, y: 200 }, { x: 800, y: 200 }, 20, 3));
}

const pasteboardEvent = (type: string, data: DataTransfer) =>
  new ClipboardEvent(type, { clipboardData: data, bubbles: true, cancelable: true });

describe("canvas interaction", () => {
  test("draw, erase and undo", async () => {
    const { sketcher: s, changes } = await setup();
    drawTwo(s);
    expect(s.getDrawing().strokes).toHaveLength(2);
    expect(changes).toEqual(["Pen Stroke", "Pen Stroke"]);

    key(s, "m");
    drag(s, line({ x: 200, y: 300 }, { x: 400, y: 300 }));
    expect(s.getDrawing().strokes[2].tool).toBe("marker");
    expect(s.getDrawing().strokes[2].width).toBe(20);

    key(s, "e");
    drag(s, line({ x: 300, y: 150 }, { x: 300, y: 350 }));
    expect(s.getDrawing().strokes).toHaveLength(1);
    expect(changes.at(-1)).toBe("Erase");

    key(s, "z", mod());
    expect(s.getDrawing().strokes).toHaveLength(3);
    key(s, "z", { ...mod(), shiftKey: true });
    expect(s.getDrawing().strokes).toHaveLength(1);
  });

  test("the pen's eraser end erases", async () => {
    const { sketcher: s } = await setup();
    drawTwo(s);
    drag(s, line({ x: 300, y: 150 }, { x: 300, y: 250 }), { pointerType: "pen", buttons: 32 });
    expect(s.getDrawing().strokes).toHaveLength(1);
  });

  test("lasso, move and delete", async () => {
    const { sketcher: s, changes } = await setup();
    drawTwo(s);
    const [a, b] = s.getDrawing().strokes;
    key(s, "s");
    drag(s, box({ x: 180, y: 160, w: 240, h: 80 }));
    expect([...s.getSelection()]).toEqual([a.id]);

    drag(s, line({ x: 300, y: 200 }, { x: 350, y: 260 }, 5));
    const moved = s.getDrawing().strokes[0];
    expect(moved.points[0].x - a.points[0].x).toBeCloseTo(50);
    expect(moved.points[0].y - a.points[0].y).toBeCloseTo(60);
    expect(s.getDrawing().strokes[1]).toEqual(b);
    expect(changes.at(-1)).toBe("Move");
    expect(s.getSelection().has(a.id)).toBe(true);

    key(s, "Backspace");
    expect(s.getDrawing().strokes).toEqual([b]);
    expect(s.getSelection().size).toBe(0);
  });

  test("clicking empty space clears the selection", async () => {
    const { sketcher: s } = await setup();
    drawTwo(s);
    s.selectAll();
    expect(s.getSelection().size).toBe(2);
    click(s, { x: 500, y: 500 });
    expect(s.getSelection().size).toBe(0);
  });

  test("Escape deselects; switching to a drawing tool deselects", async () => {
    const { sketcher: s } = await setup();
    drawTwo(s);
    s.selectAll();
    key(s, "Escape");
    expect(s.getSelection().size).toBe(0);
    s.selectAll();
    key(s, "p");
    expect(s.getSelection().size).toBe(0);
  });

  test("copy and paste makes fresh copies under the pointer", async () => {
    const { sketcher: s, changes } = await setup();
    drawTwo(s);
    const a = s.getDrawing().strokes[0];
    key(s, "s");
    drag(s, box({ x: 180, y: 160, w: 240, h: 80 }));

    const data = new DataTransfer();
    s.root.focus();
    document.dispatchEvent(pasteboardEvent("copy", data));
    expect(data.getData("application/x-sketcher-fragment")).toContain(a.id);

    // Hover somewhere else, then paste: the copy is centered on the pointer.
    s.root.querySelector("canvas")!.dispatchEvent(
      new PointerEvent("pointermove", { clientX: 300, clientY: 500, bubbles: true }),
    );
    document.dispatchEvent(pasteboardEvent("paste", data));
    const strokes = s.getDrawing().strokes;
    expect(strokes).toHaveLength(3);
    const pasted = strokes[2];
    expect(pasted.id).not.toBe(a.id);
    expect([...s.getSelection()]).toEqual([pasted.id]);
    const c = boundsOfIDs(s.getDrawing(), new Set([pasted.id]))!;
    expect(c.x + c.w / 2).toBeCloseTo(300);
    expect(c.y + c.h / 2).toBeCloseTo(500);
    expect(changes.at(-1)).toBe("Paste");

    document.dispatchEvent(pasteboardEvent("cut", new DataTransfer()));
    expect(s.getDrawing().strokes).toHaveLength(2);
    expect(changes.at(-1)).toBe("Cut");
  });

  test("the resize handle scales the selection", async () => {
    const { sketcher: s, changes } = await setup();
    drag(s, line({ x: 200, y: 200 }, { x: 400, y: 300 }));
    const before = boundsOfIDs(s.getDrawing(), new Set([s.getDrawing().strokes[0].id]))!;
    const widthBefore = s.getDrawing().strokes[0].width;
    s.selectAll();
    // The handle sits on the bottom-right corner of the selection box (bounds outset by 6).
    const corner = { x: before.x + before.w + 6, y: before.y + before.h + 6 };
    const anchor = { x: before.x, y: before.y };
    const target = { x: anchor.x + (corner.x - anchor.x) * 2, y: anchor.y + (corner.y - anchor.y) * 2 };
    drag(s, line(corner, target, 5));
    expect(changes.at(-1)).toBe("Resize");
    const after = boundsOfIDs(s.getDrawing(), new Set([s.getDrawing().strokes[0].id]))!;
    // Scales about the top-left corner (which only moves by the extra line-width padding).
    expect(Math.abs(after.x - before.x)).toBeLessThan(3);
    expect(after.w / before.w).toBeGreaterThan(1.9);
    expect(s.getDrawing().strokes[0].width / widthBefore).toBeGreaterThan(1.6);
  });

  test("math items can be grabbed directly and erased", async () => {
    const item = {
      id: newID(), latex: "x^2", origin: { x: 500, y: 400 }, fontSize: 30, size: { w: 60, h: 40 },
      color: rgba(0, 0, 0), swatch: 0, ink: [],
    };
    const drawing = { ...emptyDrawing(), math: [item] };
    const { sketcher: s } = await setup(drawing);
    // A non-empty board is fitted on first layout, so work in its view coordinates.
    const vp = s.getViewport();
    const center = vp.toView({ x: 530, y: 420 });
    key(s, "s");
    drag(s, line(center, { x: center.x + 100, y: center.y }, 4));
    expect(s.getDrawing().math[0].origin.x).toBeCloseTo(500 + 100 / vp.scale);
    key(s, "e");
    const moved = vp.toView({ x: 630, y: 420 });
    drag(s, line({ x: moved.x, y: moved.y - 60 }, { x: moved.x, y: moved.y + 60 }));
    expect(s.getDrawing().math).toHaveLength(0);
  });

  test("pan and zoom move the viewport", async () => {
    const { sketcher: s } = await setup();
    const canvas = s.root.querySelector("canvas")!;
    canvas.dispatchEvent(new WheelEvent("wheel", { deltaX: 30, deltaY: 40, clientX: 600, clientY: 350, bubbles: true, cancelable: true }));
    expect(s.getViewport().offset).toEqual({ x: -30, y: -40 });
    canvas.dispatchEvent(new WheelEvent("wheel", { deltaY: -50, ctrlKey: true, clientX: 600, clientY: 350, bubbles: true, cancelable: true }));
    expect(s.getViewport().scale).toBeCloseTo(Math.exp(0.5));
    // Middle-drag pans.
    const before = s.getViewport().offset;
    drag(s, line({ x: 100, y: 100 }, { x: 150, y: 120 }, 3), { button: 1 });
    expect(s.getViewport().offset.x - before.x).toBeCloseTo(50);
    expect(s.getDrawing().strokes).toHaveLength(0);
  });

  test("keys don't leak to the host page", async () => {
    const { sketcher: s } = await setup();
    let leaked = 0;
    const listener = () => leaked++;
    document.addEventListener("keydown", listener);
    key(s, "m");
    key(s, "x");
    document.removeEventListener("keydown", listener);
    expect(leaked).toBe(0);
    expect(s.tools.tool).toBe("marker");
  });

  test("background changes and clearing are undoable", async () => {
    const { sketcher: s, changes } = await setup();
    drawTwo(s);
    s.setBackground("grid");
    s.clearCanvas();
    expect(s.getDrawing()).toMatchObject({ strokes: [], background: "grid" });
    s.undo();
    s.undo();
    expect(s.getDrawing().background).toBe("dots");
    expect(s.getDrawing().strokes).toHaveLength(2);
    expect(changes.slice(-2)).toEqual(["Undo Clear Canvas", "Undo Change Background"]);
  });
});

describe("Convert to LaTeX", () => {
  const answer = (latex: string): ClaudeReply => ({
    stdout: JSON.stringify({ type: "result", is_error: false, structured_output: { latex } }),
    stderr: "",
    status: 0,
  });

  /** A recognizer that answers when `release` is called, recording what it was sent. */
  function fakeClaude(reply: ClaudeReply) {
    const requests: string[] = [];
    let release = () => {};
    const run: RunClaude = (r) => {
      requests.push(r.png);
      return new Promise((resolve) => (release = () => resolve(reply)));
    };
    return { run, requests, release: () => release() };
  }

  const settle = () => new Promise((r) => setTimeout(r, 50));

  async function waitFor(condition: () => boolean) {
    for (let i = 0; i < 100 && !condition(); i++) await settle();
  }

  async function setupWith(run: RunClaude) {
    const m = await mount({ recognize: run });
    cleanup = m.cleanup;
    return m;
  }

  test("convert to LaTeX and back", async () => {
    const claude = fakeClaude(answer("x^2"));
    const { sketcher: s, changes } = await setupWith(claude.run);
    drawTwo(s);
    const ink = s.getDrawing().strokes;
    key(s, "s");
    s.selectAll();
    const done = s.convertToLatex();
    await waitFor(() => claude.requests.length > 0);
    expect(s.isConverting).toBe(true);
    expect(claude.requests[0].length).toBeGreaterThan(100); // a base64 PNG
    claude.release();
    await done;

    const d = s.getDrawing();
    expect(d.strokes).toEqual([]);
    expect(d.math).toHaveLength(1);
    expect(d.math[0].latex).toBe("x^2");
    expect(d.math[0].ink).toEqual(ink);
    expect([...s.getSelection()]).toEqual([d.math[0].id]);
    expect(changes.at(-1)).toBe("Convert to LaTeX");

    s.revertToInk();
    expect(s.getDrawing().math).toEqual([]);
    expect(s.getDrawing().strokes).toEqual(ink);
    expect(changes.at(-1)).toBe("Revert to Ink");

    s.undo();
    expect(s.getDrawing().math).toHaveLength(1);
  });

  test("failed recognition leaves the ink alone", async () => {
    const { sketcher: s } = await setupWith(async () => ({ error: "not_found" }));
    drawTwo(s);
    const before = s.getDrawing();
    s.selectAll();
    await s.convertToLatex();
    expect(s.getDrawing()).toBe(before);
    expect(s.root.querySelector(".sk-toast")!.textContent).toContain("Couldn't find Claude Code");
  });

  test("strokes erased while recognizing are not converted", async () => {
    const claude = fakeClaude(answer("x"));
    const { sketcher: s } = await setupWith(claude.run);
    drawTwo(s);
    s.selectAll();
    const done = s.convertToLatex();
    await waitFor(() => claude.requests.length > 0);
    key(s, "e");
    drag(s, line({ x: 300, y: 150 }, { x: 300, y: 250 }));
    claude.release();
    await done;
    expect(s.getDrawing().math).toEqual([]);
    expect(s.getDrawing().strokes).toHaveLength(1);
  });

  test("without a recognizer, converting explains why", async () => {
    const { sketcher: s } = await setup();
    drawTwo(s);
    s.selectAll();
    await s.convertToLatex();
    expect(s.getDrawing().math).toEqual([]);
    expect(s.root.querySelector(".sk-toast")!.textContent).toContain("Python kernel");
  });

  test("edit LaTeX from a double-click", async () => {
    const item = {
      id: newID(), latex: "x^2", origin: { x: 500, y: 300 }, fontSize: 40, size: { w: 60, h: 50 },
      color: rgba(0, 0, 0), swatch: 0, ink: [],
    };
    const { sketcher: s, changes } = await setup({ ...emptyDrawing(), math: [item] });
    const c = s.getViewport().toView({ x: 530, y: 325 });
    key(s, "s");
    click(s, c);
    click(s, c);
    const text = s.root.querySelector<HTMLTextAreaElement>(".sk-editor-text")!;
    expect(s.root.querySelector<HTMLElement>(".sk-editor")!.hidden).toBe(false);
    expect(text.value).toBe("x^2");
    text.value = "\\frac{a}{b}";
    text.dispatchEvent(new Event("input"));
    expect(s.root.querySelector(".sk-editor-preview svg")).not.toBeNull();
    text.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true, ...mod() }));
    const edited = s.getDrawing().math[0];
    expect(edited.latex).toBe("\\frac{a}{b}");
    expect(edited.origin).toEqual(item.origin);
    expect(edited.size.h).toBeGreaterThan(item.size.h); // a fraction is taller
    expect(changes.at(-1)).toBe("Edit LaTeX");
  });

  test("hidden layers can't be selected", async () => {
    const { sketcher: s } = await setup();
    drawTwo(s);
    s.setLayerVisibility({ ink: false });
    s.selectAll();
    expect(s.getSelection().size).toBe(0);
    s.setLayerVisibility({ ink: true });
    s.selectAll();
    expect(s.getSelection().size).toBe(2);
    s.setLayerVisibility({ ink: false });
    expect(s.getSelection().size).toBe(0);
  });
});
