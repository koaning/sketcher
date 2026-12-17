# Sketcher

A simple whiteboard for the Mac, inspired by the feel of Linea Sketch on iPad. It has a canvas with no edges and a small floating tool strip. That's about it, on purpose.

![Sketcher in light mode](docs/screenshot-light.png)

<details>
<summary>Dark mode</summary>

![Sketcher in dark mode](docs/screenshot-dark.png)

</details>

## Run

```sh
make deploy             # build, install to /Applications and launch (then it's in Launchpad and Spotlight)
scripts/run.sh          # build build/Sketcher.app and open it
swift test              # unit + in-process canvas tests
SKETCHER_SNAPSHOT=$PWD/.context/screenshot.png swift test   # also render light/dark snapshots (used for docs/)
SKETCHER_LIVE_CLAUDE=1 swift test --filter LiveClaudeTests   # round-trip through the real claude CLI
```

You need macOS 26 and Xcode 26 / Swift 6.2.

## Using it

| Action | How |
| --- | --- |
| Pen / Marker / Eraser | `P` / `M` / `E`, or the strip on the left. Flipping a tablet pen to its eraser end erases. |
| Straight line | Hold ⇧ while drawing with the pen or marker. The line snaps to 15° steps; let go of ⇧ mid-stroke to go back to freehand. |
| Snap to grid | Hold ⌥ while drawing for a straight line from grid point to grid point (the dots or grid you see; on a plain background the same spacing applies). Add ⇧ to also keep 15° angles. |
| Select | `S` (the lasso). Draw a loop around strokes or math, then drag to move, or drag the round handle on the corner to resize. ⌫ deletes, ⌘X / ⌘C / ⌘V cut, copy and paste, ⌘A selects everything, Esc deselects. Right-click for the same actions. |
| Text | `T`, then click where the text should go and type, or dictate (press the dictation key, or Edit ▸ Start Dictation). Return starts a new line; Esc, ⌘↩ or a click elsewhere finishes. The size buttons in the strip (or `[` / `]`) pick small, medium or large text, the swatches its color, and the **Ag** menu below the sizes (shown with the text tool) its font: Sans, Serif, Rounded or Mono. All of these change the text you're typing too. Tools ▸ Font also changes selected text. Every font ships with macOS, so boards look the same on any Mac. Click text with `T` (or double-click it with Select, or select it and press Return) to edit it. It selects, moves and erases like everything else, and the corner handle resizes it. Removing all the text deletes the item. |
| Convert to LaTeX | Select handwriting, then the **LaTeX** button above it (or ⌘L). Claude reads it and the typeset math takes its place. |
| Edit LaTeX | Double-click a math item, or select it and press Return. ⌘↩ to apply. |
| Revert to Ink | The squiggle button on a selected math item brings the original handwriting back. ⌥⌘C copies the LaTeX source. |
| Images | ⌘V pastes a picture (a screenshot, an image copied from another app, or image files from Finder), or drop image files on the canvas. Pictures sit under the math and ink so you can draw on them; the eraser leaves them alone. Click one to select it. Then drag the corner handle to resize, drag the knob above it to rotate (⇧ snaps to 15°), or use ⌘[ / ⌘] to turn it 90°. |
| Crop | Double-click a picture, or select it and press Return (or the crop button). Drag the handles, or drag inside to move the crop, then Return or **Done** to apply. Esc cancels. Cropping never throws pixels away: Reset Crop brings the whole picture back. |
| Chart axes | Insert ▸ Chart Axes (⇧⌘A) or Four-Quadrant Axes (⌥⇧⌘A), or the chart button in the strip. They land under the pointer (or in the middle of the view), selected. The axes and a light grid sit under the ink, so you draw your curve or bars right over them and the eraser leaves them alone. The grid matches the canvas grid, so ⌥-snapped lines land on its lines. Click to select, drag to move (it stays on the grid), drag the corner handle to add or remove grid cells, ⌫ to delete; copy, paste and undo work as usual. |
| Layers | View ▸ Show Math Layer / Show Text Layer / Show Ink Layer. Pictures and chart axes sit at the bottom, then math, then text, ink on top. Hidden layers can't be selected or erased. |
| Colors | `1`–`6`, or the swatches |
| Line width | `[` / `]` |
| Pan | two-finger scroll, space-drag, or middle-drag |
| Zoom | pinch, ⌘-scroll, ⌘= / ⌘−, ⌘1 actual size, ⌘0 fit to content |
| Undo / Redo | ⌘Z / ⇧⌘Z, or the arrows in the strip |
| Background | the dots button in the strip (plain / dots / grid) |
| Light / Dark | the moon/sun button in the strip, or View ▸ Appearance (which also has Match System, the default) |
| Export | File ▸ Export as PNG… (⇧⌘E), Copy as Image (⇧⌘C) |
| Clear | Edit ▸ Clear Canvas (⇧⌘⌫). Can be undone. |

