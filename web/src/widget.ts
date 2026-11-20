// anywidget entry point: `export default { render }`.
// Python traits: `drawing` (dict, the .sketcher JSON), `appearance` ("system" | "light" | "dark"), `height` (px).
import { type Appearance, createSketcher } from "./canvas/sketcher";
import { decodeDrawing, encodeDrawing } from "./core/codec";
import { type Drawing, emptyDrawing } from "./core/model";
import type { ClaudeReply, RunClaude } from "./math/recognizer";

/** The part of anywidget's model API the widget uses. */
export interface WidgetModel {
  get(name: string): unknown;
  set(name: string, value: unknown): void;
  save_changes(): void;
  on(event: string, callback: (...args: never[]) => void): void;
  off(event: string, callback: (...args: never[]) => void): void;
  send(content: unknown): void;
}

/** Asks the Python side to run `claude -p` (see sketcher/claude.py) and waits for its reply. */
function kernelRecognizer(model: WidgetModel): { run: RunClaude; dispose(): void } {
  const waiting = new Map<number, (reply: ClaudeReply) => void>();
  let next = 1;
  const onMessage = (msg: { type?: string; id?: number } & Record<string, unknown>) => {
    if (msg?.type !== "claude" || typeof msg.id !== "number") return;
    const { type: _type, id, ...reply } = msg;
    waiting.get(id)?.(reply as ClaudeReply);
    waiting.delete(id);
  };
  model.on("msg:custom", onMessage);
  return {
    run: ({ png, note }) =>
      new Promise((resolve) => {
        const id = next++;
        // Python gives up after 90 s; this only catches a kernel that never answers.
        const timer = setTimeout(() => {
          waiting.delete(id);
          resolve({ error: "unavailable", message: "The Python kernel didn't answer. Is it still running?" });
        }, 150_000);
        waiting.set(id, (reply) => {
          clearTimeout(timer);
          resolve(reply);
        });
        model.send({ type: "claude", id, png, note });
      }),
    dispose: () => model.off("msg:custom", onMessage),
  };
}

function readDrawing(value: unknown): Drawing {
  if (!value || (typeof value === "object" && Object.keys(value).length === 0)) return emptyDrawing();
  try {
    return decodeDrawing(value);
  } catch (error) {
    console.warn("Sketcher: ignoring an invalid drawing", error);
    return emptyDrawing();
  }
}

const readAppearance = (v: unknown): Appearance => (v === "light" || v === "dark" ? v : "system");

export function render({ model, el, recognize }: { model: WidgetModel; el: HTMLElement; recognize?: RunClaude }): () => void {
  const kernel = recognize ? null : kernelRecognizer(model);
  const applyHeight = () => {
    const height = Number(model.get("height")) || 600;
    el.style.height = `${height}px`;
  };
  applyHeight();
  el.style.position = "relative";

  // The last value we sent, so our own echoes don't reset the board.
  let lastSent = JSON.stringify(model.get("drawing") ?? {});
  const sketcher = createSketcher(el, {
    drawing: readDrawing(model.get("drawing")),
    appearance: readAppearance(model.get("appearance")),
    fileName: "Sketch",
    recognize: recognize ?? kernel!.run,
    onChange(drawing) {
      const json = encodeDrawing(drawing);
      lastSent = JSON.stringify(json);
      model.set("drawing", json);
      model.save_changes();
    },
    onAppearanceChange(appearance) {
      model.set("appearance", appearance);
      model.save_changes();
    },
  });

  const onDrawing = () => {
    const value = model.get("drawing") ?? {};
    if (JSON.stringify(value) === lastSent) return;
    lastSent = JSON.stringify(value);
    sketcher.setDrawing(readDrawing(value), { fit: true });
  };
  const onAppearance = () => sketcher.setAppearance(readAppearance(model.get("appearance")));
  model.on("change:drawing", onDrawing);
  model.on("change:appearance", onAppearance);
  model.on("change:height", applyHeight);

  return () => {
    model.off("change:drawing", onDrawing);
    model.off("change:appearance", onAppearance);
    model.off("change:height", applyHeight);
    kernel?.dispose();
    sketcher.destroy();
  };
}

export default { render };
