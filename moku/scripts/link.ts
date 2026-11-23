/**
 * Installs the Drawing view into a moku checkout, and keeps it in step while you work.
 *
 *   bun moku/scripts/link.ts link <moku>     copy the plugin and tests, register the view
 *   bun moku/scripts/link.ts watch <moku>    copy again whenever moku/plugin or moku/tests change
 *   bun moku/scripts/link.ts pull <moku>     copy the plugin and tests back (after `vp fmt`, say)
 *   bun moku/scripts/link.ts unlink <moku>   undo all of that
 *
 * The plugin is copied (not linked) into the launcher so it resolves React and @moku/* from
 * moku's node_modules, like moku's own plugins. Only `.cache/sketcher` is a symlink, to this
 * repo, for the board's source and the dev-server route; both resolve their own dependencies.
 * Edits to moku's main.tsx and vite.config.ts are small text insertions that fail loudly when
 * moku's code no longer looks as expected. The copies show up as untracked files in moku, so
 * moku's own lint, format and type checks cover them.
 *
 * @module
 */
import * as NodeChildProcess from "node:child_process";
import * as NodeFs from "node:fs";
import * as NodePath from "node:path";

const repo = NodePath.resolve(import.meta.dirname, "../..");
const [command, target] = process.argv.slice(2);
if (!command || !target || !["link", "watch", "pull", "unlink", "packages"].includes(command)) {
  console.error("Usage: bun moku/scripts/link.ts link|watch|pull|unlink|packages <moku checkout>");
  process.exit(2);
}
const moku = NodePath.resolve(target);
const launcher = NodePath.join(moku, "apps/@moku-launcher");
const pkg = JSON.parse(NodeFs.readFileSync(NodePath.join(moku, "package.json"), "utf8"));
if (pkg.name !== "moku") throw new Error(`${moku} isn't a moku checkout.`);

const copies = [
  { from: NodePath.join(repo, "moku/plugin"), to: NodePath.join(launcher, "src/plugins/sketcher") },
  { from: NodePath.join(repo, "moku/tests"), to: NodePath.join(launcher, "tests/sketcher") },
];
const cacheLink = NodePath.join(moku, ".cache/sketcher");
const GENERATED = "// Copied from the Sketcher repo (moku/) by moku/scripts/link.ts. Edit it there.\n";

function copyAll(): void {
  for (const { from, to } of copies) {
    NodeFs.mkdirSync(to, { recursive: true });
    const names = new Set(NodeFs.readdirSync(from));
    for (const name of NodeFs.readdirSync(to)) if (!names.has(name)) NodeFs.rmSync(NodePath.join(to, name), { recursive: true });
    for (const name of names) {
      const text = NodeFs.readFileSync(NodePath.join(from, name), "utf8");
      const out = (/\.(ts|tsx)$/.test(name) ? GENERATED : "") + text;
      const dest = NodePath.join(to, name);
      // Rewriting only what changed keeps the dev server's reloads small.
      if (!NodeFs.existsSync(dest) || NodeFs.readFileSync(dest, "utf8") !== out) NodeFs.writeFileSync(dest, out);
    }
  }
}

/** Inserts `text` after `anchor` in `file`, unless `done` already matches (formatting may have moved things). */
function insert(file: string, anchor: string | RegExp, text: string, done: RegExp): void {
  const source = NodeFs.readFileSync(file, "utf8");
  if (done.test(source)) return;
  const match =
    typeof anchor === "string"
      ? source.includes(anchor)
        ? { index: source.indexOf(anchor), 0: anchor }
        : null
      : anchor.exec(source);
  if (!match) {
    throw new Error(
      `Couldn't find where to register the Drawing view in ${file}; moku has changed. Update moku/scripts/link.ts.`,
    );
  }
  const at = match.index + match[0].length;
  NodeFs.writeFileSync(file, source.slice(0, at) + text + source.slice(at));
}

