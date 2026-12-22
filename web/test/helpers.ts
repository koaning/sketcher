import type { Point } from "../src/core/geometry";
import { type EmbedItem, type MathItem, type RGBA, type Stroke, type StrokeTool, newID, rgba } from "../src/core/model";
import { LIGHT_PALETTE } from "../src/core/theme";

export const p = (x: number, y: number): Point => ({ x, y });

export function stroke(
  points: Point[], { tool = "pen" as StrokeTool, swatch = 0 as number | null, width = 3, color = undefined as RGBA | undefined } = {},
): Stroke {
  return { id: newID(), tool, color: color ?? LIGHT_PALETTE[swatch ?? 0], swatch, width, points };
}

/** A straight pen stroke from a to b with n segments. */
export function line(a: Point, b: Point, { swatch = 0 as number | null, n = 10 } = {}): Stroke {
  const pts = Array.from({ length: n + 1 }, (_, i) => p(a.x + ((b.x - a.x) * i) / n, a.y + ((b.y - a.y) * i) / n));
  return stroke(pts, { swatch });
}

export function mathItem(
  latex: string, origin: Point, size: { w: number; h: number }, { fontSize = 20, swatch = 0 as number | null, ink = [] as Stroke[] } = {},
): MathItem {
  return { id: newID(), latex, origin, fontSize, size, color: rgba(0, 0, 0), swatch, ink };
}

export function embedItem(
  ref: string, origin: Point, size = { w: 300, h: 200 }, { scale = 1, ink = [] as Stroke[], data = null as Record<string, unknown> | null } = {},
): EmbedItem {
  return { id: newID(), ref, title: ref, origin, size, scale, ink, data };
}
