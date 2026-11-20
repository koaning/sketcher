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
```

You need macOS 26 and Xcode 26 / Swift 6.2.

## Using it

| Action | How |
| --- | --- |
| Pen / Marker / Eraser | `P` / `M` / `E`, or the strip on the left. Flipping a tablet pen to its eraser end erases. |
| Colors | `1`–`6`, or the swatches |
| Line width | `[` / `]` |
| Pan | two-finger scroll, space-drag, or middle-drag |
| Zoom | pinch, ⌘-scroll, ⌘= / ⌘−, ⌘1 actual size, ⌘0 fit to content |
| Undo / Redo | ⌘Z / ⇧⌘Z, or the arrows in the strip |
| Background | the dots button in the strip (plain / dots / grid) |
| Light / Dark | the moon/sun button in the strip, or View ▸ Appearance (which also has Match System, the default) |
| Export | File ▸ Export as PNG… (⇧⌘E), Copy as Image (⇧⌘C) |
| Clear | Edit ▸ Clear Canvas (⇧⌘⌫). Can be undone. |

Boards are saved as `.sketcher` files (JSON) with the usual Mac document features: autosave, versions and Recents.

Light and dark each have their own six colors (ink black / chalk white, gray, blue / sky, red / coral, green / mint, yellow). A stroke remembers which slot it was drawn with, so a board switches cleanly between modes.

## Layout

- `Sources/SketcherCore`: the model, smoothing, hit testing, viewport math, theme and rendering. Pure CoreGraphics, unit tested.
- `Sources/Sketcher`: the SwiftUI `DocumentGroup` app, the AppKit canvas view (`CanvasNSView`) and the tool bar.
- `scripts/build-app.sh`: wraps the SwiftPM binary into `build/Sketcher.app`, generating the icon with `scripts/make-icon.swift`.
