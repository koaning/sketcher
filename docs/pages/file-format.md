---
title: File format
blurb: What's inside a .sketcher file, for scripts, notebooks and other tools.
---

A `.sketcher` file is plain JSON: the Mac app's `Drawing` model, encoded with Swift's `Codable`. The Mac app, the [web version](web.md) and the [Python widget](python.md) all read and write it, so a board can move freely between them.

## Top level

```json
{
  "background": "dots",
  "images": [],
  "math": [],
  "strokes": [],
  "texts": [],
  "version": 5,
  "widgets": []
}
```

| Key | Type | Notes |
| --- | --- | --- |
| `version` | int | 1: strokes only. 2: adds `math`. 3: adds `images`. 4: adds `texts`. 5: adds `widgets`. |
| `background` | string | `"plain"`, `"dots"` or `"grid"`. |
| `strokes` | array | The ink layer. |
| `math` | array | The math layer. Missing in version 1. |
| `images` | array | The picture layer. Missing before version 3. |
| `texts` | array | The text layer. Missing before version 4. |
| `widgets` | array | The chart layer. Missing before version 5. |

Readers treat missing layers as empty, so older boards open fine. The Mac app writes keys sorted and slashes unescaped.

## Shared shapes

- **Points** and **sizes** are two-number arrays: `[x, y]` and `[width, height]`.
- **Rects** are `[[x, y], [width, height]]`.
- **Colors** are objects with `r`, `g`, `b`, `a` from 0 to 1.
- **IDs** are UUID strings.
- Coordinates are canvas units, with y pointing down.

### Swatches

Strokes, math and text have a `color` and an optional `swatch`: the palette slot (0–5) they were drawn with. When `swatch` is set, the color comes from the current light or dark palette and `color` is only a fallback. When it's missing, the item is shown exactly as `color`. See [Colors](canvas.md#colors).

## Strokes

```json
{
  "id": "0B7D6E0A-5F4C-4E57-9D4A-0E2B3F1A6C11",
  "tool": "pen",
  "color": {"r": 0.05, "g": 0.42, "b": 0.88, "a": 1},
  "swatch": 2,
  "width": 2.5,
  "points": [[120, 80], [124, 82], [131, 85]]
}
```

`tool` is `"pen"` or `"marker"`. Markers are drawn translucent; the alpha isn't stored in `color`.

## Math items

| Key | Notes |
| --- | --- |
| `id`, `color`, `swatch` | As above. |
| `latex` | The LaTeX source, exactly as written. |
| `origin` | Top-left corner. |
| `fontSize` | In canvas units. |
| `size` | Typeset size, cached so bounds never need typesetting. |
| `ink` | The strokes this item was converted from, for Revert to Ink. Empty if there were none. |

## Text items

| Key | Notes |
| --- | --- |
| `id`, `color`, `swatch` | As above. |
| `text` | The text. `\n` starts a new line; lines never wrap. |
| `origin` | Top-left corner. |
| `fontSize` | In canvas units. Resizing scales it. |
| `size` | Laid-out size, cached. |
| `style` | `"sans"`, `"serif"`, `"rounded"` or `"mono"`. Missing or unknown means `"sans"`. |

## Images

| Key | Notes |
| --- | --- |
| `id` | As above. |
| `data` | The source image, PNG or JPEG, base64-encoded. Never changed by cropping. |
| `center` | Middle of the visible (cropped) part. Rotation pivots here. |
| `size` | Displayed size of the cropped part, before rotation. |
| `rotation` | Radians, clockwise on screen. |
| `crop` | The visible part of the source as fractions of its width and height. `[[0, 0], [1, 1]]` shows it all. |

## Widgets

[Chart axes](charts.md) and any future templates.

| Key | Notes |
| --- | --- |
| `id` | As above. |
| `kind` | `"chartAxes"` (axes meeting in the bottom-left corner) or `"chartQuadrants"` (axes crossing in the middle). Widgets of a kind the reader doesn't know are skipped, so boards from newer versions still open. |
| `origin` | Top-left corner of the gridded plot area. The axes, ticks and arrowheads extend a little outside it. |
| `columns`, `rows` | Grid cells across and down, 2 to 200. |
| `cellSize` | Side of one grid cell in canvas units. Inserted charts use the canvas grid spacing (24). |

## Reading a board from Python

```python
import json

board = json.load(open("notes.sketcher"))
for m in board.get("math", []):
    print(m["latex"])
```
