import { describe, expect, test } from "vitest";
import { type PathSink, smoothPath } from "../../src/core/smoothing";
import { Viewport } from "../../src/core/viewport";
import { p } from "../helpers";

describe("viewport", () => {
  test("round trip transform", () => {
    const vp = new Viewport(p(30, -12), 2.5);
    const back = vp.toCanvas(vp.toView(p(7, 11)));
    expect(back.x).toBeCloseTo(7, 9);
    expect(back.y).toBeCloseTo(11, 9);
  });

  test("zoom keeps the anchor fixed", () => {
    const vp = new Viewport(p(10, 20), 1);
    const anchor = p(200, 150);
    const before = vp.toCanvas(anchor);
    const zoomed = vp.zoomed(3, anchor);
    const after = zoomed.toCanvas(anchor);
    expect(after.x).toBeCloseTo(before.x, 9);
    expect(after.y).toBeCloseTo(before.y, 9);
    expect(zoomed.scale).toBe(3);
  });

  test("scale is clamped", () => {
    expect(new Viewport().zoomed(1000, p(0, 0)).scale).toBe(Viewport.maxScale);
    expect(new Viewport().zoomed(0.00001, p(0, 0)).scale).toBe(Viewport.minScale);
  });

  test("fitting centers content and never zooms past 100%", () => {
    const content = { x: 1000, y: 1000, w: 400, h: 200 };
    const vp = Viewport.fitting(content, { w: 800, h: 600 });
    const c = vp.toView(p(1200, 1100));
    expect(c.x).toBeCloseTo(400, 9);
    expect(c.y).toBeCloseTo(300, 9);
    expect(vp.scale).toBe(1);
    expect(Viewport.fitting(null, { w: 800, h: 600 }).equals(new Viewport())).toBe(true);
  });
});

describe("smoothing", () => {
  class Recorder implements PathSink {
    ops: string[] = [];
    last = p(NaN, NaN);
    moveTo(x: number, y: number) {
      this.ops.push("M");
      this.last = p(x, y);
    }
    lineTo(x: number, y: number) {
      this.ops.push("L");
      this.last = p(x, y);
    }
    quadraticCurveTo(_cx: number, _cy: number, x: number, y: number) {
      this.ops.push("Q");
      this.last = p(x, y);
    }
  }

  test("the path ends at the last point", () => {
    const pts = [p(0, 0), p(10, 5), p(20, 0), p(30, 8)];
    const r = smoothPath(pts, new Recorder());
    expect(r.last).toEqual(p(30, 8));
    expect(r.ops).toEqual(["M", "Q", "Q", "L"]);
  });

  test("a single point is a dot", () => {
    expect(smoothPath([p(1, 1)], new Recorder()).ops).toEqual(["M", "L"]);
  });
});
