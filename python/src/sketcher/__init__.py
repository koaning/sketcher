"""The Sketcher whiteboard as an anywidget, for Jupyter and marimo."""

from __future__ import annotations

import json
import os
import threading
from pathlib import Path

import anywidget
import traitlets

from .claude import run_claude

__all__ = ["Sketcher"]

_STATIC = Path(__file__).parent / "static"


def empty_drawing(background: str = "dots") -> dict:
    """A board with no strokes or math, in the `.sketcher` JSON format."""
    return {"version": 2, "background": background, "strokes": [], "math": []}


class Sketcher(anywidget.AnyWidget):
    """An infinite whiteboard. ``drawing`` holds the board in the `.sketcher` JSON format.

    "Convert to LaTeX" runs the `claude` CLI (Claude Code) in the kernel, so it uses your
    existing Claude login. ``claude_path`` points at the executable if it isn't on ``$PATH``;
    ``latex_model`` is passed to ``claude --model`` (both also read ``$SKETCHER_CLAUDE`` and
    ``$SKETCHER_LATEX_MODEL``).
    """

    _esm = _STATIC / "widget.js"

    drawing = traitlets.Dict(default_value=empty_drawing()).tag(sync=True)
    """The board: ``{"version", "background", "strokes", "math"}``. Updates after every edit."""

    appearance = traitlets.Enum(["system", "light", "dark"], default_value="system").tag(sync=True)
    height = traitlets.Int(600).tag(sync=True)
    """Height of the widget in pixels."""

    def __init__(
        self,
        drawing: dict | None = None,
        *,
        claude_path: str | os.PathLike | None = None,
        latex_model: str | None = None,
        **kwargs,
    ):
        super().__init__(drawing=drawing if drawing is not None else empty_drawing(), **kwargs)
        self.claude_path = claude_path
        self.latex_model = latex_model or os.environ.get("SKETCHER_LATEX_MODEL")
        self.on_msg(self._handle_message)

    def _handle_message(self, _widget, content, _buffers) -> None:
        if not isinstance(content, dict) or content.get("type") != "claude":
            return
        # Recognition takes seconds; don't block the kernel while Claude thinks.
        threading.Thread(target=self._recognize, args=(content,), daemon=True).start()

    def _recognize(self, request: dict) -> None:
        try:
            reply = run_claude(
                str(request.get("png", "")),
                request.get("note") or None,
                claude_path=self.claude_path,
                model=self.latex_model,
            )
        except Exception as exc:  # report anything unexpected to the board instead of the void
            reply = {"error": "failed", "message": str(exc)}
        self.send({"type": "claude", "id": request.get("id"), **reply})

    @classmethod
    def load(cls, path: str | Path, **kwargs) -> "Sketcher":
        """Opens a `.sketcher` file (from the Mac app or :meth:`save`)."""
        return cls(drawing=json.loads(Path(path).read_text()), **kwargs)

    def save(self, path: str | Path) -> None:
        """Writes the board as a `.sketcher` file the Mac app can open."""
        Path(path).write_text(json.dumps(self.drawing, sort_keys=True, separators=(",", ":")))

    def clear(self) -> None:
        """Removes all strokes, math and embedded items, keeping the background."""
        kept = {k: v for k, v in self.drawing.items() if k != "embeds"}
        self.drawing = {**kept, "strokes": [], "math": []}

    @property
    def strokes(self) -> list[dict]:
        return list(self.drawing.get("strokes", []))
