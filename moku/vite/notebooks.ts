// Points moku's notebook server at this repo's moku/notebooks/ instead of moku's own notebooks/,
// so the drawing.py you open in your editor is the one moku runs and saves. There's one copy.
import { realpathSync } from "node:fs";
import { fileURLToPath } from "node:url";

/** This repo's notebook folder. */
export const NOTEBOOKS = realpathSync(fileURLToPath(new URL("../notebooks", import.meta.url)));

/** moku's server command (scripts/marimo.ts), serving NOTEBOOKS. */
export function sketcherNotebooks<T extends { args: string[] }>(server: T): T {
  const at = server.args.indexOf("notebooks");
  if (at < 0) {
    throw new Error(
      "moku's server command no longer opens `notebooks`; update moku/vite/notebooks.ts and moku/scripts/link.ts.",
    );
  }
  return { ...server, args: server.args.map((arg, i) => (i === at ? NOTEBOOKS : arg)) };
}
