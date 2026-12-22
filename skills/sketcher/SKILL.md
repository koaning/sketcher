---
name: sketcher
description: See what the user is looking at or has selected in Sketcher, their Mac whiteboard app. Use when they refer to their sketch, board, whiteboard, drawing, diagram, "what I drew", "what I selected" or "what's on my screen" in Sketcher.
---

# Looking at the user's Sketcher board

Sketcher writes what the frontmost board shows to a small JSON file:

```
~/Library/Application Support/Sketcher/live/state.json
```

```json
{
  "name": "ideas",
  "board": "/Users/me/Notes/ideas.sketcher",
  "saved": true,
  "visibleRect": { "x": -120, "y": 40, "width": 1440, "height": 900 },
  "zoom": 1,
  "selection": ["5F3A…", "9C01…"],
  "selectionBounds": { "x": 200, "y": 180, "width": 320, "height": 140 },
  "renderer": "/Applications/Sketcher.app/Contents/MacOS/sketcher-render",
  "updatedAt": "2026-12-22T14:03:11Z"
}
```

It holds references only. `board` is the `.sketcher` file (JSON), and `selection` lists the `id`s of
the selected items in it. `visibleRect` and `selectionBounds` are in canvas coordinates. The file is
rewritten shortly after the user changes something and immediately when they switch away from
Sketcher, so it's current whenever they're talking to you.

## Steps

1. Read `state.json`. If it's missing, Sketcher is closed or sharing is off: ask the user to open
   Sketcher and turn on **Sketcher ▸ Settings ▸ Share view with coding agents**.
2. Decide what the user means: the selection if `selection` is non-empty and they say "this",
   "selected" or "these"; otherwise what's on screen (`visibleRect`).
3. Look the items up in the board file. Every item has an `id`, in one of these arrays:
   - `texts`: typed or dictated text, readable as is (`text`)
   - `math`: converted handwriting, as LaTeX (`latex`)
   - `strokes`: ink, stored as raw points. Don't try to read these; render them instead (step 4)
   - `images`: pasted pictures (base64, large; don't print them)
   - `widgets`: chart axes and quadrants
   The file can be big (images). Use `jq` or a short script to pull out only the items you need
   rather than reading the whole file.
4. If the selection or view has ink, images or a layout that matters, render it and look at the PNG:

   ```sh
   R="$(jq -r .renderer ~/Library/Application\ Support/Sketcher/live/state.json)"
   "$R" --selection -o /tmp/sketcher-selection.png         # just the selected items
   "$R" --selection --context -o /tmp/sketcher-around.png  # the selection plus what's around it
   "$R" --view -o /tmp/sketcher-view.png                   # what's on screen
   "$R" "$BOARD" --ids ID,ID -o /tmp/items.png             # any items of any board
   "$R" "$BOARD" --rect X,Y,W,H -o /tmp/region.png         # any region, in canvas coordinates
   ```

   Add `--dark` for the dark board, `--scale 1` for a smaller image. If `renderer` is null
   (Sketcher run from a dev build), use `swift run sketcher-render` in the Sketcher repo.

## Notes

- If `saved` is false the user has edits the file doesn't have yet. Items you can't find were
  probably just drawn: ask them to switch away from Sketcher once (that saves), or to press ⌘S.
- `board` may point into `~/Library/Autosave Information/` for a board that was never saved.
- Don't edit the `.sketcher` file while Sketcher has it open; it will overwrite your changes.
