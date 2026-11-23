/**
 * Drawing: a notebook view where the board is the notebook.
 *
 * Draw, lasso what you drew, and Ask (⌘K) what it should be. Claude writes a cell, and its
 * live output takes the drawing's place on the board.
 *
 * @module
 */
import { Plugin } from "@moku/plugin";
import { DrawingView } from "./DrawingView.tsx";
import "./style.css";

// Open notebooks in Drawing unless someone picked another view in the launcher before.
try {
  if (localStorage.getItem("moku:open-with") === null) {
    localStorage.setItem("moku:open-with", "sketcher/board");
  }
} catch {
  // Without storage the launcher just starts with its own default.
}

export default Plugin.define({
  id: "sketcher",
  effect: (ctx) =>
    ctx.view.add({
      id: "board",
      title: "Drawing",
      render: DrawingView,
    }),
});
