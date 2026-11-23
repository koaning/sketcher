import { describe, expect, test } from "vitest";
import { decodeFragment, encodeFragment, parseDrawing, serializeDrawing } from "../../src/core/codec";
import {
  arrowLinks, boundsOfIDs, embedding, fragment, inserting, refiningEmbed, removing, revertingEmbedToInk, scaling, translating,
  updatingEmbed,
} from "../../src/core/edits";
import { embedAt, embedsInLasso } from "../../src/core/hitTest";
import { type Drawing, EMBED_HEADER, contentBounds, embedBounds, emptyDrawing, isEmpty } from "../../src/core/model";
import { embedItem, line, p, stroke } from "../helpers";

describe("embeds", () => {
  test("arrows between the selection and cards around it, pointing where their heads are", () => {
    const slider = embedItem("slider", p(0, 0), { w: 300, h: 100 });
    const chart = embedItem("chart", p(700, 0), { w: 300, h: 200 });
    const picker = line(p(300, 400), p(450, 400));
    // slider -> picker, drawn from the slider; picker -> chart, drawn backwards with a head at the chart.
    const fromSlider = line(p(150, 110), p(370, 385));
    const intoChart = line(p(690, 150), p(460, 395));
    const head = stroke([p(675, 140), p(690, 150), p(680, 165)]);
    const stray = line(p(100, 600), p(200, 600));
    const d: Drawing = { ...emptyDrawing("plain"), strokes: [picker, fromSlider, intoChart, head, stray], embeds: [slider, chart] };
    const links = arrowLinks(d, new Set([picker.id]));
    expect(links.map((l) => [l.from?.ref ?? "selection", l.to?.ref ?? "selection"])).toEqual([
      ["slider", "selection"],
      ["selection", "chart"],
    ]);
  });

  test("round trip, with host data", () => {
    const e = embedItem("slider", p(10, 20), { w: 320, h: 120 }, { scale: 1.5, ink: [line(p(0, 0), p(5, 5))], data: { code: "x = 1", n: [1, 2] } });
    const drawing: Drawing = { ...emptyDrawing(), embeds: [e] };
    expect(parseDrawing(serializeDrawing(drawing))).toEqual(drawing);
    expect(decodeFragment(JSON.parse(JSON.stringify(encodeFragment({ strokes: [], math: [], embeds: [e] }))))).toEqual({
      strokes: [], math: [], embeds: [e],
    });
  });

  test("boards without embeds are written exactly as before", () => {
    const text = serializeDrawing(emptyDrawing());
    expect(text).toBe('{"background":"dots","math":[],"strokes":[],"version":2}');
    expect(parseDrawing(text).embeds).toEqual([]);
  });

  test("bad embeds are rejected", () => {
    const bad = '{"version":2,"strokes":[],"background":"dots","embeds":[{"id":"A","ref":"x","origin":[0,0],"size":[0,10]}]}';
    expect(() => parseDrawing(bad)).toThrow();
    const minimal = '{"version":2,"strokes":[],"background":"dots","embeds":[{"id":"a","ref":"x","origin":[0,0],"size":[10,10]}]}';
    expect(parseDrawing(minimal).embeds[0]).toMatchObject({ id: "A", title: "", scale: 1, ink: [], data: null });
  });

  test("bounds and emptiness count embeds", () => {
    const e = embedItem("a", p(100, 100), { w: 200, h: 100 }, { scale: 2 });
    expect(embedBounds(e)).toEqual({ x: 100, y: 100, w: 400, h: 200 });
    const d = { ...emptyDrawing(), embeds: [e] };
    expect(isEmpty(d)).toBe(false);
    expect(contentBounds(d)).toEqual(embedBounds(e));
    expect(boundsOfIDs(d, new Set([e.id]))).toEqual(embedBounds(e));
  });

  test("embedding takes the strokes as ink", () => {
    const a = line(p(0, 0), p(10, 0)), b = line(p(0, 50), p(10, 50));
    const d = { ...emptyDrawing(), strokes: [a, b] };
    const { drawing, id } = embedding(d, new Set([a.id]), p(0, 0), { w: 300, h: 200 }, { ref: "s", title: "S", data: { code: "1" } });
    expect(drawing.strokes).toEqual([b]);
    expect(drawing.embeds).toHaveLength(1);
    expect(drawing.embeds[0]).toMatchObject({ id, ref: "s", title: "S", scale: 1, ink: [a], data: { code: "1" } });
    const reverted = revertingEmbedToInk(drawing, id)!;
    expect(reverted.drawing.embeds).toEqual([]);
    expect(reverted.drawing.strokes).toEqual([b, a]);
    expect([...reverted.ids]).toEqual([a.id]);
  });

  test("refining folds notes into the ink and patches the content", () => {
    const note = line(p(0, 0), p(10, 10));
    const e = embedItem("plot", p(0, 0), undefined, { data: { code: "old" } });
    const d = { ...emptyDrawing(), strokes: [note], embeds: [e] };
    const next = refiningEmbed(d, e.id, new Set([note.id]), { data: { code: "new" }, title: "Plot" });
    expect(next.strokes).toEqual([]);
    expect(next.embeds[0]).toMatchObject({ ref: "plot", title: "Plot", data: { code: "new" }, ink: [note] });
    expect(updatingEmbed(next, e.id, { size: { w: 10, h: 10 } }).embeds[0].size).toEqual({ w: 10, h: 10 });
  });

  test("move, resize, delete, copy and paste carry embeds and their ink", () => {
    const ink = line(p(10, 10), p(20, 10));
    const e = embedItem("a", p(0, 0), { w: 100, h: 50 }, { ink: [ink] });
    const d = { ...emptyDrawing(), embeds: [e] };
    const ids = new Set([e.id]);
    const moved = translating(d, ids, { dx: 5, dy: 7 }).embeds[0];
    expect(moved.origin).toEqual(p(5, 7));
    expect(moved.ink[0].points[0]).toEqual(p(15, 17));
    const scaled = scaling(d, ids, 2, p(0, 0)).embeds[0];
    expect(scaled.scale).toBe(2);
    expect(scaled.size).toEqual({ w: 100, h: 50 });
    expect(scaled.ink[0].points[0]).toEqual(p(20, 20));
    expect(removing(d, ids).embeds).toEqual([]);
    const frag = fragment(d, ids);
    expect(frag.embeds).toEqual([e]);
    const pasted = inserting(d, frag, { dx: 1, dy: 1 });
    expect(pasted.drawing.embeds).toHaveLength(2);
    const copy = pasted.drawing.embeds[1];
    expect(copy.id).not.toBe(e.id);
    expect(copy.ink[0].id).not.toBe(ink.id);
    expect(copy.ref).toBe("a");
    expect([...pasted.ids]).toEqual([copy.id]);
  });

  test("hit testing: lasso by center, header vs body", () => {
    const e = embedItem("a", p(100, 100), { w: 200, h: 100 }, { scale: 2 });
    const lasso = [p(250, 150), p(400, 150), p(400, 250), p(250, 250)];
    expect(embedsInLasso(lasso, [e])).toEqual([e.id]);
    expect(embedsInLasso([p(0, 0), p(50, 0), p(50, 50)], [e])).toEqual([]);
    expect(embedAt(p(110, 100 + EMBED_HEADER * 2 - 1), [e])).toEqual({ id: e.id, part: "header" });
    expect(embedAt(p(110, 100 + EMBED_HEADER * 2 + 1), [e])).toEqual({ id: e.id, part: "body" });
    expect(embedAt(p(99, 150), [e])).toBeNull();
    expect(embedAt(p(99, 150), [e], 2)).not.toBeNull();
  });
});
