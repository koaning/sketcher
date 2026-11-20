#!/usr/bin/env bash
# Builds and launches Sketcher.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh "${1:-release}"
open build/Sketcher.app
