import { useAtomSet, useAtomValue } from "@effect/atom-react";
import { AsyncResult } from "effect/reactivity";
import * as React from "react";
import * as ReactDOM from "react-dom";
import * as Outputs from "@moku/outputs";
import type { ViewProps } from "@moku/plugin";
import { empty } from "../empty.ts";
import * as Model from "../notebook/model.ts";
import * as Theme from "../notebook/appearance/theme.ts";
import { useDraftNavigationGuard } from "../notebook/useDraftNavigationGuard.ts";
import { EmbedCard } from "./EmbedCard.tsx";
import { type Card, Controller, type SaveState } from "./controller.ts";

/** The Drawing view: one board per notebook, stored in the notebook itself. */
export function DrawingView({ notebook }: ViewProps) {
  const model = useAtomValue(Model.forNotebook(notebook));
  const appearance = useAtomValue(Theme.appearance);
  React.useEffect(() => {
    Outputs.setTheme(appearance);
  }, [appearance]);
  return (
    <div className="sketcher-view" data-theme={appearance}>
      {AsyncResult.isSuccess(model) ? (
        <Board notebook={notebook} model={model.value} appearance={appearance} />
      ) : (
        <p className="sketcher-message" role="status">
          {AsyncResult.isFailure(model)
            ? "Could not open notebook."
            : "Opening notebook…"}
        </p>
      )}
    </div>
  );
}

function Board({
  notebook,
  model,
  appearance,
}: Pick<ViewProps, "notebook"> & {
  model: Model.Interface;
  appearance: "light" | "dark";
}) {
  const draft = useAtomValue(model.document.state);
  const connection = useAtomValue(notebook.state);
  const state = AsyncResult.getOrElse(connection, () => empty);
  const selection = useAtomValue(model.outputs);
  const setPreference = useAtomSet(Theme.preference);

  const host = React.useRef<HTMLDivElement>(null);
  const [controller, setController] = React.useState<Controller | null>(null);
  const [cards, setCards] = React.useState<ReadonlyMap<string, Card>>(new Map());
  const [codeShown, setCodeShown] = React.useState<ReadonlySet<string>>(new Set());
  const [save, setSave] = React.useState<SaveState>({ kind: "saved" });
  const [problem, setProblem] = React.useState<string | null>(null);

  // The board opens once the document's source has arrived, and lives as long as the view.
  const ready = draft.document !== null;
  const initialAppearance = React.useRef(appearance);
  React.useEffect(() => {
    const el = host.current;
    if (!ready || !el) return;
    let active = true;
    let opened: Controller | null = null;
    void Controller.open({
      host: el,
      notebook,
      document: model.document,
      appearance: initialAppearance.current,
      callbacks: {
        cards: setCards,
        save: setSave,
        problem: setProblem,
        appearance: (a) => setPreference(a),
        open: (item) =>
          setCodeShown((shown) => {
            const next = new Set(shown);
            if (!next.delete(item.id)) next.add(item.id);
            return next;
          }),
      },
    }).then((c) => {
      if (!active) return c.destroy();
      opened = c;
      setController(c);
    });
    return () => {
      active = false;
      opened?.destroy();
      setController(null);
      setCards(new Map());
    };
  }, [ready, notebook, model.document, setPreference]);

  React.useEffect(() => {
    controller?.sketcher.setAppearance(appearance);
  }, [controller, appearance]);

  const unsaved =
    save.kind !== "saved" ||
    (!!state.document && state.document.etag !== state.document.saved_etag);
  useDraftNavigationGuard(model.document, unsaved);

  const cellsByName = new Map(
    [...(draft.document?.cells.values() ?? [])].map((c) => [c.name, c]),
  );
  const runtime = state.runtime?.status ?? "stopped";
  const error = save.kind === "error" ? save.message : problem;

  return (
    <>
      <div ref={host} className="sketcher-board" />
      {!controller && (
        <p className="sketcher-message" role="status">
          {ready ? "Opening the board…" : "Loading the notebook…"}
        </p>
      )}
      <div className="sketcher-status" role="status">
        <span
          className="sketcher-dot"
          data-state={runtime}
          title={`Runtime ${runtime}`}
        />
        <span>{runtime === "running" ? "Kernel ready" : `Kernel ${runtime}`}</span>
        <span className="sketcher-sep" />
        <span>
          {save.kind === "saving"
            ? "Saving…"
            : save.kind === "unsaved"
              ? "Unsaved changes"
              : save.kind === "saved"
                ? "Saved"
                : "Not saved"}
        </span>
        {controller && (
          <>
            <span className="sketcher-sep" />
            <button type="button" onClick={() => controller.runAll()}>
              Run all
            </button>
          </>
        )}
        <span className="sketcher-hint">Lasso (S) some drawing, then Ask (⌘K)</span>
      </div>
      {error && (
        <p className="sketcher-problem" role="alert">
          {error}
          <button
            type="button"
            aria-label="Dismiss"
            onClick={() =>
              save.kind === "error" ? setSave({ kind: "unsaved" }) : setProblem(null)
            }
          >
            ×
          </button>
        </p>
      )}
      {controller &&
        [...cards.values()].map((card) => {
          const cell = cellsByName.get(card.ref);
          return ReactDOM.createPortal(
            <EmbedCard
              cellId={cell?.id ?? null}
              name={card.ref}
              code={cell?.code ?? null}
              showCode={codeShown.has(card.id)}
              state={state}
              selection={selection}
              onFix={(message) => controller.fix(card.id, message)}
              onRecreate={() => controller.recreate(card.id)}
              onRemove={() => controller.remove(card.id)}
            />,
            card.el,
            card.id,
          );
        })}
    </>
  );
}
