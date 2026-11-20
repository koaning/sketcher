"""Runs the `claude` CLI for handwriting recognition.

The widget sends a PNG; this runs `claude -p` with fixed arguments (no tools, a JSON schema for
the answer) and returns the raw output. The JavaScript side parses it, retries when the LaTeX
doesn't typeset, and turns failures into readable messages.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

CONFIG = json.loads((Path(__file__).parent / "claude.json").read_text())

_COMMON_DIRS = [
    Path.home() / ".local" / "bin",
    Path.home() / ".claude" / "local",
    Path("/opt/homebrew/bin"),
    Path("/usr/local/bin"),
]


def find_claude(explicit: str | os.PathLike | None = None) -> str | None:
    """The `claude` executable: `explicit`, `$SKETCHER_CLAUDE`, `$PATH`, then the usual install spots."""
    for candidate in (explicit, os.environ.get("SKETCHER_CLAUDE")):
        if candidate:
            return str(candidate) if os.access(candidate, os.X_OK) else None
    found = shutil.which("claude")
    if found:
        return found
    for directory in _COMMON_DIRS:
        path = directory / "claude"
        if os.access(path, os.X_OK):
            return str(path)
    return None


def command(executable: str, model: str | None = None) -> list[str]:
    args = [
        executable,
        "-p",
        "--input-format", "stream-json",
        "--output-format", "stream-json",
        "--verbose",
        "--tools", "",
        "--json-schema", CONFIG["schema"],
        "--system-prompt", CONFIG["systemPrompt"],
        "--no-session-persistence",
        "--strict-mcp-config",
        "--disable-slash-commands",
    ]
    if model:
        args += ["--model", model]
    return args


def message(png_base64: str, note: str | None) -> str:
    """The single stream-json user message: the image plus the instruction."""
    text = CONFIG["prompt"] + (f"\n\n{note}" if note else "")
    content = [
        {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": png_base64}},
        {"type": "text", "text": text},
    ]
    return json.dumps({"type": "user", "message": {"role": "user", "content": content}}) + "\n"


def run_claude(
    png_base64: str,
    note: str | None = None,
    *,
    claude_path: str | os.PathLike | None = None,
    model: str | None = None,
) -> dict:
    """Runs one recognition. Returns ``{stdout, stderr, status}`` or ``{error, message}``."""
    executable = find_claude(claude_path)
    if executable is None:
        return {"error": "not_found"}
    env = dict(os.environ)
    # Don't let a parent Claude Code session leak into the child.
    env.pop("CLAUDECODE", None)
    env.pop("CLAUDE_CODE_ENTRYPOINT", None)
    try:
        # An empty working directory, so no project settings or CLAUDE.md get picked up.
        with tempfile.TemporaryDirectory(prefix="sketcher-") as cwd:
            done = subprocess.run(
                command(executable, model),
                input=message(png_base64, note),
                capture_output=True,
                text=True,
                cwd=cwd,
                env=env,
                timeout=CONFIG["timeoutSeconds"],
            )
    except subprocess.TimeoutExpired:
        return {"error": "timeout"}
    except OSError as exc:
        return {"error": "failed", "message": str(exc)}
    return {"stdout": done.stdout, "stderr": done.stderr, "status": done.returncode}
