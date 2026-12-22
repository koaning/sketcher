# Sketcher

A simple whiteboard for the Mac, inspired by the feel of Linea Sketch on iPad. It has a canvas with no edges and a small floating tool strip. That's about it, on purpose.

**Docs: https://koaning.github.io/sketcher/** (drawing, selection, text, LaTeX conversion, images, coding agents, shortcuts, the notebook widget and the file format).

![Sketcher in light mode](docs/images/hero-light.png)

<details>
<summary>Dark mode</summary>

![Sketcher in dark mode](docs/images/hero-dark.png)

</details>

## Run

```sh
make deploy             # build, install to /Applications and launch (then it's in Launchpad and Spotlight)
scripts/run.sh          # build build/Sketcher.app and open it
swift test              # unit + in-process canvas tests
SKETCHER_DOCS_SHOTS=$PWD/docs/images swift test --filter DocsScreenshotTests   # re-render the docs pictures
SKETCHER_LIVE_CLAUDE=1 swift test --filter LiveClaudeTests   # round-trip through the real claude CLI
make serve-site         # build the docs site and serve it on http://127.0.0.1:8090
```

You need macOS 26 and Xcode 26 / Swift 6.2.

## In short

| | |
| --- | --- |
| Tools | `P` pen, `M` marker, `T` text, `E` eraser, `S` lasso; `1`–`4` colors, `[` / `]` width. ⇧ draws straight lines, ⌥ snaps to the grid. |
| LaTeX | Lasso handwriting, press ⌘L. Uses [Claude Code](https://claude.com/claude-code) (`claude -p`) with your existing login by default; Settings (⌘,) switches to OpenAI, OpenRouter, Ollama or Gemini, with a Check button. See [LaTeX conversion](https://koaning.github.io/sketcher/docs/latex/). |
| Pictures | ⌘V or drop to add; drag to resize and rotate; double-click to crop (never destructive). |
| Chart axes | Insert ▸ Chart Axes (⇧⌘A) drops axes and a light grid under the ink to sketch a chart on. See [Charts](https://koaning.github.io/sketcher/docs/charts/). |
| Files | `.sketcher` boards are JSON, with autosave, versions and Recents. See [File format](https://koaning.github.io/sketcher/docs/file-format/). |
| Agents | Claude Code can see the board you're looking at and what you've selected, via a small `state.json`, a `sketcher-render` tool and a skill. See [Coding agents](https://koaning.github.io/sketcher/docs/agents/). |
| Notebooks | `web/` is a TypeScript port that runs as an [anywidget](https://anywidget.dev) in Jupyter and marimo via the `python/` package. See [Python & anywidget](https://koaning.github.io/sketcher/docs/python/). |
| Drawing notebook | `moku/` is a view for [moku](https://github.com/marimo-team/moku) where the board is a marimo notebook: lasso a sketch, press ⌘K, and Claude writes the cell whose live output replaces it. Run `scripts/moku.sh`; see [moku/README.md](moku/README.md). |

The full shortcut list is on [Keyboard shortcuts](https://koaning.github.io/sketcher/docs/shortcuts/), and the repo layout and test setup on [Development](https://koaning.github.io/sketcher/docs/development/). The docs' source is Markdown in [`docs/pages/`](docs/pages/).