function register(): void {
  const main = NodePath.join(launcher, "src/main.tsx");
  insert(
    main,
    'import MinimapPlugin from "./plugins/minimap/index.tsx";\n',
    'import SketcherPlugin from "./plugins/sketcher/index.tsx";\n',
    /import SketcherPlugin from/,
  );
  insert(main, /plugins: \[/, "SketcherPlugin, ", /plugins: \[\s*SketcherPlugin\b/);
  const config = NodePath.join(launcher, "vite.config.ts");
  insert(
    config,
    'import { server } from "../../scripts/marimo.ts";\n',
    'import { sketcherAsk } from "../../.cache/sketcher/moku/vite/askBridge.ts";\n',
    /import \{ sketcherAsk \}/,
  );
  insert(config, "marimo({ server })", ", sketcherAsk()", /sketcherAsk\(\)/);
}

/** Formats files the way moku's checks expect. */
function format(files: string[]): void {
  NodeChildProcess.execFileSync("bun", ["x", "vp", "fmt", ...files], { cwd: moku, stdio: "ignore" });
}

/** The `# /// script` block at the top of a notebook: its dependencies. */
const HEADER = /^# \/\/\/ script\n[\s\S]*?^# \/\/\/\n/m;

/**
 * Puts the demo notebook in moku's notebooks folder, or, if one is there already (with your
 * drawing in it), gives it the demo's current dependency list and leaves the rest alone.
 */
function syncNotebook(): void {
  const source = NodePath.join(repo, "moku/notebooks/drawing.py");
  const target = NodePath.join(moku, "notebooks/drawing.py");
  if (!NodeFs.existsSync(target)) {
    NodeFs.copyFileSync(source, target);
    return;
  }
  const header = HEADER.exec(NodeFs.readFileSync(source, "utf8"))?.[0];
  const current = NodeFs.readFileSync(target, "utf8");
  if (!header || !HEADER.test(current)) return;
  const updated = current.replace(HEADER, header);
  if (updated !== current) {
    NodeFs.writeFileSync(target, updated);
    console.log("Updated the packages drawing.py may use.");
  }
}

/** The packages the demo notebook declares, for warming uv's cache. */
function demoPackages(): string[] {
  const header = HEADER.exec(NodeFs.readFileSync(NodePath.join(repo, "moku/notebooks/drawing.py"), "utf8"))?.[0] ?? "";
  const list = /dependencies = (\[.*\])/.exec(header)?.[1];
  return list ? (JSON.parse(list) as string[]) : [];
}

function link(): void {
  NodeFs.mkdirSync(NodePath.dirname(cacheLink), { recursive: true });
  NodeFs.rmSync(cacheLink, { force: true, recursive: false });
  NodeFs.symlinkSync(repo, cacheLink, "dir");
  copyAll();
  register();
  format(["apps/@moku-launcher/src/main.tsx", "apps/@moku-launcher/vite.config.ts"]);
  syncNotebook();
  console.log(`Linked the Drawing view into ${moku}`);
}

function unlink(): void {
  for (const { to } of copies) NodeFs.rmSync(to, { recursive: true, force: true });
  NodeFs.rmSync(cacheLink, { force: true });
  const edited = ["apps/@moku-launcher/src/main.tsx", "apps/@moku-launcher/vite.config.ts"];
  NodeChildProcess.execFileSync("git", ["checkout", "--", ...edited], { cwd: moku, stdio: "ignore" });
  console.log(`Took the Drawing view out of ${moku}`);
}

function pull(): void {
  for (const { from, to } of copies) {
    if (!NodeFs.existsSync(to)) continue;
    for (const name of NodeFs.readdirSync(to)) {
      const text = NodeFs.readFileSync(NodePath.join(to, name), "utf8");
      NodeFs.writeFileSync(NodePath.join(from, name), text.startsWith(GENERATED) ? text.slice(GENERATED.length) : text);
    }
  }
  console.log(`Copied the Drawing view back from ${moku}`);
}

if (command === "packages") console.log(demoPackages().join("\n"));
else if (command === "link") link();
else if (command === "pull") pull();
else if (command === "unlink") unlink();
else {
  link();
  let timer: ReturnType<typeof setTimeout> | undefined;
  for (const { from } of copies) {
    NodeFs.watch(from, { recursive: true }, () => {
      clearTimeout(timer);
      timer = setTimeout(() => {
        try {
          copyAll();
        } catch (error) {
          console.error(error);
        }
      }, 50);
    });
  }
  console.log("Watching moku/plugin and moku/tests…");
}
