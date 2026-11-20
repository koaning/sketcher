#!/usr/bin/env bash
# Builds Sketcher and wraps it into build/Sketcher.app.
# Usage: scripts/build-app.sh [debug|release]   (default: release)
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
APP="build/Sketcher.app"

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

if [[ ! -f Resources/AppIcon.icns ]]; then
  swift scripts/make-icon.swift Resources/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Sketcher" "$APP/Contents/MacOS/Sketcher"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Math fonts for the LaTeX layer (see Vendor/SwiftMath/README.md for why they live here).
cp -R Vendor/SwiftMath/Sources/SwiftMath/mathFonts.bundle "$APP/Contents/Resources/"

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"
