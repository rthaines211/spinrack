#!/bin/bash
# Usage: measure_launch.sh <LCS.app> [runs, default 5]
# How long LCS takes from its process starting to a window that can be used, from a cold start
# (the disk cache emptied first, which asks for sudo) and a warm one. LCS writes the times
# itself (macos/Runner/LaunchClock.swift); this opens it, reads them and quits it.
# For a test copy with its own bundle id, already set up (CLAUDE.md, "Dev/test runs").
set -euo pipefail
APP="$(cd "${1:?usage: measure_launch.sh <LCS.app> [runs]}" && pwd)"
RUNS="${2:-5}"
ID="$(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist")"
if [ "$ID" = com.ryanhaines.spinrack ] && [ -z "${CI:-}" ]; then
	echo "error: that's the real LCS. Measure a test copy with its own bundle id." >&2
	exit 1
fi
LOG="$HOME/Library/Application Support/SpinRack/helper.log"

lines() { grep -c 'opened: ' "$LOG" 2>/dev/null || true; }
quit() {
	# By Apple event: LCS asks no question then. macOS may ask once whether Terminal may do that.
	pgrep -qf "$APP/Contents/MacOS/" || return 0
	osascript -e "tell application \"$APP\" to quit" >/dev/null
	for _ in $(seq 60); do pgrep -qf "$APP/Contents/MacOS/" || return 0; sleep 0.25; done
	echo "error: LCS didn't quit" >&2; exit 1
}
once() {
	local before; before="$(lines)"
	open -n "$APP"
	for _ in $(seq 120); do [ "$(lines)" != "$before" ] && break; sleep 0.25; done
	[ "$(lines)" != "$before" ] || { echo "error: LCS said nothing in 30 seconds" >&2; exit 1; }
	echo "$1: $(grep 'opened: ' "$LOG" | tail -1 | sed 's/.*opened: //')"
	sleep 1; quit
}
quit
for _ in $(seq "$RUNS"); do sync; sudo purge; once cold; done
once "(not counted)" >/dev/null
for _ in $(seq "$RUNS"); do once warm; done
