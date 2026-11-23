# /// script
# requires-python = "==3.14.*"
# dependencies = ["marimo>=0.25.2", "numpy", "pandas", "altair", "wigglystuff", "drawdata", "matplotlib"]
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


@app.cell
def mu_slider():
    mu = mo.ui.slider(0, 100, value=75, label="mu", full_width=True)
    mu
    return (mu,)


@app.cell
def sigma_slider():
    sigma = mo.ui.slider(0, 100, value=25, label="sigma", full_width=True)
    sigma
    return (sigma,)


@app.cell
def simulation_histogram(color, mu, sigma):
    _rng = np.random.default_rng(42)
    _samples = _rng.normal(mu.value, max(sigma.value, 0.01), size=2000)
    _df = pd.DataFrame({"value": _samples})

    alt.Chart(_df).mark_bar(color=color.value["color"]).encode(
        x=alt.X("value:Q", bin=alt.Bin(maxbins=40), title="value"),
        y=alt.Y("count():Q", title="count"),
    ).properties(width=800, height=190, title="histogram")


@app.cell
def color_picker():
    from wigglystuff import ColorPicker as _ColorPicker

    color = mo.ui.anywidget(_ColorPicker(color="#1f6fd8"))
    color
    return (color,)


@app.cell(disabled=True, hide_code=True)
def sketcher_board():
    # sketcher:board v1: the Drawing view's ink and card layout (deflate, base64)
    _board = (
        "7Xzbil1JkuWvHM48jATbHb+Ym5kL9LDPDRqmYYZumGlSSXJCcUIKFBcRl6rKKfJ1PmA+sb+kWWa+QxGq"
        "7mp1FgHTMC9JnhW+/Wpul2Xm+vP67Pjxy6e728eb8/W79fntw/16Wp+uz07n9+t3P/15fX58OK7f/Xl9"
        "vP/yd2ghVT7S2eksdP54CpQuSjheSAmncq6tn1U69rP1tP54e35av1tfP67er65v4+NlvL+6PD/dvUnT"
        "Kqc0rf5wvHo8vZc2ra6OZ6er9x/W148f1tPq4vHq6pc/Xp4/fH7/j3ePp7cfbq4f19P6/HRxeXPClNbX"
        "j+ufp/XXu9vrrw/rd+u/P345rS4fVseVj7D+bVpfYqaHkmrfb1LY7akFokMKutkfguatJm2UidJ6Wl/e"
        "fLGFfry9ur2zla7f5Wl9tn6XYq/T+pP9T5vWd/4/T92TSuO2D7zPEkj2u7CRkkPeZ2beprbbb9fT+uvt"
        "5c0D5v1Tb7GUMgWtsdX+8/RTl9hKM6Bn/O6RlaegFKuWn6efcipRezdkABJLkSloi7Wjj5xLTIUN6dUR"
        "ibnWKShHEkNKwQIAdGUDeiRBE8zAkNoiaTekMwEhitzwlUZKAqSlmLoa0pJ13HpUG0ojSQPCGqmRIaXa"
        "V6KRWbznhGVmjOpDUVMAnbDTAJICKKlGyeJLIPRbco1a1JYp1ZCSYu9kCBX7qqaotRmS2QBMVGz7esH+"
        "FWqxpmoIO9BjsV4okn/UWhT1Jsm2rzSswI9JsKTCKYotskZNOhC2CddIkn/+eVrf//H48PHz+l2a1g+3"
        "t1frd+uvp5v1tDbRXr8rkTP9Nv3Hxa4zN8lzCZl6DlS4ht76IXA+9CZVeZ7phdiVkmOTMoVOsfVl67BP"
        "vUWmbLsrUdWb+JGU3GLHmfSC0zOEIieeQs+xPJ0JF7RJMflu5hJJyM+660AyBtcWmXkgPfs1KLWOfjpj"
        "x3PUZfBE6AYH6k04ZjZgSAhm3OoUpMciPpvuY4vGnmykkiOnYohW+6rUqNztK1YypEUp3cZuZEMVjpQg"
        "RSVyt1UViSm7jNRMA6E2JHZpYpLXY9Yyeim2xzkWl6JCsWm2Ha3deymxQWh6ia335WCU7Ctt1iZrLGOP"
        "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"
        "cf9wd/tlqY37w+nu/vL2Zv2u/PYv"
    )


if __name__ == "__main__":
    app.run()
