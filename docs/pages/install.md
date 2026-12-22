---
title: Install & run
blurb: Requirements, make deploy, and running from source.
---

Sketcher is a native macOS app written in Swift. There's no download yet: you build it from the repository, which takes one command.

## Requirements

- **macOS 26** and **Xcode 26** (Swift 6.2).
- Optional, for [LaTeX conversion](latex.md): [Claude Code](https://claude.com/claude-code), or an OpenAI, OpenRouter or Gemini API key, or [Ollama](https://ollama.com). Everything else works without them.

## Install into /Applications

```sh
git clone https://github.com/koaning/sketcher.git
cd sketcher
make deploy
```

`make deploy` builds a release copy, installs it as `/Applications/Sketcher.app` and launches it. After that it shows up in Launchpad, Spotlight and Finder like any other app, and double-clicking a `.sketcher` file opens it. Run it again to update; it quits a running copy first.

To install somewhere else, set `APPS_DIR`:

```sh
APPS_DIR=~/Applications make deploy
```

## Run from the repo

```sh
scripts/run.sh          # build build/Sketcher.app and open it
```

This builds `build/Sketcher.app` (generating the app icon on the way) and opens it, replacing any copy that's already running. Handy while you're changing the code.

## Your first board

Sketcher is a document app: **File ▸ New** (⌘N) opens an empty board, and boards save as `.sketcher` files with the usual Mac document features: autosave, versions and Recents.

The tool strip on the left has, from top to bottom: the tools (pen, marker, text, eraser, lasso), line widths, the six colors, the background, light/dark, and undo/redo. Start drawing; the canvas has no edges.

![Sketcher with a small diagram drawn in pen, blue and red ink and a yellow marker](../images/screenshot-light.png)

## Next steps

- [Drawing](drawing.md) covers the pen, marker and eraser.
- [LaTeX conversion](latex.md) explains how to choose and check a provider.
- [Keyboard shortcuts](shortcuts.md) lists everything on one page.
