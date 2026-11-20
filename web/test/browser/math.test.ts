import { describe, expect, test } from "vitest";
import { emptyDrawing, newID, rgba } from "../../src/core/model";
import { Theme } from "../../src/core/theme";
import { MAX_FONT_SIZE, MIN_FONT_SIZE, fallbackSize, fitMath, mathSize } from "../../src/math/mathRenderer";
import { isValidLatex } from "../../src/math/typeset";
import { renderImageReady } from "../../src/render/export";

describe("math renderer", () => {
  test("layout of valid and invalid LaTeX", () => {
    const size = mathSize("\\frac{a}{b}+x^2", 40)!;
    expect(size.w).toBeGreaterThan(40);
    expect(size.h).toBeGreaterThan(40);
    expect(mathSize("\\frac{a}{b}+x^2", 80)!.w).toBeGreaterThan(size.w * 1.8);
    expect(mathSize("\\frac{", 40)).toBeNull();
    expect(isValidLatex("")).toBe(false);
    expect(isValidLatex("\\notacommand{x}")).toBe(false);
    expect(fallbackSize("\\frac{", 40).w).toBeGreaterThan(40);
  });

  test("MathJax covers what SwiftMath needed rewrites for", () => {
    for (const latex of [
      "\\dfrac{1}{2}", "\\operatorname{sgn}(x)", "\\begin{align} a &= b \\\\ c &= d \\end{align}",
      "\\begin{aligned} a &= b \\end{aligned}", "\\boxed{x}", "\\overset{!}{=}", "\\xrightarrow{f}",
      "\\begin{cases} 1 & x > 0 \\\\ 0 & \\text{else} \\end{cases}", "\\iint_D f", "\\pmod{3}",
    ]) {
      expect(isValidLatex(latex), latex).toBe(true);
    }
  });

  test("fit matches the ink height", () => {
    const ink = { x: 100, y: 200, w: 120, h: 60 };
    const { fontSize, frame } = fitMath("x^2", ink);
    expect(fontSize).toBeGreaterThanOrEqual(MIN_FONT_SIZE);
    expect(fontSize).toBeLessThanOrEqual(MAX_FONT_SIZE);
    expect(frame.x).toBe(ink.x);
    expect(Math.abs(frame.y + frame.h / 2 - (ink.y + ink.h / 2))).toBeLessThan(0.5);
    expect(Math.abs(frame.h - ink.h)).toBeLessThan(ink.h * 0.25);
  });

  test("export includes math", async () => {
    const latex = "\\int_0^1 x^2\\,dx";
    const { fontSize, frame } = fitMath(latex, { x: 0, y: 0, w: 200, h: 80 });
    const item = {
      id: newID(), latex, origin: { x: frame.x, y: frame.y }, fontSize, size: { w: frame.w, h: frame.h },
      color: rgba(0, 0, 0), swatch: 2, ink: [],
    };
    const bad = {
      id: newID(), latex: "\\frac{", origin: { x: 0, y: 120 }, fontSize: 24, size: fallbackSize("\\frac{", 24),
      color: rgba(0, 0, 0), swatch: 0, ink: [],
    };
    const canvas = (await renderImageReady({ ...emptyDrawing(), math: [item, bad] }, Theme.light, 2, 16))!;
    expect(canvas.width).toBeGreaterThanOrEqual(frame.w * 2);
    const data = canvas.getContext("2d")!.getImageData(0, 0, canvas.width, canvas.height).data;
    let blue = 0, red = 0;
    for (let i = 0; i < data.length; i += 4) {
      if (data[i + 2] > 150 && data[i] < 100) blue++; // the integral, in the blue swatch
      if (data[i] > 180 && data[i + 1] < 90 && data[i + 2] < 90) red++; // the invalid item's underline
    }
    expect(blue).toBeGreaterThan(100);
    expect(red).toBeGreaterThan(10);
  });
});
