import { describe, expect, test } from "vitest";
import {
  allIDs, converting, editingLatex, fragment, inserting, removing, revertingToInk, scaling, translating,
} from "../../src/core/edits";
import { type Drawing, emptyDrawing, mathBounds } from "../../src/core/model";
import { line, mathItem, p } from "../helpers";

const board = (d: Partial<Drawing>): Drawing => ({ ...emptyDrawing(), ...d });

describe("edits", () => {
  test("convert then revert restores the ink", () => {
    const a = line(p(0, 0), p(40, 0), { swatch: 2 });
    const b = line(p(0, 20), p(40, 20), { swatch: 2 });
    const other = line(p(300, 0), p(340, 0));
    const drawing = board({ strokes: [a, b, other] });
    const frame = { x: 0, y: 0, w: 50, h: 30 };
    const converted = converting(drawing, new Set([a.id, b.id]), "x^2", 24, frame)!;
    expect(converted.drawing.strokes).toEqual([other]);
    const item = converted.drawing.math[0];
    expect(item.id).toBe(converted.id);
    expect(item.ink).toEqual([a, b]);
    expect(item.swatch).toBe(2);
    expect(mathBounds(item)).toEqual(frame);
    const reverted = revertingToInk(converted.drawing, converted.id)!;
    expect(reverted.drawing.math).toEqual([]);
    expect(new Set(reverted.drawing.strokes)).toEqual(new Set([a, b, other]));
    expect(reverted.ids).toEqual(new Set([a.id, b.id]));
    expect(converting(drawing, new Set(["missing"]), "x", 20, frame)).toBeNull();
  });

  test("conversion color prefers the most used pen slot, ties to the lower slot", () => {
    const strokes = [line(p(0, 0), p(1, 1), { swatch: 3 }), line(p(0, 0), p(1, 1), { swatch: 1 })];
    const converted = converting(board({ strokes }), new Set(strokes.map((s) => s.id)), "x", 20, { x: 0, y: 0, w: 1, h: 1 })!;
    expect(converted.drawing.math[0].swatch).toBe(1);
  });

  test("move, delete, copy and paste", () => {
    const a = line(p(0, 0), p(10, 0));
    const item = mathItem("y", p(0, 0), { w: 10, h: 10 }, { ink: [a] });
    const drawing = board({ strokes: [a], math: [item] });
    const ids = new Set([a.id, item.id]);
    const moved = translating(drawing, ids, { dx: 5, dy: 7 });
    expect(moved.strokes[0].points[0]).toEqual(p(5, 7));
    expect(moved.math[0].origin).toEqual(p(5, 7));
    expect(moved.math[0].ink[0].points[0]).toEqual(p(5, 7)); // hidden ink travels along
    expect(removing(drawing, new Set([item.id])).math).toEqual([]);
    expect(removing(drawing, new Set([item.id])).strokes).toEqual([a]);
    const pasted = inserting(drawing, fragment(drawing, ids), { dx: 16, dy: 16 });
    expect(pasted.drawing.strokes).toHaveLength(2);
    expect(pasted.drawing.math).toHaveLength(2);
    expect(pasted.ids.size).toBe(2);
    expect([...pasted.ids].some((id) => ids.has(id))).toBe(false);
    expect(allIDs(pasted.drawing).size).toBe(4);
    expect(pasted.drawing.math[1].ink[0].id).not.toBe(a.id);
  });

  test("scaling about an anchor", () => {
    const a = line(p(10, 10), p(20, 10));
    const item = mathItem("x", p(10, 20), { w: 10, h: 10 }, { ink: [a] });
    const other = line(p(100, 100), p(110, 100));
    const scaled = scaling(board({ strokes: [a, other], math: [item] }), new Set([a.id, item.id]), 2, p(10, 10));
    expect(scaled.strokes[0].points.at(-1)).toEqual(p(30, 10));
    expect(scaled.strokes[0].width).toBe(a.width * 2);
    expect(scaled.strokes[1]).toBe(other);
    const m = scaled.math[0];
    expect(m.origin).toEqual(p(10, 30));
    expect(m.size).toEqual({ w: 20, h: 20 });
    expect(m.fontSize).toBe(40);
    expect(m.ink[0].points.at(-1)).toEqual(p(30, 10));
  });

  test("editing LaTeX keeps the position", () => {
    const item = mathItem("y", p(3, 4), { w: 10, h: 10 });
    const edited = editingLatex(board({ math: [item] }), item.id, "y^2", { w: 20, h: 15 }).math[0];
    expect(edited.latex).toBe("y^2");
    expect(edited.origin).toEqual(item.origin);
    expect(edited.size).toEqual({ w: 20, h: 15 });
  });
});
