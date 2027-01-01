#!/bin/bash
# Usage: make-dmg.sh <LCS.app> <out.dmg>
# Packs LCS in its disk image: a window with an arrow from LCS to Applications
# (macos/dmg, drawn by tools/make_dmg_window.py). Signs nothing. Needs no Finder, so it
# works the same with nobody at the Mac.
set -euo pipefail
APP="${1:?usage: make-dmg.sh <app> <out.dmg>}"
DMG="${2:?usage: make-dmg.sh <app> <out.dmg>}"
LOOK="$(cd "$(dirname "$0")/../dmg" && pwd)"
IN="$(mktemp -d)"; trap 'rm -rf "$IN"' EXIT
ditto "$APP" "$IN/LCS.app"
ln -s /Applications "$IN/Applications"
mkdir "$IN/.background"
cp "$LOOK/window.tiff" "$IN/.background/window.tiff"
cp "$LOOK/DS_Store" "$IN/.DS_Store"
# The name is how Finder finds the picture: keep LCS.
hdiutil create -volname LCS -srcfolder "$IN" -fs HFS+ -format UDZO -ov "$DMG"
