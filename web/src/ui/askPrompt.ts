import type { Rect } from "../core/geometry";
import { h, isolate, placePopover, shortcut } from "./dom";

export interface AskPromptActions {
  submit(prompt: string): void;
  cancel(): void;
}

/** A popover asking what the selection should become (or how a selected item should change). */
export class AskPrompt {
  readonly el: HTMLDivElement;
  private readonly label: HTMLDivElement;
  private readonly text: HTMLTextAreaElement;
  /** A failed ask, offered again so it's easy to retry. Empty after one that worked. */
  private last = "";

  constructor(private readonly host: HTMLElement, private readonly actions: AskPromptActions) {
    this.label = h("div", { class: "sk-ask-label" });
    this.text = h("textarea", {
      class: "sk-editor-text sk-ask-text", rows: "2", spellcheck: "true", "aria-label": "Ask Claude",
      placeholder: "Describe it, or press ↩ to let Claude read the sketch",
    });
    const cancel = h("button", { type: "button", class: "sk-editor-button" }, ["Cancel"]);
    const send = h("button", { type: "button", class: "sk-editor-button sk-primary", title: "↩" }, ["Ask"]);
    cancel.addEventListener("click", () => this.actions.cancel());
    send.addEventListener("click", () => this.submit());
    this.el = h("div", { class: "sk-editor sk-ask sk-glass", hidden: "" }, [
      this.label,
      this.text,
      h("div", { class: "sk-editor-buttons" }, [
        h("span", { class: "sk-ask-hint" }, [`↩ to ask · ⇧↩ new line · ${shortcut("K")} opens this`]),
        cancel,
        send,
      ]),
    ]);
    this.el.addEventListener("keydown", (e) => {
      e.stopPropagation();
      if (e.key === "Escape") {
        e.preventDefault();
        this.actions.cancel();
      } else if (e.key === "Enter" && !e.shiftKey && !e.isComposing) {
        e.preventDefault();
        this.submit();
      }
    });
    isolate(this.el);
  }

  get isOpen(): boolean {
    return !this.el.hidden;
  }

  /** Shows the prompt next to `anchor` (view coordinates). `label` says what the answer will do. */
  open(label: string, anchor: Rect): void {
    this.label.textContent = label;
    this.text.value = this.last;
    this.el.hidden = false;
    this.position(anchor);
    this.text.focus({ preventScroll: true });
    this.text.select();
  }

  /** Offers `prompt` again the next time the prompt opens (after an ask failed). */
  remember(prompt: string): void {
    this.last = prompt;
  }

  /** Opens empty next time (after an ask worked). */
  forget(): void {
    this.last = "";
  }

  close(): void {
    this.el.hidden = true;
  }

  position(anchor: Rect): void {
    placePopover(this.el, anchor, this.host);
  }

  /** Sends what's typed. Nothing typed is fine: Claude works it out from the sketch. */
  private submit(): void {
    this.actions.submit(this.text.value.trim());
  }
}
