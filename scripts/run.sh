#!/usr/bin/env bash
# Builds and launches Sketcher, replacing any copy that is already running.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh "${1:-release}"

# `open` only re-activates a running instance, which would keep showing the old build.
scripts/quit-sketcher.sh

open build/Sketcher.app
