---
title: LaTeX conversion
blurb: Turn handwritten math into typeset LaTeX with Claude, then edit or revert it.
---

Write some math by hand, lasso it, and press the **LaTeX** button above the selection (or ⌘L). Claude reads the handwriting and the typeset math takes its place.

![Handwritten x² + y² selected, with the LaTeX button above it, next to a typeset integral](../images/latex-light.png)

A conversion usually takes a few seconds. You can keep drawing meanwhile, and convert several things at once.

## Setup: Claude Code

Conversion runs [Claude Code](https://claude.com/claude-code) (`claude -p`) in the background, so it uses your existing Claude login. No API key needed.

1. Install Claude Code.
2. Run `claude` once in Terminal and log in.

That's it. Only a picture of the selected strokes is sent, with no tools enabled.

### Optional settings

```sh
defaults write com.koaning.sketcher ClaudePath /path/to/claude   # if it isn't found automatically
defaults write com.koaning.sketcher LatexModel sonnet            # model passed to claude --model (default: Claude Code's)
```

## Working with math items

| Action | How |
| --- | --- |
| Edit the LaTeX | Double-click a math item, or select it and press Return. ⌘↩ applies. |
| Revert to ink | The squiggle button on a selected math item brings the original handwriting back. |
| Copy the source | ⌥⌘C copies the LaTeX. |
| Move, resize, delete | Like any other selection: drag it, drag the corner handle, ⌫. |

A math item keeps the handwriting it came from, so reverting is always possible, even after saving and reopening the board.

## What gets typeset

Math is typeset with a vendored copy of [SwiftMath](https://github.com/mgriebling/SwiftMath), which covers common LaTeX math but not every package.

- Common commands it lacks (`\dfrac`, `\operatorname`, `align`, `aligned` without `&`, …) are rewritten just for display. The stored and copied LaTeX stays as written.
- If Claude's answer still can't be typeset, Sketcher asks once more.
- Anything left shows as red-underlined source until you fix it.

> The [web version](web.md) typesets with MathJax instead, which handles `align`, `\dfrac` and `\operatorname` natively.
