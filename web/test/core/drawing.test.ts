import { describe, expect, test } from "vitest";
import { FormatError, parseDrawing, serializeDrawing } from "../../src/core/codec";
import { CURRENT_VERSION, type Drawing, contentBounds, emptyDrawing, mathBounds, rgba } from "../../src/core/model";
import { DARK_PALETTE, LIGHT_PALETTE, Theme } from "../../src/core/theme";
import { line, mathItem, p, stroke } from "../helpers";

describe("drawing", () => {
  test("codable round trip", () => {
    const s = stroke([p(1, 2), p(3.5, -4)], { tool: "marker", color: rgba(0.1, 0.2, 0.3), swatch: 3, width: 12 });
    const drawing: Drawing = { ...emptyDrawing("grid"), strokes: [s] };
    const decoded = parseDrawing(serializeDrawing(drawing));
    expect(decoded).toEqual(drawing);
    expect(decoded.version).toBe(CURRENT_VERSION);
  });

  test("content bounds include line width", () => {
    const b = contentBounds({ strokes: [stroke([p(0, 0), p(10, 20)], { width: 4 })], math: [] })!;
    expect(b.x < 0 && b.y < 0 && b.x + b.w > 10 && b.y + b.h > 20).toBe(true);
    expect(contentBounds(emptyDrawing())).toBeNull();
  });

  test("marker is translucent", () => {
    expect(Theme.light.renderColor(stroke([p(0, 0)], { tool: "marker", width: 10 })).a).toBeLessThan(1);
    expect(Theme.light.renderColor(stroke([p(0, 0)], { width: 2 })).a).toBe(1);
  });

  test("writes the Mac app's format: sorted keys, [x, y] points, no null swatch", () => {
    const s = { ...stroke([p(0, 0), p(5, 5)], { swatch: null, color: rgba(0, 0, 0) }), id: "A" };
    const text = serializeDrawing({ ...emptyDrawing(), strokes: [s] });
    expect(text).toBe(
      '{"background":"dots","math":[],"strokes":[{"color":{"a":1,"b":0,"g":0,"r":0},"id":"A","points":[[0,0],[5,5]],"tool":"pen","width":3}],"version":2}',
    );
  });

  test("rejects files that aren't boards", () => {
    expect(() => parseDrawing("nope")).toThrow(FormatError);
    expect(() => parseDrawing('{"version":2,"strokes":[],"background":"stripes"}')).toThrow(FormatError);
  });
});

describe("theme", () => {
  test("palette strokes follow the theme", () => {
    const s = stroke([p(0, 0)], { swatch: 0 });
    expect(Theme.light.strokeColor(s)).toEqual(LIGHT_PALETTE[0]);
    expect(Theme.dark.strokeColor(s)).toEqual(DARK_PALETTE[0]);
  });

  test("palettes match slot for slot", () => {
    expect(LIGHT_PALETTE.length).toBe(DARK_PALETTE.length);
  });

  test("strokes without a slot stay as drawn", () => {
    const custom = rgba(0.3, 0.6, 0.9);
    const s = stroke([p(0, 0)], { swatch: null, color: custom });
    expect(Theme.light.strokeColor(s)).toEqual(custom);
    expect(Theme.dark.strokeColor(s)).toEqual(custom);
  });

  test("old files without swatch still decode", () => {
    const json =
      '{"version":1,"background":"dots","strokes":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tool":"pen","color":{"r":0,"g":0,"b":0,"a":1},"width":2,"points":[[0,0]]}]}';
    expect(parseDrawing(json).strokes[0].swatch).toBeNull();
  });

  test("math color follows theme", () => {
    expect(Theme.dark.mathColor(mathItem("y", p(0, 0), { w: 0, h: 0 }))).toEqual(DARK_PALETTE[0]);
  });
});

describe("math layer model", () => {
  test("version 1 files decode with an empty math layer", () => {
    const json =
      '{"version":1,"background":"grid","strokes":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tool":"pen","color":{"r":0,"g":0,"b":0,"a":1},"swatch":0,"width":2,"points":[[0,0],[5,5]]}]}';
    const d = parseDrawing(json);
    expect(d.strokes).toHaveLength(1);
    expect(d.math).toEqual([]);
    expect(d.background).toBe("grid");
    expect(d.version).toBe(2);
  });

  test("boards from the Mac app with pictures, text and widgets still open", () => {
    // Layers the web port doesn't show yet (images, texts, widgets such as chart axes) are skipped.
    const json = JSON.stringify({
      version: 5,
      background: "dots",
      strokes: [{ id: "6F9619FF-8B86-D011-B42D-00C04FC964FF", tool: "pen", color: { r: 0, g: 0, b: 0, a: 1 }, swatch: 0, width: 2, points: [[0, 0], [5, 5]] }],
      math: [],
      images: [],
      texts: [],
      widgets: [{ id: "7F9619FF-8B86-D011-B42D-00C04FC964FF", kind: "chartAxes", origin: [24, 48], columns: 12, rows: 8, cellSize: 24 }],
    });
    const d = parseDrawing(json);
    expect(d.strokes).toHaveLength(1);
    expect(d.background).toBe("dots");
  });

  test("math layer round trips", () => {
    const item = mathItem("\\frac{a}{b}", p(5, 6), { w: 20, h: 40 }, { fontSize: 30, swatch: 2, ink: [line(p(0, 0), p(10, 10))] });
    const drawing: Drawing = { ...emptyDrawing("plain"), math: [item] };
    const decoded = parseDrawing(serializeDrawing(drawing));
    expect(decoded).toEqual(drawing);
    expect(contentBounds(decoded)).toEqual(mathBounds(item));
  });
});
