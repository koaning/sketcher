// Reads and writes the `.sketcher` JSON format of the Mac app (Swift Codable):
// points and sizes are `[x, y]` arrays, `swatch` is omitted when nil, keys are sorted.
import type { Point } from "./geometry";
import {
  BACKGROUNDS, CURRENT_VERSION, type Background, type Drawing, type Fragment, type MathItem, type RGBA, type Stroke,
} from "./model";

export class FormatError extends Error {}

type Json = unknown;

function fail(what: string): never {
  throw new FormatError(`Not a Sketcher board: bad ${what}`);
}

function num(v: Json, what: string): number {
  if (typeof v !== "number" || !Number.isFinite(v)) fail(what);
  return v;
}

function obj(v: Json, what: string): Record<string, Json> {
  if (typeof v !== "object" || v === null || Array.isArray(v)) fail(what);
  return v as Record<string, Json>;
}

function arr(v: Json, what: string): Json[] {
  if (!Array.isArray(v)) fail(what);
  return v;
}

function pair(v: Json, what: string): [number, number] {
  const a = arr(v, what);
  if (a.length !== 2) fail(what);
  return [num(a[0], what), num(a[1], what)];
}

function decodeColor(v: Json): RGBA {
  const o = obj(v, "color");
  return { r: num(o.r, "color"), g: num(o.g, "color"), b: num(o.b, "color"), a: num(o.a, "color") };
}

function decodeSwatch(v: Json): number | null {
  return v === undefined || v === null ? null : num(v, "swatch");
}

function decodeID(v: Json): string {
  if (typeof v !== "string") fail("id");
  return v.toUpperCase();
}

export function decodeStroke(v: Json): Stroke {
  const o = obj(v, "stroke");
  if (o.tool !== "pen" && o.tool !== "marker") fail("tool");
  return {
    id: decodeID(o.id),
    tool: o.tool,
    color: decodeColor(o.color),
    swatch: decodeSwatch(o.swatch),
    width: num(o.width, "width"),
    points: arr(o.points, "points").map((p): Point => {
      const [x, y] = pair(p, "point");
      return { x, y };
    }),
  };
}

export function decodeMathItem(v: Json): MathItem {
  const o = obj(v, "math item");
  if (typeof o.latex !== "string") fail("latex");
  const [x, y] = pair(o.origin, "origin");
  const [w, h] = pair(o.size, "size");
  return {
    id: decodeID(o.id),
    latex: o.latex,
    origin: { x, y },
    fontSize: num(o.fontSize, "fontSize"),
    size: { w, h },
    color: decodeColor(o.color),
    swatch: decodeSwatch(o.swatch),
    ink: arr(o.ink, "ink").map(decodeStroke),
  };
}

/** Decodes a board. Version 1 boards (no math layer) are upgraded. */
export function decodeDrawing(v: Json): Drawing {
  const o = obj(v, "board");
  num(o.version, "version");
  if (!BACKGROUNDS.includes(o.background as Background)) fail("background");
  return {
    version: CURRENT_VERSION,
    strokes: arr(o.strokes, "strokes").map(decodeStroke),
    math: o.math === undefined || o.math === null ? [] : arr(o.math, "math").map(decodeMathItem),
    background: o.background as Background,
  };
}

export function decodeFragment(v: Json): Fragment {
  const o = obj(v, "fragment");
  return {
    strokes: arr(o.strokes ?? [], "strokes").map(decodeStroke),
    math: arr(o.math ?? [], "math").map(decodeMathItem),
  };
}

function encodeStroke(s: Stroke): Json {
  const out: Record<string, Json> = {
    color: { ...s.color },
    id: s.id,
    points: s.points.map((p) => [p.x, p.y]),
    tool: s.tool,
    width: s.width,
  };
  if (s.swatch !== null) out.swatch = s.swatch;
  return out;
}

function encodeMathItem(m: MathItem): Json {
  const out: Record<string, Json> = {
    color: { ...m.color },
    fontSize: m.fontSize,
    id: m.id,
    ink: m.ink.map(encodeStroke),
    latex: m.latex,
    origin: [m.origin.x, m.origin.y],
    size: [m.size.w, m.size.h],
  };
  if (m.swatch !== null) out.swatch = m.swatch;
  return out;
}

/** The board as a plain JSON value (what the widget syncs to Python). */
export function encodeDrawing(d: Drawing): Json {
  return {
    background: d.background,
    math: d.math.map(encodeMathItem),
    strokes: d.strokes.map(encodeStroke),
    version: CURRENT_VERSION,
  };
}

export function encodeFragment(f: Fragment): Json {
  return { math: f.math.map(encodeMathItem), strokes: f.strokes.map(encodeStroke) };
}

/** JSON.stringify with keys sorted at every level, like Swift's `.sortedKeys`. */
export function stableStringify(v: Json): string {
  return JSON.stringify(v, (_key, value) => {
    if (value && typeof value === "object" && !Array.isArray(value)) {
      return Object.fromEntries(Object.keys(value).sort().map((k) => [k, (value as Record<string, Json>)[k]]));
    }
    return value;
  });
}

/** `.sketcher` file contents. */
export const serializeDrawing = (d: Drawing): string => stableStringify(encodeDrawing(d));

export const parseDrawing = (text: string): Drawing => {
  let json: Json;
  try {
    json = JSON.parse(text);
  } catch {
    throw new FormatError("Not a Sketcher board: invalid JSON");
  }
  return decodeDrawing(json);
};
