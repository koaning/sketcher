// The moku drawing notebook's dev-server route: POST /__sketcher/ask {png, context, text, mode} runs
// `claude -p` with fixed arguments (moku/ask.json) and returns its raw output. `mode` picks the
// instructions: "cell" (the default) turns a sketch into a cell, "connect" wires two cells together. The browser builds the text
// and parses the answer (see moku/plugin/ask.ts), as the board's LaTeX conversion does.
//
// Every ask is logged: one line in the terminal, and the whole exchange (what Claude was told,
// the picture, its answer) in <moku>/ask-logs/, which git and moku's checks ignore.
//
// Loaded by the moku launcher's vite.config.ts from <moku>/.cache/sketcher (a link to this repo),
// so it imports nothing from moku and nothing from `vite` at runtime.
import { mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { type Reply, claudeArgs, jsonRoute, spawnClaude } from "../../web/vite/claudeBridge.ts";
import { addDebugRoute } from "./debugBridge.ts";

const config = JSON.parse(readFileSync(new URL("../ask.json", import.meta.url), "utf8")) as {
  systemPrompt: string;
  schema: string;
  timeoutSeconds: number;
  connect: { systemPrompt: string; schema: string };
};

/** The instructions for each mode. Nothing else from the request reaches Claude's arguments. */
const MODES = {
  cell: { systemPrompt: config.systemPrompt, schema: config.schema },
  connect: config.connect,
} as const;
type Mode = keyof typeof MODES;

/** The Sketcher checkout this file lives in. */
const repo = realpathSync(resolve(dirname(fileURLToPath(import.meta.url)), "../.."));

/** The route's path. moku's proxy owns everything under `/api/`. */
export const ASK_ROUTE = "/__sketcher/ask";

interface Server {
  middlewares: { use(path: string, handler: ReturnType<typeof jsonRoute>): void };
}

/** The Debug route lives in debugBridge.ts; this plugin installs it too. */

/** A Vite plugin (dev server only) that adds {@link ASK_ROUTE}. */
export function sketcherAsk() {
  let moku = process.cwd();
  return {
    name: "sketcher-ask",
    apply: "serve" as const,
    config(user: { root?: string; server?: { fs?: { allow?: string[] } } }) {
      // The board's source lives in this repo, outside the launcher's workspace. Listing any
      // allowed path replaces Vite's default, so keep moku's root in the list.
      moku = resolve(user.root ?? process.cwd(), "../..");
      return { server: { fs: { allow: [...(user.server?.fs?.allow ?? [moku]), repo] } } };
    },
    configureServer(server: Server) {
      addDebugRoute(server, () => moku);
      server.middlewares.use(
        ASK_ROUTE,
        jsonRoute(async ({ png, context, text, mode = "cell" }) => {
          if (
            typeof png !== "string" || typeof context !== "string" || typeof text !== "string" ||
            typeof mode !== "string" || !Object.hasOwn(MODES, mode)
          ) {
            return { error: "failed", message: "Bad request" };
          }
          const { schema, systemPrompt } = MODES[mode as Mode];
          const started = Date.now();
          const reply = await spawnClaude({
            args: claudeArgs({ schema, systemPrompt, model: process.env.SKETCHER_ASK_MODEL }),
            content:
              mode === "connect"
                ? [
                    { type: "text", text: "The whole board, the two cards being connected outlined in dashed blue:" },
                    { type: "image", source: { type: "base64", media_type: "image/png", data: context } },
                    { type: "text", text },
                  ]
                : [
                    { type: "text", text: "The selection (what to replace):" },
                    { type: "image", source: { type: "base64", media_type: "image/png", data: png } },
                    { type: "text", text: "The whole board, the selection outlined in dashed blue:" },
                    { type: "image", source: { type: "base64", media_type: "image/png", data: context } },
                    { type: "text", text },
                  ],
            timeoutSeconds: config.timeoutSeconds,
          });
          try {
            log(join(moku, "ask-logs"), { png, context, text, reply, seconds: (Date.now() - started) / 1000, mode });
          } catch (error) {
            console.warn(`[sketcher] couldn't write the ask log: ${error}`);
          }
          return reply;
        }),
      );
    },
  };
}

/** The `result` event of `claude -p --output-format stream-json`, if there is one. */
function result(stdout: string): Record<string, unknown> | null {
  for (const line of stdout.split("\n").reverse()) {
    try {
      const event = JSON.parse(line);
      if (event?.type === "result") return event;
    } catch {
      // Not JSON.
    }
  }
  return null;
}

/** Prints one line about an ask and writes the whole exchange next to its picture. */
function log(
  dir: string,
  { png, context, text, reply, seconds, mode }: { png: string; context: string; text: string; reply: Reply; seconds: number; mode: string },
): void {
  mkdirSync(dir, { recursive: true });
  // Keep the logs out of git and out of moku's format check (`scripts/moku.sh test`).
  writeFileSync(join(dir, ".gitignore"), "*\n");
  const stamp = new Date().toISOString().replace(/[:.]/g, "-").slice(0, 19);
  const file = join(dir, `${stamp}.md`);
  writeFileSync(join(dir, `${stamp}.png`), Buffer.from(png, "base64"));
  writeFileSync(join(dir, `${stamp}-board.png`), Buffer.from(context, "base64"));

  const prompt = /^Request: (.*)$/m.exec(text)?.[1] ?? "(no request)";
  const retry = text.includes("Your previous answer had a problem") ? " (retry)" : "";
  const event = "error" in reply ? null : result(reply.stdout);
  const answer = event?.structured_output as Record<string, unknown> | undefined;
  const outcome =
    "error" in reply
      ? `failed: ${reply.error}${reply.message ? ` (${reply.message})` : ""}`
      : event?.is_error
        ? `failed: ${String(event.result ?? event.subtype)}`
        : answer
          ? mode === "connect"
            ? `connected (${String(answer.label) || "no label"}, ${Array.isArray(answer.helpers) ? answer.helpers.length : 0} helper cells)`
            : `${answer.action === "edit" ? "edited" : "wrote"} cell ${String(answer.name)}`
          : `no answer (exit ${reply.status})`;

  const body = [
    `# ${mode === "connect" ? "Connect" : "Ask"}${retry}: ${prompt}`,
    "",
    `${new Date().toLocaleString()} · ${seconds.toFixed(1)} s · ${outcome}`,
    "",
    `What Claude saw: ![selection](${stamp}.png) and the board around it: ![board](${stamp}-board.png)`,
    "",
    "## Claude's answer",
    "",
    answer ? "```json\n" + JSON.stringify(answer, null, 2) + "\n```" : "(none)",
    ...(answer && typeof answer.code === "string" ? ["", "```python", answer.code, "```"] : []),
    ...(answer && typeof answer.sink_code === "string" ? ["", "```python", answer.sink_code, "```"] : []),
    "",
    "## What Claude was told",
    "",
    "The system prompt is in moku/ask.json in the Sketcher repo. The message, with the picture:",
    "",
    "```text",
    text,
    "```",
    ...("error" in reply
      ? []
      : reply.stderr.trim()
        ? ["", "## stderr", "", "```text", reply.stderr.trim().slice(-4000), "```"]
        : []),
    "",
  ];
  writeFileSync(file, body.join("\n"));
  console.log(`[sketcher] ✦ "${prompt}"${retry} → ${outcome} (${seconds.toFixed(1)} s) · ${file}`);
}
