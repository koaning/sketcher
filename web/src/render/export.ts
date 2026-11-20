import { integral, outset } from "../core/geometry";
import { type Drawing, contentBounds } from "../core/model";
import { type Theme, css } from "../core/theme";
import { prepareMath } from "../math/mathRenderer";
import { drawLayers } from "./renderer";

/** Renders both layers onto a paper-colored canvas cropped to the content (plus padding). */
export function renderImage(drawing: Drawing, theme: Theme, scale = 2, padding = 32): HTMLCanvasElement | null {
  const content = contentBounds(drawing);
  if (!content) return null;
  const rect = integral(outset(content, padding));
  const width = Math.floor(rect.w * scale), height = Math.floor(rect.h * scale);
  if (width <= 0 || height <= 0) return null;
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d")!;
  ctx.fillStyle = css(theme.paper);
  ctx.fillRect(0, 0, width, height);
  ctx.setTransform(scale, 0, 0, scale, -rect.x * scale, -rect.y * scale);
  drawLayers(ctx, drawing, theme);
  return canvas;
}

/** Like `renderImage`, after waiting for math images to load. */
export async function renderImageReady(drawing: Drawing, theme: Theme, scale = 2, padding = 32) {
  await prepareMath(drawing.math, theme);
  return renderImage(drawing, theme, scale, padding);
}

export async function renderPNG(drawing: Drawing, theme: Theme, scale = 2, padding = 32): Promise<Blob | null> {
  const canvas = await renderImageReady(drawing, theme, scale, padding);
  if (!canvas) return Promise.resolve(null);
  return new Promise((resolve) => canvas.toBlob(resolve, "image/png"));
}
