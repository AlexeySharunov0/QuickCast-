#!/usr/bin/env bash
#
# Build and launch QuickCast from the assembled .app bundle.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT/Scripts/build.sh"
open "$ROOT/build/QuickCast.app"
