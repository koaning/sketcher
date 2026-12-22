/**
 * The Sketcher board, from the Sketcher repo.
 *
 * `scripts/moku.sh link` points `<moku>/.cache/sketcher` at the Sketcher checkout, so this is
 * the one place the plugin reaches outside moku. Edits to the board's source hot-reload.
 *
 * @module
 */
export * from "../../../../../.cache/sketcher/web/src/index.ts";
