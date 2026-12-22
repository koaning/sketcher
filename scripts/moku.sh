#!/bin/sh
# The Drawing notebook, in one command:
#
#   scripts/moku.sh
#
# The first run fetches moku (https://github.com/marimo-team/moku) into .moku/ (gitignored) at
# the commit this was tested with, and sets it up (a few minutes). Every run installs the Drawing
# view, starts moku and opens your browser. Edits under moku/ and web/ show up as you save.
#
# Also:
#   scripts/moku.sh test     run moku's tests and checks with the view installed
#   scripts/moku.sh unlink   take the view out of the moku checkout again
#
# To use a moku checkout of your own instead of .moku/, set MOKU_DIR.
set -eu
cd "$(dirname "$0")/.."
REPO=$(pwd)
MOKU_REPO=https://github.com/marimo-team/moku.git
MOKU_REV=afb9308ace25e425427341cd04266d035ee1636e
CMD=${1:-dev}
MOKU=${MOKU_DIR:-$REPO/.moku}
# Everything runs on Python 3.14: moku's setup, the marimo server, and (through drawing.py's
# requires-python) the notebook's kernel, so wheels cached for one fit the others.
export UV_PYTHON=3.14

need() {
  command -v "$1" >/dev/null 2>&1 && return
  echo "This needs $1. $2" >&2
  exit 1
}

prepare() {
  need git "Install Xcode's command line tools: xcode-select --install"
  need bun "Install it with: curl -fsSL https://bun.sh/install | bash"
  need uv "Install it with: curl -LsSf https://astral.sh/uv/install.sh | sh"
  need npm "Install Node.js from https://nodejs.org"
  need pnpm "moku builds marimo's frontend with it. Install it with: npm install -g pnpm"
  command -v claude >/dev/null 2>&1 || echo "Note: Ask needs Claude Code (https://claude.com/claude-code), logged in." >&2

  if [ ! -d "$MOKU/.git" ]; then
    echo "Fetching moku into ${MOKU}…"
    mkdir -p "$MOKU"
    git -C "$MOKU" init -q
    git -C "$MOKU" remote add origin "$MOKU_REPO"
    git -C "$MOKU" fetch -q --depth 1 origin "$MOKU_REV"
    git -C "$MOKU" checkout -q FETCH_HEAD
  fi
  [ -d "$REPO/web/node_modules" ] || (cd "$REPO/web" && npm ci)
  if [ ! -d "$MOKU/vendor/client" ]; then
    echo "Setting up moku (first time only, a few minutes)…"
    (cd "$MOKU" && bun setup)
  fi
  # moku runs its marimo server and the notebooks offline: make sure uv's cache has what the
  # server needs (the marimo checkout moku prepared, with its lsp extra) and the demo's packages.
  MARIMO=$(cd "$MOKU" && bun -e 'import { checkout } from "./scripts/marimo.ts"; console.log(checkout)')
  WITH=""
  for p in $(bun "$REPO/moku/scripts/link.ts" packages "$MOKU"); do WITH="$WITH --with $p"; done
  # shellcheck disable=SC2086
  if ! ERR=$(uv run --no-project --with-editable "$MARIMO[lsp]" $WITH python -c "" 2>&1 >/dev/null); then
    echo "Note: couldn't cache moku's Python packages, so it may not start:" >&2
    printf '%s\n' "$ERR" | tail -n 3 >&2
  fi
}

open_url() {
  if command -v open >/dev/null 2>&1; then open "$1"
  elif command -v xdg-open >/dev/null 2>&1; then xdg-open "$1" >/dev/null 2>&1
  fi
}

case "$CMD" in
  dev)
    prepare
    bun "$REPO/moku/scripts/link.ts" watch "$MOKU" &
    WATCHER=$!
    trap 'kill $WATCHER 2>/dev/null' EXIT INT TERM
    sleep 1
    # Pass moku's output through, and open the browser at its first launch link.
    (cd "$MOKU" && bun dev) 2>&1 | {
      opened=""
      while IFS= read -r line; do
        printf '%s\n' "$line"
        case $line in
          *"#key="*)
            if [ -z "$opened" ]; then
              opened=1
              open_url "$(printf '%s' "$line" | grep -o 'http://[^ ]*#key=[0-9a-f]*')"
              printf '\n  Drawing is ready: in the browser, click the ↗ next to drawing.py and pick Drawing. Ctrl+C stops it.\n\n'
            fi
            ;;
        esac
      done
    }
    ;;
  test)
    prepare
    bun "$REPO/moku/scripts/link.ts" link "$MOKU"
    (cd "$MOKU" && bun run test && bun run check)
    ;;
  link)
    prepare
    bun "$REPO/moku/scripts/link.ts" link "$MOKU"
    ;;
  unlink)
    bun "$REPO/moku/scripts/link.ts" unlink "$MOKU"
    ;;
  *)
    sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
