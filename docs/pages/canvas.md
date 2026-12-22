---
title: Layers, colors & view
blurb: Layers, light and dark palettes, backgrounds, panning, zooming and export.
---

## Layers

A board has five fixed layers. From the bottom up:

1. **Pictures**: pasted and dropped images.
2. **Charts**: [chart axes](charts.md) and their grids.
3. **Math**: typeset LaTeX.
4. **Text**: typed or dictated text.
5. **Ink**: pen and marker strokes, always on top.

**View ▸ Show Math Layer / Show Text Layer / Show Ink Layer** hide and show them. Hidden layers can't be selected or erased, which makes them a handy way to work on one layer without disturbing the others.

## Colors

Light and dark mode each have their own four colors:

| Key | Light | Dark |
| --- | --- | --- |
| `1` | ink black | chalk white |
| `2` | gray | gray |
| `3` | blue | sky |
| `4` | red | coral |

Boards drawn before the strip was trimmed may also use green (mint) and yellow; those strokes keep switching with the theme.

A stroke remembers which **slot** it was drawn with, not the exact color, so a board switches cleanly between modes: black ink becomes chalk white, blue becomes sky.

![The diagram from the home page in dark mode: chalk-white boxes, a sky-blue arrow and coral lines](../images/screenshot-dark.png)

## Light and dark

The moon/sun button in the strip flips between light and dark. **View ▸ Appearance** has the same choice plus **Match System**, which is the default.

## Background

The dots button in the strip cycles through **plain**, **dots** and **grid**. The background is saved with the board, and [grid snapping](drawing.md#snap-to-the-grid) uses the same spacing whichever one you pick.

## Pan and zoom

The canvas has no edges.

| Action | How |
| --- | --- |
| Pan | Two-finger scroll, space-drag, or middle-drag. |
| Zoom | Pinch, or ⌘-scroll. |
| Zoom in / out | ⌘= / ⌘−. |
| Actual size | ⌘1. |
| Fit to content | ⌘0. |

## Export

- **File ▸ Export as PNG…** (⇧⌘E) saves the board as a picture.
- **File ▸ Copy as Image** (⇧⌘C) puts it on the clipboard, ready to paste into a chat or a doc.

## Clear

**Edit ▸ Clear Canvas** (⇧⌘⌫) empties the board. It can be undone.
