---
title: Web version
blurb: The TypeScript port of the board, its dev server, and what it supports.
---

`web/` is a TypeScript port of the board for browsers. It's built to run as the [anywidget](python.md) in Jupyter and marimo, and also works as a standalone page. It reads and writes the same `.sketcher` JSON as the Mac app.

## What it supports

The web version does what the Mac app does, including the math layer, **except pictures, text and chart axes**: it doesn't show them yet (it still opens boards that have them), and saving a board there drops them.

- Math is typeset with [MathJax](https://www.mathjax.org) (SVG, bundled, works offline), which handles `align`, `\dfrac`, `\operatorname` and friends natively.
- Convert to LaTeX runs `claude -p`, with the same flags as the Mac app: in the Python kernel for the widget, or in the dev server for the standalone page.

A few things differ from the Mac app because browsers keep some keys for themselves:

- **⇧0** is Actual Size (browsers use ⌘1 for switching tabs).
- The View menu's layer toggles live in the **right-click menu** on empty canvas.

## Run it

```sh
cd web && npm install
npm run dev      # standalone page at http://localhost:5173
```

The standalone page autosaves in the browser. ⌘S downloads a `.sketcher` file; drop one onto the page to open it.

## Build and test

```sh
npm test         # core tests in Node + canvas tests in headless Chromium
npm run build    # writes python/src/sketcher/static/widget.js
```

## Layout

| Path | What's in it |
| --- | --- |
| `src/core` | The model: drawing, edits, smoothing, hit testing, viewport math and the `.sketcher` codec. No DOM. |
| `src/render` | Drawing with Canvas 2D. |
| `src/canvas` | The board component. |
| `src/math` | MathJax typesetting and the Convert to LaTeX client. |
| `src/ui` | The tool strip, selection bar, menus and math editor. |
| `src/widget.ts` | The anywidget entry point. |
| `src/dev`, `vite/` | The standalone page and the dev server's bridge to `claude`. |
