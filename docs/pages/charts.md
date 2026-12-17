---
title: Chart axes
blurb: Drop in a pair of axes with a light grid, then sketch your chart over it.
---

Sometimes you want to sketch a chart: a curve, a few bars, a parabola through the origin. Drawing the axes and a neat grid by hand first is a chore, so Sketcher can stamp them onto the board for you.

![Two charts on the board: a blue S-curve over axes that meet in the bottom-left corner, and a green parabola and blue sine wave over four-quadrant axes](../images/charts-light.png)

## Insert a chart

| Chart | Menu | Keys |
| --- | --- | --- |
| Axes in the bottom-left corner | Insert ▸ Chart Axes | ⇧⌘A |
| Axes crossing in the middle | Insert ▸ Four-Quadrant Axes | ⌥⇧⌘A |

The chart button in the tool strip (above the background button) offers the same two. The chart lands under the pointer, or in the middle of the view if the pointer isn't over the board, and starts out selected.

## Draw over it

Charts sit underneath your ink, so just pick the pen or marker and draw. The eraser leaves the chart alone, so you can erase a wrong curve without touching the axes.

The chart's grid uses the same spacing as the canvas grid, and charts always sit on grid points. Hold ⌥ while drawing and your lines snap to the chart's grid lines: handy for bars, thresholds and asymptotes. See [Drawing](drawing.md) for more on straight lines and snapping.

## Move, resize, delete

![The corner-axes chart selected, with a dashed outline, a round corner handle and a delete button above it](../images/charts-selected-light.png)

- **Click** a chart to select it, and drag to move it. It stays on the grid.
- Drag the **corner handle** to add or remove grid cells. The chart grows by whole cells instead of stretching, so the grid stays square. (When other items are selected too, the handle scales everything together, as usual.)
- **⌫** deletes it. Copy, paste, undo and PNG export work like they do for everything else. See [Selection](selection.md).

## Layer

Charts have their own layer, above pictures and below math, text and ink. See [Layers, colors & view](canvas.md#layers). Like everything else they follow light and dark mode, and the grid thins out when you zoom far out.

The [web version](web.md) opens boards with charts but doesn't show them yet.
