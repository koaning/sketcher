import marimo

app = marimo.App(width="medium")


@app.cell
def _():
    import marimo as mo
    from sketcher import Sketcher
    return Sketcher, mo


@app.cell
def _(Sketcher, mo):
    board = mo.ui.anywidget(Sketcher(height=520))
    board
    return (board,)


@app.cell
def _(board, mo):
    drawing = board.value["drawing"]
    strokes, math = drawing.get("strokes", []), drawing.get("math", [])
    mo.md(
        f"**{len(strokes)}** strokes and **{len(math)}** math items on the board."
        + "".join(f"\n\n$${m['latex']}$$" for m in math)
    )
    return


if __name__ == "__main__":
    app.run()
