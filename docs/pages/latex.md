---
title: LaTeX conversion
blurb: Turn handwritten math into typeset LaTeX with Claude, OpenAI, OpenRouter, Ollama or Gemini, then edit or revert it.
---

Write some math by hand, lasso it, and press the **LaTeX** button above the selection (or ⌘L). The model you chose in Settings reads the handwriting, and the typeset math takes its place.

![Handwritten x² + y² selected, with the LaTeX button above it, next to a typeset integral](../images/latex-light.png)

A conversion usually takes a few seconds. You can keep drawing meanwhile, and convert several things at once.

## Setup: pick a provider

Open **Sketcher ▸ Settings…** (⌘,), go to the **LaTeX** tab, and choose who reads your handwriting. Press **Check** to send a sample (a handwritten *x = 2*) with your settings and see what comes back, before you try it on a board.

![The Settings window set to Ollama, with a server, a model and the Check button](../images/settings-light.png)

| Provider | Needs | Notes |
| --- | --- | --- |
| **Claude Code** (default) | [Claude Code](https://claude.com/claude-code), logged in | Runs `claude -p` with your existing login. No API key. |
| **OpenAI** | An [API key](https://platform.openai.com/api-keys) and a model that accepts images | Calls the Chat Completions API. |
| **OpenRouter** | An [API key](https://openrouter.ai/keys) | One key for many providers' models. **Load list** shows only models that accept images. |
| **Ollama** | [Ollama](https://ollama.com) running, plus a vision model (`ollama pull qwen2.5vl`) | Runs on your own Mac, free and offline. Local models read handwriting less reliably. |
| **Gemini API** | An [AI Studio key](https://aistudio.google.com/apikey) | Calls Google's Gemini API directly. |

For every provider you can also set:

- **Model**: required for the API providers. **Load list** fetches what your key or server offers. Claude Code uses its own default when it's empty.
- **Server**: for the API providers, so you can point Ollama at another machine or OpenAI at a compatible endpoint.
- **Location**: for Claude Code, if `claude` isn't found automatically.

API keys are kept in your login Keychain. If none is saved, Sketcher falls back to `OPENAI_API_KEY`, `OPENROUTER_API_KEY` or `GEMINI_API_KEY` from its environment. That only helps when you launch it from a terminal, because apps opened from Finder don't see shell variables.

Whichever provider you pick, only a picture of the selected strokes is sent. Claude Code runs with no tools enabled.

### From the command line

The Claude Code settings from earlier versions still work:

```sh
defaults write com.koaning.sketcher ClaudePath /path/to/claude   # Location
defaults write com.koaning.sketcher LatexModel sonnet            # Model (default: Claude Code's)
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
- If the model's answer can't be typeset, Sketcher asks once more.
- Anything left shows as red-underlined source until you fix it.

> The [web version](web.md) typesets with MathJax instead, which handles `align`, `\dfrac` and `\operatorname` natively.
