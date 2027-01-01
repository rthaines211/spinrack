#!/bin/bash
# The debugging files of each LCS: with them, read_crash.py turns the addresses in a crash
# report into names of functions. Each build has its own, and they can't be made again.
# They name folders of this Mac, so they stay on it: never put them on GitHub.
#
#   debug-files.sh gather <LCS.app> <Xcode's Release folder> <folder>   (release.sh)
#   debug-files.sh keep <folder> "<version> (<build>)"                  (publish.sh)
#
# Kept in ~/Library/Developer/LCS Debug Files (or LCS_DEBUG_FILES), which Time Machine saves.
set -euo pipefail
KEPT="${LCS_DEBUG_FILES:-$HOME/Library/Developer/LCS Debug Files}"
ids() { dwarfdump --uuid "$1" | sed -n 's/^UUID: \([0-9A-F-]*\).*/\1/p' | sort; }

case "${1:-}" in
gather)
	APP="$2" BUILT="$3" TO="$4"
	rm -rf "$TO"; mkdir -p "$TO"
	find "$BUILT" -maxdepth 3 -name '*.dSYM' -not -path '*.app/*' -print0 |
		while IFS= read -r -d '' d; do ditto "$d" "$TO/$(basename "$d")"; done
	[ ! -f "$BUILT/LCS Server.names" ] || cp "$BUILT/LCS Server.names" "$TO/"
	# Files of another build would give wrong names, so each is held against the app.
	missing() { echo "No debugging file for $1 of this build ($2). Run: flutter clean, and start again." >&2; exit 1; }
	same() { [ -e "$TO/$2" ] && [ -n "$(ids "$TO/$2")" ] && [ "$(ids "$APP/Contents/$1")" = "$(ids "$TO/$2")" ] || missing "$1" "$2"; }
	same MacOS/LCS LCS.app.dSYM
	same "MacOS/LCS Server" "LCS Server.names"
	same Frameworks/App.framework/App App.framework.dSYM
	echo "$(ls "$TO" | wc -l | tr -d ' ') debugging files, for this very build." ;;
keep)
	FROM="$2" TO="$KEPT/$3"
	[ -n "$(ls "$FROM" 2>/dev/null)" ] || { echo "No debugging files in $FROM. Run make lcs-release again." >&2; exit 1; }
	mkdir -p "$KEPT"; chmod 700 "$KEPT"
	rm -rf "$TO.new"; ditto "$FROM" "$TO.new"
	rm -rf "$TO"; mv "$TO.new" "$TO" # publish.sh has asked that this version isn't out yet
	echo "Debugging files kept in $TO." ;;
*) sed -n '2,10p' "$0" >&2; exit 2 ;;
esac
