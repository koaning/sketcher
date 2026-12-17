---
title: Python & anywidget
blurb: The Sketcher board as a widget in Jupyter and marimo.
---

The `python/` folder holds `sketcher`, a Python package that wraps the [web version](web.md) of the board as an [anywidget](https://anywidget.dev). It runs in Jupyter, VS Code notebooks and marimo, and reads and writes the same `.sketcher` files as the Mac app.

## Install

The package isn't on PyPI yet; install it from a checkout:

```sh
pip install ./python          # or: uv pip install ./python
```

The widget's JavaScript (`python/src/sketcher/static/widget.js`) is built from `web/`. If you change the web code, rebuild it with `npm run build` in `web/`.

## Use it

```python
from sketcher import Sketcher

board = Sketcher()                        # or Sketcher.load("notes.sketcher")
board                                     # draw in the output
board.drawing                             # the board as a dict, updated after every edit
board.save("notes.sketcher")              # opens in the Mac app too
```

| API | What it does |
| --- | --- |
| `Sketcher(drawing=None, *, claude_path=None, latex_model=None, height=600, appearance="system")` | A new board, optionally starting from a drawing dict. |
| `Sketcher.load(path)` | Opens a `.sketcher` file. |
| `board.save(path)` | Writes a `.sketcher` file the Mac app can open. |
| `board.drawing` | The board as a dict in the [file format](file-format.md). It updates after every edit, and assigning to it redraws the board. |
| `board.strokes` | The strokes on the ink layer, as a list of dicts. |
| `board.clear()` | Removes all strokes and math, keeping the background. |
| `board.height` | Height of the widget in pixels. |
| `board.appearance` | `"system"`, `"light"` or `"dark"`. |

## marimo

Wrap the widget with `mo.ui.anywidget` to make it reactive: cells that read `board.value` rerun after every edit.

```python
import marimo as mo
from sketcher import Sketcher

board = mo.ui.anywidget(Sketcher(height=520))
board
```

```python
drawing = board.value["drawing"]
mo.md("\n\n".join(f"$${m['latex']}$$" for m in drawing.get("math", [])))
```

The repo has a ready-made demo:

```sh
cd python && uv run --group dev marimo edit demo.py
```

## LaTeX conversion in a notebook

Select handwriting and press **LaTeX** (or ⌘L / Ctrl+L). The kernel runs `claude -p` (Claude Code) with the same flags as the Mac app, so it uses your Claude login, exactly as described in [LaTeX conversion](latex.md). The kernel stays responsive while Claude thinks.

If `claude` isn't on the kernel's `PATH`, or you want a specific model:

```python
board = Sketcher(claude_path="/opt/homebrew/bin/claude", latex_model="sonnet")
```

or set `SKETCHER_CLAUDE` / `SKETCHER_LATEX_MODEL` in the kernel's environment.

## Limits

The widget is the web version, so it shares its [limits](web.md#what-it-supports): pictures, text and chart axes aren't shown yet, and saving a board from the widget drops them.
