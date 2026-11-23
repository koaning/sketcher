import * as Vitest from "vite-plus/test";
import {
  freshName,
  reconcile,
  staleCode,
} from "../../src/plugins/sketcher/reconcile.ts";
import { card, cells } from "./fixtures.ts";

Vitest.test("a new card creates and runs its cell", () => {
  const slider = card("slider");
  Vitest.expect(reconcile([], [slider], cells({}))).toEqual({
    ops: [{ kind: "create", name: "slider", code: "slider = 1" }],
    run: ["slider"],
    renames: [],
  });
});

Vitest.test("moving or resizing a card leaves the notebook alone", () => {
  const before = card("slider");
  const after = { ...before, origin: { x: 50, y: 50 }, scale: 2 };
  const plan = reconcile([before], [after], cells({ slider: "slider = 1" }));
  Vitest.expect(plan).toEqual({ ops: [], run: [], renames: [] });
});

Vitest.test(
  "a refine (new ask) rewrites and reruns the cell; undoing it does too",
  () => {
    const before = card("plot", "plot = 1", "a1");
    const after = { ...before, data: { code: "plot = 2", askId: "a2" } };
    const forward = reconcile([before], [after], cells({ plot: "plot = 1" }));
    Vitest.expect(forward.ops).toEqual([
      { kind: "update", name: "plot", code: "plot = 2" },
    ]);
    Vitest.expect(forward.run).toEqual(["plot"]);
    const back = reconcile([after], [before], cells({ plot: "plot = 2" }));
    Vitest.expect(back.ops).toEqual([
      { kind: "update", name: "plot", code: "plot = 1" },
    ]);
  },
);

Vitest.test("removing the last card for a cell deletes it; undo brings it back", () => {
  const slider = card("slider");
  Vitest.expect(reconcile([slider], [], cells({ slider: "slider = 1" })).ops).toEqual([
    { kind: "delete", name: "slider" },
  ]);
  Vitest.expect(reconcile([], [slider], cells({})).ops).toEqual([
    { kind: "create", name: "slider", code: "slider = 1" },
  ]);
});

Vitest.test("a pasted copy gets a cell of its own", () => {
  const original = card("slider");
  const copy = { ...card("slider"), id: "COPY" };
  const plan = reconcile([original], [original, copy], cells({ slider: "slider = 1" }));
  Vitest.expect(plan.renames).toEqual([{ id: "COPY", ref: "slider_2" }]);
  Vitest.expect(plan.ops).toEqual([
    { kind: "create", name: "slider_2", code: "slider = 1" },
  ]);
  // Once renamed, nothing more happens, and the original's cell stays.
  const renamed = { ...copy, ref: "slider_2" };
  const after = reconcile(
    [original, copy],
    [original, renamed],
    cells({ slider: "slider = 1", slider_2: "slider = 1" }),
  );
  Vitest.expect(after.ops).toEqual([]);
});

Vitest.test(
  "a cell deleted elsewhere is not recreated behind the person's back",
  () => {
    const slider = card("slider");
    const moved = { ...slider, origin: { x: 9, y: 9 } };
    Vitest.expect(reconcile([slider], [moved], cells({})).ops).toEqual([]);
  },
);

Vitest.test("edits made in other views flow back into the cards", () => {
  const slider = card("slider", "slider = 1");
  Vitest.expect(staleCode([slider], cells({ slider: "slider = 2" }))).toEqual([
    { id: slider.id, code: "slider = 2" },
  ]);
  Vitest.expect(staleCode([slider], cells({ slider: "slider = 1" }))).toEqual([]);
  Vitest.expect(staleCode([slider], cells({ slider: null }))).toEqual([]);
});

Vitest.test("fresh names count up", () => {
  const taken = new Set(["plot", "plot_2"]);
  Vitest.expect(freshName("plot", (n) => taken.has(n))).toBe("plot_3");
  Vitest.expect(freshName("chart", (n) => taken.has(n))).toBe("chart");
});