## LaTeX conversion

"Convert to LaTeX" runs [Claude Code](https://claude.com/claude-code) (`claude -p`) in the background, so it uses your existing Claude login; no API key needed. Install it and run `claude` once in Terminal to log in. Only a picture of the selected strokes is sent, with no tools enabled. A conversion usually takes a few seconds; you can keep drawing meanwhile.

Optional settings:

```sh
defaults write com.koaning.sketcher ClaudePath /path/to/claude   # if it isn't found automatically
defaults write com.koaning.sketcher LatexModel sonnet            # model passed to claude --model (default: Claude Code's)
```

Math is typeset with a vendored copy of [SwiftMath](https://github.com/mgriebling/SwiftMath) (`Vendor/SwiftMath`), which covers common LaTeX math but not every package. Common commands it lacks (`\dfrac`, `\operatorname`, `align`, `aligned` without `&`, …) are rewritten just for display; the stored and copied LaTeX stays as written. If Claude's answer still can't be typeset, Sketcher asks once more, and anything left shows as red-underlined source until you fix it.

Boards are saved as `.sketcher` files (JSON) with the usual Mac document features: autosave, versions and Recents.

Light and dark each have their own six colors (ink black / chalk white, gray, blue / sky, red / coral, green / mint, yellow). A stroke remembers which slot it was drawn with, so a board switches cleanly between modes.

## Web / anywidget

`web/` is a TypeScript port of the board for browsers, built to run as an [anywidget](https://anywidget.dev) in Jupyter and marimo. It reads and writes the same `.sketcher` JSON and does what the Mac app does, including the math layer, except pictures, text and chart axes: it doesn't show them yet (it still opens boards that have them), and saving a board there drops them. The rest:

- Math is typeset with [MathJax](https://www.mathjax.org) (SVG, bundled, works offline), which handles `align`, `\dfrac`, `\operatorname` and friends natively.
- Convert to LaTeX runs `claude -p` in the Python kernel, with the same flags as the Mac app, so it uses your Claude login. The dev server (`npm run dev`) does the same for the standalone page. Pass `Sketcher(claude_path=..., latex_model=...)`, or set `SKETCHER_CLAUDE` / `SKETCHER_LATEX_MODEL`, if needed.

```sh
cd web && npm install
npm run dev      # standalone page at http://localhost:5173, autosaved in the browser; ⌘S downloads a .sketcher, drop one to open it
npm test         # core tests in Node + canvas tests in headless Chromium
npm run build    # writes python/src/sketcher/static/widget.js

cd python && uv run --group dev marimo edit demo.py
```

```python
from sketcher import Sketcher
board = Sketcher.load("notes.sketcher")   # or Sketcher()
board.drawing                             # live dict, updated after every edit
board.save("notes.sketcher")
```

Browsers keep ⌘1 for switching tabs, so Actual Size is ⇧0 on the web. The View menu's layer toggles live in the right-click menu on empty canvas.

## Layout

- `Sources/SketcherCore`: the model (image, widget, math, text and ink layers), edits, smoothing, hit testing, viewport math, theme and rendering. Unit tested.
- `Sources/Sketcher`: the SwiftUI `DocumentGroup` app, the AppKit canvas view (`CanvasNSView`, selection in `CanvasNSView+Selection`, pictures in `CanvasNSView+ImageEditing`, chart axes and other widgets in `CanvasNSView+Widgets`), the tool bar and the Claude CLI recognizer (`LatexRecognizer`).
- `Vendor/SwiftMath`: LaTeX typesetting, patched so its fonts load from inside the app bundle.
- `web/`: the browser version. `src/core` is the model (no DOM), `src/render` draws with Canvas 2D, `src/canvas` is the component, and `src/widget.ts` is the anywidget entry.
- `python/`: the `sketcher` anywidget package and a marimo demo.
- `scripts/build-app.sh`: wraps the SwiftPM binary into `build/Sketcher.app`, generating the icon with `scripts/make-icon.swift`.
