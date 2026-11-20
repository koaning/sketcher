import { fileURLToPath } from "node:url";
import { playwright } from "@vitest/browser-playwright";
import { defineConfig } from "vitest/config";
import { claudeBridge } from "./vite/claudeBridge.ts";

const widgetOut = fileURLToPath(new URL("../python/src/sketcher/static", import.meta.url));

export default defineConfig({
  plugins: [claudeBridge()],
  build: {
    // One self-contained ES module (CSS inlined) for anywidget's `_esm`.
    lib: { entry: "src/widget.ts", formats: ["es"], fileName: () => "widget.js" },
    outDir: widgetOut,
    emptyOutDir: true,
    target: "es2022",
    minify: true,
    // anywidget loads one file, so no lazily loaded chunks.
    rollupOptions: { output: { inlineDynamicImports: true } },
  },
  test: {
    projects: [
      {
        extends: true,
        test: { name: "core", include: ["test/core/**/*.test.ts"], environment: "node" },
      },
      {
        extends: true,
        test: {
          name: "browser",
          include: ["test/browser/**/*.test.ts"],
          browser: {
            enabled: true,
            headless: true,
            provider: playwright(),
            instances: [{ browser: "chromium" }],
          },
        },
      },
    ],
  },
});
