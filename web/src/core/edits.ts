// Editing operations on a drawing. Strokes and math items share one ID space. All are pure.
import { type Point, type Rect, union } from "./geometry";
import { type Drawing, type Fragment, type MathItem, type Stroke, mathBounds, newID, strokeBounds } from "./model";

export interface Vector {
  dx: number;
  dy: number;
}

export function translateStroke(s: Stroke, d: Vector): Stroke {
  return { ...s, points: s.points.map((p) => ({ x: p.x + d.dx, y: p.y + d.dy })) };
}

const scalePoint = (p: Point, f: number, a: Point): Point => ({ x: a.x + (p.x - a.x) * f, y: a.y + (p.y - a.y) * f });

/** Scales points and line width about `anchor`. */
export function scaleStroke(s: Stroke, f: number, anchor: Point): Stroke {
  return { ...s, points: s.points.map((p) => scalePoint(p, f, anchor)), width: s.width * f };
}

export function translateMath(m: MathItem, d: Vector): MathItem {
  return { ...m, origin: { x: m.origin.x + d.dx, y: m.origin.y + d.dy }, ink: m.ink.map((s) => translateStroke(s, d)) };
}

/** Scales position, size and font size about `anchor` (and the hidden ink with it). */
export function scaleMath(m: MathItem, f: number, anchor: Point): MathItem {
  return {
    ...m,
    origin: scalePoint(m.origin, f, anchor),
    size: { w: m.size.w * f, h: m.size.h * f },
    fontSize: m.fontSize * f,
    ink: m.ink.map((s) => scaleStroke(s, f, anchor)),
  };
}

export function allIDs(d: Drawing): Set<string> {
  return new Set([...d.strokes.map((s) => s.id), ...d.math.map((m) => m.id)]);
}

/** Union of the bounds of the items with these IDs. */
export function boundsOfIDs(d: Drawing, ids: ReadonlySet<string>): Rect | null {
  let r: Rect | null = null;
  for (const s of d.strokes) if (ids.has(s.id)) r = union(r, strokeBounds(s));
  for (const m of d.math) if (ids.has(m.id)) r = union(r, mathBounds(m));
  return r;
}

export function translating(d: Drawing, ids: ReadonlySet<string>, v: Vector): Drawing {
  return {
    ...d,
    strokes: d.strokes.map((s) => (ids.has(s.id) ? translateStroke(s, v) : s)),
    math: d.math.map((m) => (ids.has(m.id) ? translateMath(m, v) : m)),
  };
}

/** Uniformly scales the items with these IDs about `anchor`. */
export function scaling(d: Drawing, ids: ReadonlySet<string>, f: number, anchor: Point): Drawing {
  return {
    ...d,
    strokes: d.strokes.map((s) => (ids.has(s.id) ? scaleStroke(s, f, anchor) : s)),
    math: d.math.map((m) => (ids.has(m.id) ? scaleMath(m, f, anchor) : m)),
  };
}

export function removing(d: Drawing, ids: ReadonlySet<string>): Drawing {
  return { ...d, strokes: d.strokes.filter((s) => !ids.has(s.id)), math: d.math.filter((m) => !ids.has(m.id)) };
}

export function fragment(d: Drawing, ids: ReadonlySet<string>): Fragment {
  return { strokes: d.strokes.filter((s) => ids.has(s.id)), math: d.math.filter((m) => ids.has(m.id)) };
}

/** Adds a copy of `fragment` (with fresh IDs) moved by `offset`. Returns the new drawing and IDs. */
export function inserting(d: Drawing, f: Fragment, offset: Vector): { drawing: Drawing; ids: Set<string> } {
  const ids = new Set<string>();
  const strokes = f.strokes.map((s) => {
    const copy = { ...translateStroke(s, offset), id: newID() };
    ids.add(copy.id);
    return copy;
  });
  const math = f.math.map((m) => {
    const moved = translateMath(m, offset);
    const copy = { ...moved, id: newID(), ink: moved.ink.map((s) => ({ ...s, id: newID() })) };
    ids.add(copy.id);
    return copy;
  });
  return { drawing: { ...d, strokes: [...d.strokes, ...strokes], math: [...d.math, ...math] }, ids };
}

/** Replaces the strokes with a math item that keeps them as its `ink`. Null if none of them exist. */
export function converting(
  d: Drawing, strokeIDs: ReadonlySet<string>, latex: string, fontSize: number, frame: Rect,
): { drawing: Drawing; id: string } | null {
  const source = d.strokes.filter((s) => strokeIDs.has(s.id));
  if (source.length === 0) return null;
  // Take the most used palette slot, preferring pen strokes over highlighter. Ties go to the lower slot.
  const pens = source.filter((s) => s.tool === "pen");
  const colored = pens.length > 0 ? pens : source;
  const counts = new Map<number, number>();
  for (const s of colored) counts.set(s.swatch ?? -1, (counts.get(s.swatch ?? -1) ?? 0) + 1);
  let slot = 0, best = -1;
  for (const [key, n] of counts) {
    if (n > best || (n === best && key < slot)) {
      slot = key;
      best = n;
    }
  }
  const color = (colored.find((s) => (s.swatch ?? -1) === slot) ?? colored[0]).color;
  const item: MathItem = {
    id: newID(), latex, origin: { x: frame.x, y: frame.y }, fontSize, size: { w: frame.w, h: frame.h },
    color, swatch: slot >= 0 ? slot : null, ink: source,
  };
  return {
    drawing: { ...d, strokes: d.strokes.filter((s) => !strokeIDs.has(s.id)), math: [...d.math, item] },
    id: item.id,
  };
}

/** Puts a converted item's handwriting back on the ink layer. Returns the restored stroke IDs. */
export function revertingToInk(d: Drawing, mathID: string): { drawing: Drawing; ids: Set<string> } | null {
  const item = d.math.find((m) => m.id === mathID);
  if (!item || item.ink.length === 0) return null;
  return {
    drawing: { ...d, math: d.math.filter((m) => m.id !== mathID), strokes: [...d.strokes, ...item.ink] },
    ids: new Set(item.ink.map((s) => s.id)),
  };
}

/** Changes an item's LaTeX, keeping its font size and top-left corner. */
export function editingLatex(d: Drawing, mathID: string, latex: string, size: { w: number; h: number }): Drawing {
  return { ...d, math: d.math.map((m) => (m.id === mathID ? { ...m, latex, size } : m)) };
}
