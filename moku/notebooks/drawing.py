# /// script
# dependencies = ["marimo>=0.25.2", "numpy", "pandas", "altair", "wigglystuff", "drawdata"]
# ///

import marimo

__generated_with = "0.25.2"
app = marimo.App()

with app.setup(hide_code=True):
    import marimo as mo
    import numpy as np
    import pandas as pd
    import altair as alt


@app.cell(hide_code=True)
def intro():
    mo.md("""
    # Drawing

    Open this notebook in moku's **Drawing** view. Sketch something, lasso it with the
    select tool (`S`), press **Ask** (`⌘K`) and say what it should become: *a slider from
    0 to 100*, *a plot of this curve*, *a table of these numbers*. Claude writes a cell
    and its output takes the drawing's place on the board.
    """)
    return


if __name__ == "__main__":
    app.run()
