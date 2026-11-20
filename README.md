# Sketcher

A simple whiteboard for the Mac, inspired by the feel of Linea Sketch on iPad. It has a canvas with no edges and a small floating tool strip. That's about it, on purpose.

![Sketcher in light mode](docs/screenshot-light.png)

<details>
<summary>Dark mode</summary>

![Sketcher in dark mode](docs/screenshot-dark.png)

</details>

## Run

```sh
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
| Select | `S` (the lasso). Draw a loop around strokes or math, then drag to move, or drag the round handle on the corner to resize. ⌫ deletes, ⌘X / ⌘C / ⌘V cut, copy and paste, ⌘A selects everything, Esc deselects. Right-click for the same actions. |
| Convert to LaTeX | Select handwriting, then the **LaTeX** button above it (or ⌘L). Claude reads it and the typeset math takes its place. |
| Edit LaTeX | Double-click a math item, or select it and press Return. ⌘↩ to apply. |
| Revert to Ink | The squiggle button on a selected math item brings the original handwriting back. ⌥⌘C copies the LaTeX source. |
| Layers | View ▸ Show Math Layer / Show Ink Layer. Math sits underneath, ink on top. Hidden layers can't be selected or erased. |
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

## Layout

- `Sources/SketcherCore`: the model (ink layer + math layer), edits, smoothing, hit testing, viewport math, theme and rendering. Unit tested.
- `Sources/Sketcher`: the SwiftUI `DocumentGroup` app, the AppKit canvas view (`CanvasNSView`, selection in `CanvasNSView+Selection`), the tool bar and the Claude CLI recognizer (`LatexRecognizer`).
- `Vendor/SwiftMath`: LaTeX typesetting, patched so its fonts load from inside the app bundle.
- `scripts/build-app.sh`: wraps the SwiftPM binary into `build/Sketcher.app`, generating the icon with `scripts/make-icon.swift`.
