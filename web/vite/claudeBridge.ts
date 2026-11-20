// Dev-server stand-in for the Python kernel: POST /api/claude {png, note} runs `claude -p` with the
// same fixed arguments as python/src/sketcher/claude.py and returns its raw output.
import { spawn } from "node:child_process";
import { accessSync, constants, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { delimiter, join } from "node:path";
import type { Plugin } from "vite";

const config = JSON.parse(
  readFileSync(new URL("../../python/src/sketcher/claude.json", import.meta.url), "utf8"),
) as { systemPrompt: string; schema: string; prompt: string; timeoutSeconds: number };

function executable(path: string): boolean {
  try {
    accessSync(path, constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function findClaude(): string | null {
  const explicit = process.env.SKETCHER_CLAUDE;
  if (explicit) return executable(explicit) ? explicit : null;
  const dirs = [
    ...(process.env.PATH ?? "").split(delimiter),
    join(homedir(), ".local", "bin"),
    join(homedir(), ".claude", "local"),
    "/opt/homebrew/bin",
    "/usr/local/bin",
  ];
  for (const dir of dirs) {
    if (dir && executable(join(dir, "claude"))) return join(dir, "claude");
  }
  return null;
}

type Reply = { stdout: string; stderr: string; status: number } | { error: string; message?: string };

function runClaude(png: string, note: string | null): Promise<Reply> {
  const claude = findClaude();
  if (!claude) return Promise.resolve({ error: "not_found" });
  const args = [
    "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
    "--tools", "", "--json-schema", config.schema, "--system-prompt", config.systemPrompt,
    "--no-session-persistence", "--strict-mcp-config", "--disable-slash-commands",
  ];
  if (process.env.SKETCHER_LATEX_MODEL) args.push("--model", process.env.SKETCHER_LATEX_MODEL);
  const env = { ...process.env };
  delete env.CLAUDECODE;
  delete env.CLAUDE_CODE_ENTRYPOINT;
  const cwd = mkdtempSync(join(tmpdir(), "sketcher-"));
  const message = {
    type: "user",
    message: {
      role: "user",
      content: [
        { type: "image", source: { type: "base64", media_type: "image/png", data: png } },
        { type: "text", text: config.prompt + (note ? `\n\n${note}` : "") },
      ],
    },
  };
  return new Promise((resolve) => {
    const child = spawn(claude, args, { cwd, env });
    let stdout = "", stderr = "", timedOut = false;
    const timer = setTimeout(() => {
      timedOut = true;
      child.kill();
    }, config.timeoutSeconds * 1000);
    child.stdout.on("data", (d) => (stdout += d));
    child.stderr.on("data", (d) => (stderr += d));
    child.on("error", (e) => {
      clearTimeout(timer);
      resolve({ error: "failed", message: String(e) });
    });
    child.on("close", (status) => {
      clearTimeout(timer);
      rmSync(cwd, { recursive: true, force: true });
      resolve(timedOut ? { error: "timeout" } : { stdout, stderr, status: status ?? -1 });
    });
    child.stdin.end(`${JSON.stringify(message)}\n`);
  });
}

export function claudeBridge(): Plugin {
  return {
    name: "sketcher-claude-bridge",
    apply: "serve",
    configureServer(server) {
      server.middlewares.use("/api/claude", (req, res) => {
        if (req.method !== "POST") {
          res.statusCode = 405;
          res.end();
          return;
        }
        let body = "";
        req.on("data", (chunk) => (body += chunk));
        req.on("end", async () => {
          let reply: Reply;
          try {
            const { png, note } = JSON.parse(body);
            reply = typeof png === "string" ? await runClaude(png, typeof note === "string" ? note : null) : { error: "failed", message: "Bad request" };
          } catch (error) {
            reply = { error: "failed", message: String(error) };
          }
          res.setHeader("Content-Type", "application/json");
          res.end(JSON.stringify(reply));
        });
      });
    },
  };
}
