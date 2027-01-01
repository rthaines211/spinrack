#!/bin/bash
# Crashes LCS and its server on purpose, and checks that macOS's reports can be read with the
# kept debugging files (read_crash.py). On GitHub's Macs only.
#
# The LCS of update.sh, in Applications in the home folder: it is there, and open, after it.
#
#   macos/robot/crash.sh <folder of debug-files.sh gather>
set -euo pipefail
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "crash.sh crashes LCS. Only on GitHub's Macs." >&2; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/LCS.app" FILES="$1" REPORTS="$HOME/Library/Logs/DiagnosticReports"
TMP="$(mktemp -d)"
mkdir -p "$REPORTS"

crash() { # crash <signal> <name of the program> <what its report must name> <its process>
	rm -f "$REPORTS/$2"-*.ips
	[ -n "$4" ] || { echo "$2 isn't running." >&2; ps -axo pid,command | grep "[L]CS" >&2; exit 1; }
	kill "-$1" "$4"
	for _ in $(seq 60); do
		report="$(ls -t "$REPORTS/$2"-*.ips 2>/dev/null | head -1 || true)"
		[ -z "$report" ] || break
		sleep 1
	done
	[ -n "$report" ] || { echo "macOS wrote no report of $2." >&2; ls "$REPORTS" >&2; exit 1; }
	sleep 2
	python3 "$HERE/../scripts/read_crash.py" "$report" --files "$FILES" --all >"$TMP/read" ||
		{ cat "$TMP/read"; exit 1; }
	head -40 "$TMP/read"
	grep -qE "$3" "$TMP/read" || { echo "$2's report doesn't name $3." >&2; exit 1; }
}

# To the end of the line: the server's name starts with LCS too.
lcs() { pgrep -f "^$APP/Contents/MacOS/LCS\$" | head -1 || true; }
[ -n "$(lcs)" ] || { open "$APP"; sleep 15; }
crash SEGV LCS '\(in LCS\)' "$(lcs)"
pkill -f "^$APP/Contents/MacOS/" || true
sleep 2
# Go prints its own list and ends quietly, unless it is asked to crash like other programs.
printf 'port: 18239\ncomic_dirs: ["%s"]\ndb_path: "%s/gutter.db"\n' "$TMP" "$TMP" >"$TMP/config.yaml"
GUTTER_PASSWORD=robot GOTRACEBACK=crash "$APP/Contents/MacOS/LCS Server" -config "$TMP/config.yaml" >"$TMP/server.log" 2>&1 &
server=$!
sleep 5
crash ABRT "LCS Server" 'runtime\.' "$server"
echo; echo "Both crashes can be read."
