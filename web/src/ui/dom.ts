export function h<K extends keyof HTMLElementTagNameMap>(
  tag: K, attrs: Record<string, string> = {}, children: (Node | string)[] = [],
): HTMLElementTagNameMap[K] {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (k === "class") el.className = v;
    else el.setAttribute(k, v);
  }
  el.append(...children);
  return el;
}

/** A toolbar button with an inline SVG icon. Doesn't take focus, so keys keep going to the canvas. */
export function iconButton(icon: string, title: string, onClick: () => void, extraClass = ""): HTMLButtonElement {
  const b = h("button", { class: `sk-button ${extraClass}`.trim(), title, "aria-label": title, type: "button" });
  b.innerHTML = icon;
  b.addEventListener("pointerdown", (e) => {
    e.preventDefault();
    e.stopPropagation();
  });
  b.addEventListener("click", (e) => {
    e.stopPropagation();
    onClick();
  });
  return b;
}

export const isMac = typeof navigator !== "undefined" && /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent);

/** Shortcut label, e.g. `⇧⌘E` on a Mac and `Ctrl+Shift+E` elsewhere. */
export function shortcut(key: string, { shift = false, mod = true } = {}): string {
  if (isMac) return `${shift ? "⇧" : ""}${mod ? "⌘" : ""}${key}`;
  return [mod ? "Ctrl" : "", shift ? "Shift" : "", key].filter(Boolean).join("+");
}
