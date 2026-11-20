# sketcher (Python widget)

The Sketcher whiteboard as an [anywidget](https://anywidget.dev), for Jupyter and marimo.

```python
from sketcher import Sketcher

board = Sketcher()            # or Sketcher.load("notes.sketcher")
board                         # draw in the output
board.drawing                 # the board as a dict (same JSON as .sketcher files)
board.save("notes.sketcher")  # opens in the Mac app too
```

Select handwriting and press **LaTeX** (or ⌘L / Ctrl+L): the kernel runs `claude -p` (Claude Code) and the typeset math takes its place. Use `Sketcher(claude_path=..., latex_model=...)` if `claude` isn't on your `PATH`.

The JavaScript lives in `../web`; `npm run build` there writes `src/sketcher/static/widget.js`.
