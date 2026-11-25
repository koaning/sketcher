#!/usr/bin/env bash
# Quits a running Sketcher and waits for it to exit, so a new build can replace it.
# Usage: scripts/quit-sketcher.sh [path/to/Sketcher.app]
#   With a path, only a Sketcher launched from that bundle is quit; copies elsewhere are left alone.
set -euo pipefail

if [[ $# -gt 0 ]]; then
  APP="$(cd "$1" 2>/dev/null && pwd)" || exit 0
  pids() { pgrep -f "^$APP/Contents/MacOS/Sketcher" || true; }
else
  pids() { pgrep -x Sketcher || true; }
fi

PIDS="$(pids)"
[[ -z "$PIDS" ]] && exit 0

echo "Quitting the running Sketcher…"
# A regular Quit (unsaved documents still get their prompt), aimed at the exact process,
# since every copy shares the bundle id and AppleScript can't tell them apart.
for pid in $PIDS; do
  osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).terminate" >/dev/null 2>&1 || true
done
for _ in $(seq 1 100); do
  [[ -z "$(pids)" ]] && exit 0
  sleep 0.1
done
echo "Sketcher is still running (perhaps waiting on a save dialog). Quit it, then rerun." >&2
exit 1
