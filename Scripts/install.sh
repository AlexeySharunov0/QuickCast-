#!/usr/bin/env bash
#
# Install QuickCast into /Applications and launch it.
#
# By default it reuses the already-built app bundle WITHOUT rebuilding, so the code
# signature stays stable and the Accessibility grant survives across launches.
# Pass --build to force a rebuild (rebuilding changes the signature and will require
# re-granting Accessibility once).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/QuickCast.app"

if [[ "${1:-}" == "--build" ]] || [[ ! -d "$APP" ]]; then
    "$ROOT/Scripts/build.sh"
fi

if [[ ! -d "$APP" ]]; then
    echo "error: QuickCast.app not found" >&2
    exit 1
fi

echo "==> Stopping any running instance"
pkill -f "QuickCast.app/Contents/MacOS/QuickCast" 2>/dev/null || true
sleep 1

echo "==> Installing to /Applications"
rm -rf "/Applications/QuickCast.app"
cp -R "$APP" "/Applications/QuickCast.app"

echo "==> Launching"
open "/Applications/QuickCast.app"
echo "==> Done — look for the ⌘ icon in the menu bar."
