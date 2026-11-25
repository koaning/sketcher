#!/usr/bin/env bash
# Builds a release Sketcher.app, installs it into /Applications (or $APPS_DIR) and launches it,
# so it shows up in Launchpad, Spotlight and Finder like any other app.
set -euo pipefail
cd "$(dirname "$0")/.."

DEST="${APPS_DIR:-/Applications}/Sketcher.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

scripts/build-app.sh release
# Never replace a bundle that is still running.
scripts/quit-sketcher.sh "$DEST"

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
ditto build/Sketcher.app "$DEST"

# Tell Launch Services about the installed copy (Spotlight, Launchpad, .sketcher file association).
"$LSREGISTER" -f "$DEST"

echo "Installed $DEST"
open "$DEST"
