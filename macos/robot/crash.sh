#!/bin/bash
# Crashes LCS and its server on purpose, and checks that macOS's reports can be read with the
# kept debugging files (read_crash.py). On GitHub's Macs only.
#
#   macos/robot/crash.sh <LCS.app> <folder of debug-files.sh gather>
set -euo pipefail
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "crash.sh crashes LCS. Only on GitHub's Macs." >&2; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$1" FILES="$2" REPORTS="$HOME/Library/Logs/DiagnosticReports"
TMP="$(mktemp -d)"
mkdir -p "$REPORTS"

crash() { # crash <signal> <name of the program> <what its report must name>
	rm -f "$REPORTS/$2"-*.ips
	kill "-$1" "$(pgrep -f "^$APP/Contents/MacOS/$2( |\$)" | head -1)"
	for _ in $(seq 60); do
		report="$(ls -t "$REPORTS/$2"-*.ips 2>/dev/null | head -1 || true)"
		[ -z "$report" ] || break
		sleep 1
	done
	[ -n "$report" ] || { echo "macOS wrote no report of $2." >&2; ls "$REPORTS" >&2; exit 1; }
	sleep 2
	python3 "$HERE/../scripts/read_crash.py" "$report" --files "$FILES" --all >"$TMP/read"
	head -40 "$TMP/read"
	grep -qE "$3" "$TMP/read" || { echo "$2's report doesn't name $3." >&2; exit 1; }
}

pkill -f "^$APP/Contents/MacOS/" || true
sleep 3
open "$APP"; sleep 15
crash SEGV LCS 'main \(in LCS\)'
pkill -f "^$APP/Contents/MacOS/" || true
sleep 2
# Go prints its own list and ends quietly, unless it is asked to crash like other programs.
printf 'port: 18239\ncomic_dirs: ["%s"]\ndb_path: "%s/gutter.db"\n' "$TMP" "$TMP" >"$TMP/config.yaml"
GUTTER_PASSWORD=robot GOTRACEBACK=crash "$APP/Contents/MacOS/LCS Server" -config "$TMP/config.yaml" >"$TMP/server.log" 2>&1 &
sleep 5
crash ABRT "LCS Server" 'runtime\.'
echo; echo "Both crashes can be read."
