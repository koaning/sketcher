// Standalone page: the widget with a fake in-browser model, autosaved to localStorage.
import { parseDrawing, serializeDrawing } from "../core/codec";
import type { ClaudeReply } from "../math/recognizer";
import { render, type WidgetModel } from "../widget";

const KEY = "sketcher.board";

class LocalModel implements WidgetModel {
  private values: Record<string, unknown> = { drawing: {}, appearance: "system", height: 0 };
  private listeners = new Map<string, Set<(...args: never[]) => void>>();

  constructor() {
    const saved = localStorage.getItem(KEY);
    if (saved) {
      try {
        this.values.drawing = JSON.parse(saved);
      } catch {
        /* start empty */
      }
    }
    this.values.appearance = localStorage.getItem(`${KEY}.appearance`) ?? "system";
  }

  get(name: string): unknown {
    return this.values[name];
  }

  set(name: string, value: unknown): void {
    this.values[name] = value;
    for (const fn of this.listeners.get(`change:${name}`) ?? []) (fn as () => void)();
  }

  save_changes(): void {
    localStorage.setItem(KEY, JSON.stringify(this.values.drawing));
    localStorage.setItem(`${KEY}.appearance`, String(this.values.appearance));
  }

  on(event: string, fn: (...args: never[]) => void): void {
    if (!this.listeners.has(event)) this.listeners.set(event, new Set());
    this.listeners.get(event)!.add(fn);
  }

  off(event: string, fn: (...args: never[]) => void): void {
    this.listeners.get(event)?.delete(fn);
  }

  send(): void {}
}

const model = new LocalModel();
const el = document.getElementById("app")!;
// The Vite dev server runs `claude -p` for us (vite/claudeBridge.ts).
render({
  model,
  el,
  recognize: async (request): Promise<ClaudeReply> => {
    try {
      const response = await fetch("/api/claude", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(request),
      });
      if (!response.ok) throw new Error(response.statusText);
      return await response.json();
    } catch {
      return { error: "unavailable", message: "LaTeX conversion needs the dev server (npm run dev)." };
    }
  },
});
// Fill the window instead of a fixed height.
el.style.height = "100vh";

function download(name: string, text: string) {
  const url = URL.createObjectURL(new Blob([text], { type: "application/json" }));
  const a = Object.assign(document.createElement("a"), { href: url, download: name });
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

// ⌘S / Ctrl+S downloads the board as a .sketcher file the Mac app can open.
addEventListener("keydown", (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "s") {
    e.preventDefault();
    download("Sketch.sketcher", serializeDrawing(parseDrawing(JSON.stringify(model.get("drawing")))));
  }
}, true);

// Drop a .sketcher file anywhere to open it.
addEventListener("dragover", (e) => e.preventDefault());
addEventListener("drop", async (e) => {
  e.preventDefault();
  const file = e.dataTransfer?.files[0];
  if (!file) return;
  try {
    const drawing = parseDrawing(await file.text());
    model.set("drawing", JSON.parse(serializeDrawing(drawing)));
    model.save_changes();
  } catch (error) {
    alert(String(error));
  }
});
