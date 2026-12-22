---
title: Development
blurb: Repo layout, running the tests, and rendering the docs screenshots.
---

## Layout

| Path | What's in it |
| --- | --- |
| `Sources/SketcherCore` | The model (ink, math, text and image layers), edits, smoothing, hit testing, viewport math, theme and rendering. Unit tested. |
| `Sources/Sketcher` | The SwiftUI `DocumentGroup` app, the AppKit canvas view (`CanvasNSView`, selection in `CanvasNSView+Selection`, pictures in `CanvasNSView+ImageEditing`, text in `CanvasNSView+Text`), the tool strip, LaTeX recognition (the shared prompt and retry in `LatexRecognizer`, providers and settings in `LatexProvider`, `CLIRecognizers` (Claude Code) and `HTTPRecognizers` (OpenAI, OpenRouter, Ollama, Gemini), and the LaTeX Settings tab in `LatexSettingsView`) and sharing the view with agents (`AgentLink`, which also holds the Agents Settings tab). |
| `Sources/SketcherRender` | `sketcher-render`, the command-line renderer for agents (the logic is `RenderCommand` in `SketcherCore`). |
| `skills/sketcher` | The Claude Code skill; `make install-skill` installs it. |
| `Vendor/SwiftMath` | LaTeX typesetting, patched so its fonts load from inside the app bundle. |
| `web/` | The [browser version](web.md). |
| `python/` | The `sketcher` [anywidget package](python.md) and a marimo demo. |
| `scripts/` | `build-app.sh` wraps the SwiftPM binary into `build/Sketcher.app` (generating the icon with `make-icon.swift`); `run.sh` and `deploy.sh` build and launch it; `build_site.py` builds this site. |
| `docs/` | This site: pages in `docs/pages`, pictures in `docs/images`, templates and CSS in `docs/site`, plus `llms.txt`. |

## Tests

```sh
swift test                                                    # unit + in-process canvas tests
SKETCHER_LIVE_CLAUDE=1 swift test --filter LiveClaudeTests    # round-trip through the real claude CLI
cd web && npm test                                            # web core tests + canvas tests in headless Chromium
```

The canvas tests drive the real `CanvasNSView` in an offscreen window with synthesized mouse and key events.

## Screenshots

The pictures in these docs are rendered by the tests, through the real canvas, in both light and dark:

```sh
SKETCHER_DOCS_SHOTS=$PWD/docs/images swift test --filter DocsScreenshotTests   # docs/images/<scene>-{light,dark}.png
```

Each scene is a test in `Tests/SketcherTests/DocsScreenshotTests.swift` that writes a light and a dark PNG. The suite is skipped unless `SKETCHER_DOCS_SHOTS` is set.

- **The home page picture** is an ordinary board: [`docs/boards/hero.sketcher`](https://github.com/koaning/sketcher/blob/main/docs/boards/hero.sketcher). Open it in Sketcher, edit and save, then run the command above. The shot frames everything on the board to the right of the tool strip (it zooms out if needed, never in), so you don't have to keep things inside a fixed area.
- The other scenes (`selection`, `latex`, `text`, `images`, `crop`) are drawn by code in the test, so they stay in sync with the app's UI.

## The docs site

The site is static HTML built by `scripts/build_site.py` (Jinja templates and Markdown, run with `uv`), the same setup as [CalmCards](https://koaning.github.io/calmcards/).

```sh
make build-site      # -> site/
make serve-site      # build, then serve on http://127.0.0.1:8090 (SITE_PORT=... to change)
```

- Each page is a Markdown file in `docs/pages/` with `title:` and `blurb:` front matter. The sidebar order lives in `SECTIONS_STRUCTURE` at the top of the build script.
- Link to other pages as `other.md` and to pictures as `../images/name.png`, so the files also read well on GitHub. A `name-light.png` with a `name-dark.png` next to it follows the site's light/dark toggle.
- Every page is also published as Markdown (`docs/<page>.md`), next to `llms.txt`.

The **Deploy GitHub Pages** workflow builds and publishes the site on every push to `main`.
