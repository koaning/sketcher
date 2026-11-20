import { describe, expect, test } from "vitest";
import {
  mathItemAt, mathItemsInLasso, mathItemsTouched, pointSegmentDistance, polygonContains, strokeTouched, strokesInLasso,
  strokesTouched,
} from "../../src/core/hitTest";
import { line, mathItem, p, stroke } from "../helpers";

const horizontal = stroke([p(0, 0), p(100, 0)], { width: 2 });

describe("eraser hit testing", () => {
  test("point to segment distance", () => {
    expect(pointSegmentDistance(p(50, 5), p(0, 0), p(100, 0))).toBe(5);
    expect(pointSegmentDistance(p(-3, 4), p(0, 0), p(100, 0))).toBe(5);
  });

  test("a fast swipe that jumps over the stroke still hits it", () => {
    expect(strokeTouched(horizontal, p(50, -50), p(50, 50), 1)).toBe(true);
  });

  test("hits within the radius", () => {
    expect(strokeTouched(horizontal, p(50, 8), p(60, 8), 8)).toBe(true);
    expect(strokeTouched(horizontal, p(50, 30), p(60, 30), 8)).toBe(false);
  });

  test("single point stroke", () => {
    const dot = stroke([p(10, 10)], { width: 4 });
    expect(strokeTouched(dot, p(13, 10), p(13, 10), 2)).toBe(true);
    expect(strokesTouched([dot, horizontal], p(10, 10), p(10, 10), 1)).toEqual([dot.id]);
  });
});

const square = [p(0, 0), p(100, 0), p(100, 100), p(0, 100)];

describe("lasso", () => {
  test("point in polygon", () => {
    expect(polygonContains(square, p(50, 50))).toBe(true);
    expect(polygonContains(square, p(150, 50))).toBe(false);
    expect(polygonContains(square.slice(0, 2), p(50, 0))).toBe(false);
    // Concave "C" shape: the notch is outside.
    const c = [p(0, 0), p(100, 0), p(100, 30), p(30, 30), p(30, 70), p(100, 70), p(100, 100), p(0, 100)];
    expect(polygonContains(c, p(70, 50))).toBe(false);
    expect(polygonContains(c, p(15, 50))).toBe(true);
  });

  test("strokes mostly inside are selected", () => {
    const inside = line(p(10, 50), p(90, 50));
    const mostly = line(p(10, 20), p(140, 20)); // ~70% inside
    const barely = line(p(80, 80), p(300, 80)); // ~10% inside
    const outside = line(p(200, 50), p(300, 50));
    expect(new Set(strokesInLasso(square, [inside, mostly, barely, outside]))).toEqual(new Set([inside.id, mostly.id]));
  });

  test("math items are selected by their center", () => {
    const a = mathItem("x", p(40, 40), { w: 20, h: 20 });
    const b = mathItem("y", p(90, 90), { w: 40, h: 40 });
    expect(mathItemsInLasso(square, [a, b])).toEqual([a.id]);
    expect(mathItemAt(p(100, 100), [a, b])).toBe(b.id);
    expect(mathItemAt(p(0, 0), [a, b])).toBeNull();
  });

  test("the eraser touches math items", () => {
    const a = mathItem("x", p(40, 40), { w: 20, h: 20 });
    // A swipe that crosses the box without either endpoint inside it.
    expect(mathItemsTouched([a], p(0, 50), p(100, 50), 1)).toEqual([a.id]);
    expect(mathItemsTouched([a], p(0, 0), p(10, 0), 1)).toEqual([]);
  });
});
