#!/usr/bin/env bash
# Builds and launches Sketcher, replacing any copy that is already running.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh "${1:-release}"

# `open` only re-activates a running instance, which would keep showing the old build.
if pgrep -x Sketcher >/dev/null; then
  echo "Quitting the running Sketcher…"
  osascript -e 'tell application id "com.koaning.sketcher" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 100); do
    pgrep -x Sketcher >/dev/null || break
    sleep 0.1
  done
  if pgrep -x Sketcher >/dev/null; then
    echo "Sketcher is still running (perhaps waiting on a save dialog). Quit it, then rerun." >&2
    exit 1
  fi
fi

open build/Sketcher.app
