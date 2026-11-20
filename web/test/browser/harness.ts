import { type Sketcher, createSketcher, type SketcherOptions } from "../../src/canvas/sketcher";
import type { Point } from "../../src/core/geometry";

export const nextFrame = () => new Promise<void>((r) => requestAnimationFrame(() => r()));

/** A sketcher in a fixed-size box, laid out and ready for input. */
export async function mount(options: SketcherOptions = {}, size = { w: 1200, h: 700 }) {
  const host = document.createElement("div");
  host.style.cssText = `position:fixed;left:0;top:0;width:${size.w}px;height:${size.h}px`;
  document.body.append(host);
  const changes: string[] = [];
  const sketcher = createSketcher(host, {
    ...options,
    onChange: (d, name) => {
      changes.push(name);
      options.onChange?.(d, name);
    },
  });
  await nextFrame();
  await nextFrame();
  return {
    sketcher,
    changes,
    canvas: sketcher.root.querySelector("canvas")!,
    cleanup() {
      sketcher.destroy();
      host.remove();
    },
  };
}

let nextPointer = 10;

/** Presses at the first point, moves through the rest and releases at the last (view coordinates). */
export function drag(
  s: Sketcher, points: Point[], opts: { button?: number; pointerType?: string; buttons?: number } = {},
): void {
  const { button = 0, pointerType = "mouse" } = opts;
  const buttons = opts.buttons ?? [1, 4, 2][button];
  const canvas = s.root.querySelector("canvas")!;
  const pointerId = nextPointer++;
  const fire = (type: string, pt: Point, extra: PointerEventInit = {}) =>
    canvas.dispatchEvent(
      new PointerEvent(type, {
        bubbles: true, cancelable: true, composed: true, clientX: pt.x, clientY: pt.y, pointerId, pointerType,
        button, buttons, isPrimary: true, ...extra,
      }),
    );
  fire("pointerdown", points[0]);
  for (const pt of points.slice(1)) fire("pointermove", pt, { button: -1 });
  fire("pointerup", points[points.length - 1], { buttons: 0 });
}

export const click = (s: Sketcher, pt: Point) => drag(s, [pt]);

/** Points along a straight line, with optional wobble so it looks hand drawn. */
export function line(a: Point, b: Point, n = 20, wobble = 0): Point[] {
  return Array.from({ length: n + 1 }, (_, i) => {
    const t = i / n;
    return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t + Math.sin(i * 1.7) * wobble };
  });
}

/** A closed loop around a rectangle, for lassoing. */
export function box(r: { x: number; y: number; w: number; h: number }, n = 10): Point[] {
  const c = [
    { x: r.x, y: r.y }, { x: r.x + r.w, y: r.y }, { x: r.x + r.w, y: r.y + r.h }, { x: r.x, y: r.y + r.h }, { x: r.x, y: r.y },
  ];
  return c.slice(1).flatMap((to, i) => line(c[i], to, n).slice(i === 0 ? 0 : 1));
}

export function key(s: Sketcher, k: string, init: KeyboardEventInit = {}): void {
  s.root.focus();
  const code = /^[0-9]$/.test(k) ? `Digit${k}` : k.length === 1 ? `Key${k.toUpperCase()}` : k;
  s.root.dispatchEvent(new KeyboardEvent("keydown", { key: k, code, bubbles: true, cancelable: true, ...init }));
  s.root.dispatchEvent(new KeyboardEvent("keyup", { key: k, code, bubbles: true, cancelable: true, ...init }));
}

/** Platform ⌘ / Ctrl. */
export const mod = (): KeyboardEventInit =>
  /Mac/.test(navigator.platform) ? { metaKey: true } : { ctrlKey: true };
