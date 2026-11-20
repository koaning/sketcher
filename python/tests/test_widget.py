import json

from sketcher import Sketcher


def test_save_and_load_round_trip(tmp_path):
    stroke = {
        "id": "6F9619FF-8B86-D011-B42D-00C04FC964FF",
        "tool": "pen",
        "color": {"r": 0, "g": 0, "b": 0, "a": 1},
        "swatch": 0,
        "width": 3,
        "points": [[0, 0], [5, 5]],
    }
    board = Sketcher(drawing={"version": 2, "background": "grid", "strokes": [stroke], "math": []})
    path = tmp_path / "board.sketcher"
    board.save(path)
    text = path.read_text()
    assert text.startswith('{"background":"grid","math":[],"strokes":[{"color":')
    assert Sketcher.load(path).drawing == board.drawing
    board.clear()
    assert board.drawing["strokes"] == [] and board.drawing["background"] == "grid"


def test_widget_ships_its_javascript():
    from sketcher import _STATIC

    assert "render" in (_STATIC / "widget.js").read_text()
    assert json.loads(json.dumps(Sketcher().drawing))["version"] == 2


def test_claude_command_and_message():
    from sketcher.claude import command, message

    args = command("/bin/claude", model="sonnet")
    assert args[:2] == ["/bin/claude", "-p"]
    assert args[args.index("--tools") + 1] == ""
    assert args[-2:] == ["--model", "sonnet"]
    msg = json.loads(message("QUJD", "try again"))
    image, text = msg["message"]["content"]
    assert image["source"]["data"] == "QUJD"
    assert text["text"].endswith("\n\ntry again")


def test_missing_claude_is_reported(monkeypatch):
    from sketcher.claude import run_claude

    monkeypatch.setenv("SKETCHER_CLAUDE", "/nonexistent/claude")
    assert run_claude("QUJD") == {"error": "not_found"}


def test_widget_runs_claude_for_custom_messages(monkeypatch):
    import sketcher

    calls, sent = [], []
    monkeypatch.setattr(sketcher, "run_claude", lambda png, note, **kw: calls.append((png, note)) or {"stdout": "x", "stderr": "", "status": 0})
    board = Sketcher()
    monkeypatch.setattr(board, "send", lambda content: sent.append(content))
    board._recognize({"type": "claude", "id": 7, "png": "QUJD", "note": None})
    assert calls == [("QUJD", None)]
    assert sent == [{"type": "claude", "id": 7, "stdout": "x", "stderr": "", "status": 0}]
