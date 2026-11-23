# Drawing (a moku view)

A notebook you draw. Drawing is a view for [moku](https://github.com/marimo-team/moku), marimo's playground of notebook clients, in which the Sketcher board is the notebook. Sketch something, lasso it, press **Ask** (⌘K) and say what it should become: *a slider from 0 to 100*, *a plot of this curve whose amplitude comes from the slider*. Or say nothing: a sketched slider, dropdown, checkbox, table or chart is enough on its own. Claude writes a marimo cell, the cell runs, and its live output takes the drawing's place on the board, where it pans and zooms with everything else.

Select a card together with some notes drawn on it and Ask again (*make it red*, an arrow and *log scale here*) to change that cell. Cards react to each other like any marimo cells, because they are marimo cells.

## Run

```sh
scripts/moku.sh
```

The first run fetches moku into `.moku/` (gitignored) at the commit this was tested with and sets it up, which takes a few minutes. Every run installs the view, starts moku, and opens your browser on it; click `drawing.py`. Ctrl+C stops it. You need Bun, uv, Node and Git (the script says how to get any that's missing), and [Claude Code](https://claude.com/claude-code) logged in for Ask.

The demo notebook imports numpy, pandas and altair. moku runs notebooks offline in a uv sandbox, so a cell can only use packages its notebook declares (and uv has cached).

| On the board | How |
| --- | --- |
| Ask Claude | Lasso (`S`) some drawing, then **Ask** above the selection, ⌘K, or right-click. Enter sends; with nothing typed, Claude works out what the sketch is. Esc cancels while it works. Select one thing at a time: Claude also sees the whole board, so an arrow from a card to your sketch says what feeds it without selecting the card. |
| Change a cell | Select its card (click the header) plus any notes, then Ask. |
| Use a widget | With the select tool, the card's content is live. With a pen, you draw over it. |
| Move, resize | Drag a card by its header; drag the round handle to zoom it. |
| See the code | Double-click a card's header. |
| Back to ink | **Revert to Ink** removes the cell and puts the drawing back. Undo brings the cell back too. |

`scripts/moku.sh test` runs moku's tests and checks (lint, format, types) with the view installed, and `scripts/moku.sh unlink` takes it out again. Set `MOKU_DIR` to use a moku checkout of your own instead of `.moku/`, and `SKETCHER_ASK_MODEL` to pick the model passed to `claude --model`.

## How it fits together

The board itself is Sketcher's web component (`../web`). It knows nothing about notebooks: it has *embed* items, cards whose content the host mounts, and an Ask action that hands the host a picture of the selection and the prompt. This folder is the host.

- `plugin/` is the moku plugin. `controller.ts` runs a board for one notebook; `reconcile.ts` keeps cards and cells in step; `ask.ts` builds what Claude is told and checks what comes back; `board.ts` stores the board in the notebook; `DrawingView.tsx` and `EmbedCard.tsx` render the view and each card's output through `@moku/outputs`.
- `vite/askBridge.ts` adds `/__sketcher/ask` to moku's dev server. It runs `claude -p` with fixed arguments and the prompt in `ask.json`, with no tools, and only answers same-origin JSON requests.
- `scripts/link.ts` copies `plugin/` and `tests/` into the checkout's launcher, so they build against moku's own dependencies and pass its checks, and points `<moku>/.cache/sketcher` at this repo for the board's source and the bridge. It registers the view with two small edits to moku's `main.tsx` and `vite.config.ts`, keeps copying while moku runs, and `pull` copies moku-formatted files back. The view also makes itself the launcher's default *Open with* choice until you pick another.

A card names its cell by cell name, because marimo files keep names but not cell IDs, and carries the code it was made with, so undo, redo, paste and Revert to Ink can always recreate or remove the cell. When a card appears or is re-asked, the board's code wins; otherwise the cell wins, so edits made in moku's Notebook view flow back into the card.

The board (ink and card layout) lives in the notebook file itself, in a disabled, hidden cell named `sketcher_board` holding a compressed string, so `drawing.py` is still an ordinary marimo notebook: `marimo edit drawing.py` opens it with the generated cells, and ignores the board.

Tested against moku `4aeda97` (marimo `96b732be`). moku is young and moves fast; if `link` can't find where to register the view, moku's entry files changed and `scripts/link.ts` needs a look.

## Limits

- One Ask writes one cell. A slider and a plot of it are two asks, which is also how marimo wants them, since a control's value can only be read by another cell.
- Interactive outputs that compute pointer positions themselves (Vega brushing, some anywidgets) can be off while the board is zoomed. At 100% (⇧0) they're exact.
- Renaming a cell in another view disconnects its card, which then offers to bring the cell back or remove the card.
