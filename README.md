# Sketcher

A simple whiteboard for the Mac, inspired by the feel of Linea Sketch on iPad. It has a canvas with no edges and a small floating tool strip. That's about it, on purpose.

## Run

```sh
scripts/run.sh          # build build/Sketcher.app and open it
swift test              # unit + in-process canvas tests
SKETCHER_SNAPSHOT=$PWD/.context/screenshot.png swift test   # also render light/dark snapshots
```

You need macOS 26 and Xcode 26 / Swift 6.2.

## Using it

| Action | How |
| --- | --- |
| Pen / Marker / Eraser | `P` / `M` / `E`, or the strip on the left. Flipping a tablet pen to its eraser end erases. |
| Colors | `1`–`8`, or the swatches. The rainbow swatch opens the color panel. |
| Line width | `[` / `]` |
| Pan | two-finger scroll, space-drag, or middle-drag |
| Zoom | pinch, ⌘-scroll, ⌘= / ⌘−, ⌘1 actual size, ⌘0 fit to content |
| Undo / Redo | ⌘Z / ⇧⌘Z, or the arrows in the strip |
| Background | the dots button in the strip (plain / dots / grid) |
| Light / Dark | View ▸ Appearance. Defaults to matching the system. |
| Export | File ▸ Export as PNG… (⇧⌘E), Copy as Image (⇧⌘C) |
| Clear | Edit ▸ Clear Canvas (⇧⌘⌫). Can be undone. |

Boards are saved as `.sketcher` files (JSON) with the usual Mac document features: autosave, versions and Recents.

Strokes are stored as vectors in the color you drew them. In dark mode, neutral inks (black, gray) are shown flipped to light; colored inks stay as they are.

## Layout

- `Sources/SketcherCore`: the model, smoothing, hit testing, viewport math, theme and rendering. Pure CoreGraphics, unit tested.
- `Sources/Sketcher`: the SwiftUI `DocumentGroup` app, the AppKit canvas view (`CanvasNSView`) and the tool bar.
- `scripts/build-app.sh`: wraps the SwiftPM binary into `build/Sketcher.app`, generating the icon with `scripts/make-icon.swift`.
