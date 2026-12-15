#!/usr/bin/env bash
#
# Package QuickCast into a distributable DMG. Requires a built app bundle
# (run Scripts/build.sh first) and a writable /Applications symlink target.
#
# Usage:
#   Scripts/make-dmg.sh
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/QuickCast.app"
DMG="$ROOT/build/QuickCast.dmg"
STAGING="$ROOT/build/dmg-staging"

if [[ ! -d "$APP" ]]; then
    echo "error: QuickCast.app not found — run Scripts/build.sh first." >&2
    exit 1
fi

echo "==> Staging"
rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

echo "==> Creating DMG"
hdiutil create -volname "QuickCast" -srcfolder "$STAGING" -ov -format UDZO "$DMG"

rm -rf "$STAGING"
echo "==> Done: $DMG"
