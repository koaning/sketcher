import { afterEach, describe, expect, test } from "vitest";
import type { ConnectRequest, ConnectResult, SketcherOptions } from "../../src/canvas/sketcher";
import { embedBounds } from "../../src/core/model";
import { pointOnWire, wireCurve } from "../../src/core/wires";
import { box, click, drag, key, line, mod, mount } from "./harness";

let cleanup: (() => void) | null = null;
afterEach(() => {
  cleanup?.();
  cleanup = null;
});

/** A board with a slider card on the left and a chart card on the right. */
async function setup(options: SketcherOptions = {}) {
  const m = await mount({ describeEmbed: (e) => (e.ref === "slider" ? [{ name: "amplitude", detail: "slider = 3" }] : []), ...options });
  cleanup = m.cleanup;
  const s = m.sketcher;
  s.insertEmbed({ ref: "slider", title: "Slider", data: { code: "amplitude = 3" } }, { origin: { x: 100, y: 100 }, size: { w: 300, h: 100 } });
  s.insertEmbed({ ref: "chart", title: "Chart", data: { code: "chart()" } }, { origin: { x: 700, y: 100 }, size: { w: 300, h: 200 } });
  s.setTool("pen");
  s.render();
  const [slider, chart] = s.getEmbeds();
  return { ...m, slider, chart };
}

const promptOf = (root: HTMLElement) => root.querySelector<HTMLElement>(".sk-ask")!;
const textOf = (root: HTMLElement) => promptOf(root).querySelector("textarea")!;
const enter = (root: HTMLElement) => textOf(root).dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));

async function until(check: () => boolean, ms = 2000) {
  const start = performance.now();
  while (!check()) {
    if (performance.now() - start > ms) throw new Error("timed out");
    await new Promise((r) => setTimeout(r, 10));
  }
}

