import { describe, expect, test } from "vitest";
import { integral, outset } from "../../src/core/geometry";
import { type Drawing, type Stroke, contentBounds, emptyDrawing } from "../../src/core/model";
import { DARK_PALETTE, Theme } from "../../src/core/theme";
import { renderImage, renderPNG } from "../../src/render/export";
import { p, stroke } from "../helpers";

/** Renders at scale 1 and returns a lookup for the RGB value at a canvas point. */
function render(strokes: Stroke[], theme: Theme) {
  const drawing: Drawing = { ...emptyDrawing(), strokes };
  const canvas = renderImage(drawing, theme, 1)!;
  const data = canvas.getContext("2d")!.getImageData(0, 0, canvas.width, canvas.height).data;
  const origin = integral(outset(contentBounds(drawing)!, 32));
  return (x: number, y: number) => {
    const i = ((y - origin.y) * canvas.width + (x - origin.x)) * 4;
    return [data[i], data[i + 1], data[i + 2]];
  };
}

const close = (a: number[], b: number[]) => a.every((v, i) => Math.abs(v - b[i]) <= 1);
const marker = (swatch: number, a: [number, number], b: [number, number]) =>
  stroke([p(...a), p(...b)], { tool: "marker", swatch, width: 20 });
// A horizontal and a vertical stroke crossing at (100, 100).
const horizontal = (swatch: number) => marker(swatch, [0, 100], [200, 100]);
const vertical = (swatch: number) => marker(swatch, [100, 0], [100, 200]);

describe("renderer", () => {
  test("exports a PNG", async () => {
    const s = stroke([p(0, 0), p(100, 50)], { swatch: null });
    const blob = (await renderPNG({ ...emptyDrawing(), strokes: [s] }, Theme.light))!;
    const bytes = new Uint8Array(await blob.arrayBuffer());
    expect([...bytes.slice(0, 4)]).toEqual([0x89, 0x50, 0x4e, 0x47]);
    const canvas = renderImage({ ...emptyDrawing(), strokes: [s] }, Theme.light, 2)!;
    expect(canvas.width > 200 && canvas.height > 100).toBe(true);
    expect(await renderPNG(emptyDrawing(), Theme.light)).toBeNull();
  });

  test("dark export uses slate paper", () => {
    const pixel = render([stroke([p(0, 0), p(50, 50)])], Theme.dark);
    const [r, g, b] = pixel(-30, -30);
    expect(r < 60 && g < 60 && b < 60).toBe(true);
  });

  for (const theme of [Theme.light, Theme.dark]) {
    const name = theme.isDark ? "dark" : "light";

    test(`same-color highlights do not build up (${name})`, () => {
      const pixel = render([horizontal(5), vertical(5)], theme);
      expect(close(pixel(100, 100), pixel(40, 100))).toBe(true);
      expect(close(pixel(100, 100), pixel(100, 40))).toBe(true);
    });

    test(`different-color highlights mix (${name})`, () => {
      const pixel = render([horizontal(5), vertical(2)], theme);
      expect(close(pixel(100, 100), pixel(40, 100))).toBe(false);
      expect(close(pixel(100, 100), pixel(100, 40))).toBe(false);
    });
  }

  test("highlights sit under ink", () => {
    const chalk = stroke([p(0, 100), p(200, 100)], { swatch: 0, width: 6 });
    const pixel = render([chalk, vertical(5)], Theme.dark);
    const white = DARK_PALETTE[0];
    expect(close(pixel(100, 100), [white.r, white.g, white.b].map((v) => Math.round(v * 255)))).toBe(true);
  });
});
