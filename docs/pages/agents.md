---
title: Coding agents
blurb: Let Claude Code (or any agent) see the board you're looking at and what you've selected.
---

Sketcher can tell a coding agent what you're looking at. Ask Claude Code "what do you make of the diagram I selected?" in your terminal and it can read the selection and look at it.

It's on by default. Change it in **Sketcher ▸ Settings ▸ Agents**.

## How it works

Sketcher keeps one small file up to date:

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

It holds references only: the path of the board in the frontmost window, the part of it on screen (in canvas coordinates), and the IDs of the selected items. The IDs match the `id` fields in the [board file](file-format.md). No pictures and no copy of the board, so it stays a few hundred bytes however big the board gets.

- **Throttled.** Sketcher writes the file a moment after you stop changing things (500 ms by default), and at least every couple of seconds while you keep panning. Nothing is written while you draw, and nothing at all when nothing changed.
- **Exact when it matters.** Switching away from Sketcher, which is what you do to talk to the agent, writes the file immediately. If the board has unsaved edits it is saved first, so the IDs in `state.json` are always in the board file. `saved` says whether the file has every edit.
- **Untitled boards** are covered too: `board` then points at macOS's autosave copy.
- The file is removed when you quit Sketcher, close the last board, or turn sharing off.

## Settings

**Sketcher ▸ Settings ▸ Agents** (⌘,):

| Setting | Default | |
| --- | --- | --- |
| Share view with coding agents | On | Off removes `state.json` and stops all writes. |
| Update delay | 500 ms | How long to wait after a change before writing (0–10000). |

The same settings from Terminal: `defaults write com.koaning.sketcher ShareViewWithAgents -bool false` and `defaults write com.koaning.sketcher ShareViewDelayMilliseconds -int 250`. Sketcher picks these up on its next launch.

## Rendering on demand

To look at ink (which is stored as raw points), an agent renders a PNG only when it needs one, with the `sketcher-render` tool inside the app:

```sh
R=/Applications/Sketcher.app/Contents/MacOS/sketcher-render
$R --selection -o sel.png                 # what's selected right now
$R --selection --context -o around.png    # the selection with its surroundings
$R --view -o view.png                     # what's on screen right now
$R board.sketcher --ids ID,ID -o items.png
$R board.sketcher --rect X,Y,W,H -o region.png
```

Add `--dark` for the slate board and `--scale 1` for a smaller picture. `$R --help` lists everything. In a checkout, `swift run sketcher-render …` does the same.

## The Claude Code skill

A skill tells Claude Code where the file is and how to use it, so you don't have to. Install it from **Sketcher ▸ Settings ▸ Agents ▸ Install Claude Code Skill**, or from a checkout with:

```sh
make install-skill      # copies skills/sketcher/SKILL.md to ~/.claude/skills/sketcher/
```

Then, in any project, ask about "my sketch", "the board" or "what I selected". The skill reads `state.json`, pulls text and LaTeX straight from the board file, and renders a PNG when it needs to see ink or layout. Other agents can use the same file and tool; [the skill](https://github.com/koaning/sketcher/blob/main/skills/sketcher/SKILL.md) doubles as instructions for them.