describe("connecting cards", () => {
  test("no Connect tool without a host that can connect", async () => {
    const { sketcher: s } = await setup();
    key(s, "c");
    expect(s.tools.tool).toBe("pen");
    const button = s.root.querySelector<HTMLButtonElement>('.sk-palette button[title^="Connect"]')!;
    expect(button.hidden).toBe(true);
  });

  test("dragging from one card to another opens the prompt with the source's outputs", async () => {
    const requests: ConnectRequest[] = [];
    const { sketcher: s, slider, chart, changes } = await setup({
      connect: async (req) => {
        requests.push(req);
        return { kind: "link", label: "amplitude", data: { helpers: [] }, updates: [{ id: req.to.id, data: { code: "chart(amplitude.value)" } }] };
      },
    });
    key(s, "c");
    expect(s.tools.tool).toBe("connect");
    drag(s, line({ x: 250, y: 150 }, { x: 850, y: 200 }));
    const prompt = promptOf(s.root);
    expect(prompt.hidden).toBe(false);
    expect(prompt.textContent).toContain("Connect “Slider” → “Chart”");
    const chip = prompt.querySelector<HTMLButtonElement>(".sk-ask-chip")!;
    expect(chip.textContent).toContain("amplitude");
    textOf(s.root).value = "scale it by";
    chip.click();
    expect(textOf(s.root).value).toBe("scale it by amplitude");

    const before = changes.length;
    enter(s.root);
    await until(() => s.getLinks().length === 1);
    expect(requests[0]).toMatchObject({ prompt: "scale it by amplitude", link: null });
    expect(requests[0].from.id).toBe(slider.id);
    expect(requests[0].to.id).toBe(chart.id);
    expect(requests[0].context.length).toBeGreaterThan(100);
    expect(s.getLinks()[0]).toMatchObject({ from: slider.id, to: chart.id, label: "amplitude", data: { helpers: [] } });
    expect(s.getEmbeds()[1].data).toEqual({ code: "chart(amplitude.value)" });
    // One undo step takes both back.
    expect(changes.slice(before).filter((c) => c !== "Fit Embed")).toEqual(["Connect"]);
    key(s, "z", mod());
    expect(s.getLinks()).toHaveLength(0);
    expect(s.getEmbeds()[1].data).toEqual({ code: "chart()" });
  });

  test("dropping on empty paper or the same card, or Esc in the prompt, connects nothing", async () => {
    let asked = 0;
    const { sketcher: s } = await setup({ connect: async () => (asked++, { kind: "none" }) });
    key(s, "c");
    drag(s, line({ x: 250, y: 150 }, { x: 500, y: 500 }));
    drag(s, line({ x: 250, y: 150 }, { x: 300, y: 160 }));
    expect(promptOf(s.root).hidden).toBe(true);
    drag(s, line({ x: 250, y: 150 }, { x: 850, y: 200 }));
    expect(promptOf(s.root).hidden).toBe(false);
    textOf(s.root).dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    expect(promptOf(s.root).hidden).toBe(true);
    expect(asked).toBe(0);
    expect(s.getLinks()).toHaveLength(0);
  });

  test("a selected link can be asked about again, and deleted with what the host undoes", async () => {
    let answer: ConnectResult = { kind: "link", label: "amplitude", data: { v: 1 } };
    const requests: ConnectRequest[] = [];
    const { sketcher: s, chart, changes } = await setup({
      connect: async (req) => (requests.push(req), answer),
      disconnect: async () => [{ id: chart.id, data: { code: "chart()" } }],
    });
    key(s, "c");
    drag(s, line({ x: 250, y: 150 }, { x: 850, y: 200 }));
    enter(s.root);
    await until(() => s.getLinks().length === 1);
    const link = s.getLinks()[0];

    // Selected after connecting; ⌘K asks about the same link.
    key(s, "s");
    s.selectLink(link.id);
    key(s, "k", mod());
    expect(promptOf(s.root).textContent).toContain("How should “Slider” → “Chart” change?");
    answer = { kind: "link", label: "frequency", data: { v: 2 } };
    textOf(s.root).value = "use it as the frequency";
    enter(s.root);
    await until(() => s.getLinks()[0]?.label === "frequency");
    expect(requests[1].link?.id).toBe(link.id);
    expect(s.getLinks()).toHaveLength(1);
    expect(changes.at(-1)).toBe("Change Connection");

    s.selectLink(link.id);
    s.updateEmbed(chart.id, { data: { code: "chart(amplitude.value)" } });
    key(s, "Backspace");
    await until(() => s.getLinks().length === 0);
    expect(changes.at(-1)).toBe("Disconnect");
    expect(s.getEmbeds()[1].data).toEqual({ code: "chart()" });
    key(s, "z", mod());
    expect(s.getLinks()).toHaveLength(1);
    expect(s.getEmbeds()[1].data).toEqual({ code: "chart(amplitude.value)" });
  });

  test("links show while a card is selected; clicking one selects it", async () => {
    const { sketcher: s, slider, chart } = await setup({ connect: async () => ({ kind: "link", label: "x", data: null }) });
    await s.connect(slider.id, chart.id, "");
    const link = s.getLinks()[0];
    key(s, "s");
    // Nothing selected or hovered: the wire isn't showing, so a click there lassos instead.
    s.setSelection([]);
    s.render();
    click(s, { x: 550, y: 160 });
    expect(s.getSelectedLink()).toBeNull();
    s.setSelection([slider.id]);
    s.render();
    const overlay = s.root.querySelector<HTMLCanvasElement>(".sk-overlay")!;
    const dpr = window.devicePixelRatio || 1;
    const alphaAt = (x: number, y: number) => overlay.getContext("2d")!.getImageData(x * dpr, y * dpr, 1, 1).data[3];
    // The view is at 100%, so canvas and view coordinates agree.
    const frame = (id: string) => embedBounds(s.getEmbeds().find((e) => e.id === id)!);
    const on = pointOnWire(wireCurve(frame(slider.id), frame(chart.id)), 0.3);
    expect(alphaAt(Math.round(on.x), Math.round(on.y))).toBeGreaterThan(0);
    click(s, on);
    expect(s.getSelectedLink()?.id).toBe(link.id);
    expect(s.getSelection().size).toBe(0);
    // Deleting a card takes its links with it.
    s.setSelection([chart.id]);
    s.deleteSelection();
    expect(s.getLinks()).toHaveLength(0);
  });

  test("the host's dependencies decide which links are broken and which wires are ghosts", async () => {
    const { sketcher: s, slider, chart } = await setup({ connect: async () => ({ kind: "link", label: "x", data: null }) });
    s.insertEmbed({ ref: "table", title: "Table", data: null }, { origin: { x: 100, y: 400 }, size: { w: 300, h: 100 } });
    await s.connect(slider.id, chart.id, "");
    s.setWires([{ from: "slider", to: "table", label: "amplitude" }]);
    const states = () =>
      (s as unknown as { drawnWires(): { state: string; label: string }[] }).drawnWires().map((w) => [w.state, w.label]);
    expect(states()).toEqual([["broken", "x"], ["ghost", "amplitude"]]);
    s.setWires([{ from: "slider", to: "chart", label: "amplitude" }]);
    expect(states()).toEqual([["linked", "amplitude"]]);
  });

  test("a lasso of both cards copies the link with them", async () => {
    const { sketcher: s, slider, chart } = await setup({ connect: async () => ({ kind: "link", label: "x", data: null }) });
    await s.connect(slider.id, chart.id, "");
    key(s, "s");
    drag(s, box({ x: 80, y: 80, w: 960, h: 260 }));
    expect(s.getSelection().size).toBe(2);
    key(s, "c", mod());
    await new Promise((r) => setTimeout(r, 20));
    key(s, "v", mod());
    await new Promise((r) => setTimeout(r, 20));
    expect(s.getEmbeds()).toHaveLength(4);
    expect(s.getLinks()).toHaveLength(2);
  });
});
