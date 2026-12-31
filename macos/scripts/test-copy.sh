#!/bin/bash
# A test copy of LCS that runs beside your own LCS and shares nothing with it: another name,
# bundle id, port, library, settings and keychain items (Runner/TestCopy.swift). It never
# starts at login, updates itself, moves itself or connects to Claude.
#
#   test-copy.sh open [comics folder]...   build this commit and open it
#   test-copy.sh remove                    quit it and delete every trace of it
#
# LCS_TEST_NAME ("LCS Dev Test") tells several copies apart, LCS_TEST_PORT (18090) is where
# it serves. GUTTER_SERVER_REF tries another server than the one in macos/server-version.
# Everything it builds is in ~/Library/Developer/LCSTestCopies, never in Applications.
# Only what is committed is built.
set -euo pipefail
cd "$(dirname "$0")/../.."
NAME="${LCS_TEST_NAME:-LCS Dev Test}" PORT="${LCS_TEST_PORT:-18090}"
[[ "$NAME" =~ ^LCS\ [A-Za-z0-9]+(\ [A-Za-z0-9]+)*$ ]] || { echo "LCS_TEST_NAME must be LCS and more words, letters and numbers only." >&2; exit 1; }
# The copy that the Mac mini's tests keep, with a key saved in it; it was made another way.
[ "$NAME" != "LCS Test" ] || { echo "\"LCS Test\" is another copy, which this script leaves alone. Choose another name." >&2; exit 1; }
[[ "$PORT" =~ ^[0-9]+$ ]] && [ "$PORT" -ge 1024 ] && [ "$PORT" -le 65535 ] && [ "$PORT" != 8081 ] ||
	{ echo "LCS_TEST_PORT must be from 1024 to 65535, and not 8081: that is the real LCS's." >&2; exit 1; }
[ "$(uname)" = Darwin ] || { echo "test-copy.sh needs a Mac." >&2; exit 1; }
SLUG="$(echo "${NAME#LCS }" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9')"
ID="com.ryanhaines.lcscopy.$SLUG" # nothing else has an id that starts like this
DIR="$HOME/Library/Developer/LCSTestCopies/$SLUG"
APP="$DIR/app/build/macos/Build/Products/Release/$NAME.app"
LIB="$HOME/Library"

running() { pgrep -f "^$APP/Contents/MacOS/" || true; }
quit() {
	[ -n "$(running)" ] || return 0
	osascript -e "tell application id \"$ID\" to quit" >/dev/null 2>&1 || true
	for _ in $(seq 20); do [ -n "$(running)" ] || return 0; sleep 0.5; done
	running | xargs kill 2>/dev/null || true
	sleep 2
	[ -z "$(running)" ] || { echo "$NAME doesn't stop. Quit it, then try again." >&2; exit 1; }
}
# Its keychain items by its own two services. A new build can't read those of the one before
# without a question that nobody sees, so they go at every build.
forget_keys() {
	local s
	for s in "$ID.server" "$ID"; do
		while security delete-generic-password -s "$s" >/dev/null 2>&1; do :; done
	done
}

case "${1:-}" in
open)
	shift
	for f in "$@"; do [ -d "$f" ] || { echo "No folder $f" >&2; exit 1; }; done
	# A name or a place written out anywhere else would be the real LCS's.
	if grep -nE 'com\.ryanhaines\.spinrack|appendingPathComponent\("SpinRack"\)|^<<<<<<< ' -r macos/Runner lib |
		grep -vE '^macos/Runner/(TestCopy\.swift|Configs/AppInfo\.xcconfig):|^lib/[^:]*:[0-9]+: *//'; then
		echo "The lines above would make a test copy use something of the real LCS. Use TestCopy there." >&2; exit 1
	fi
	[ -z "$(git status --porcelain)" ] || echo "Uncommitted changes are left out."
	quit
	HEAD="$(git rev-parse HEAD)"
	if [ -e "$DIR/app/.git" ]; then
		git -C "$DIR/app" checkout --quiet --force --detach "$HEAD"
	else
		mkdir -p "$DIR"
		git worktree prune
		git worktree add --quiet --detach "$DIR/app" "$HEAD"
	fi
	echo "$NAME" >"$DIR/test-copy"
	cat >"$DIR/app/macos/Runner/Configs/TestCopy.xcconfig" <<-EOF
		PRODUCT_NAME = $NAME
		PRODUCT_BUNDLE_IDENTIFIER = $ID
		LCS_TEST_COPY = $NAME
		LCS_TEST_PORT = $PORT
	EOF
	rm -rf "$APP"
	(cd "$DIR/app" && FLUTTER_XCODE_ARCHS="${LCS_ARCHS:-arm64}" flutter build macos --release \
		--dart-define="LCS_TEST_COPY=$NAME" --dart-define="LCS_TEST_ID=$ID")
	# What was built says itself what it is. Never open it otherwise.
	plist() { plutil -extract "$1" raw -o - "$APP/Contents/Info.plist" 2>/dev/null || true; }
	[ "$(plist CFBundleIdentifier)|$(plist LCSTestCopy)|$(plist LCSTestPort)" = "$ID|$NAME|$PORT" ] ||
		{ echo "This isn't the test copy it should be, so it isn't opened: $APP" >&2; exit 1; }
	macos/scripts/check-helper.sh "$APP"
	forget_keys
	open -g -a "$APP" "$@"
	echo "$NAME is open, on port $PORT. Your own LCS isn't touched."
	echo "Remove it with: ${LCS_TEST_NAME:+LCS_TEST_NAME=\"$NAME\" }macos/scripts/test-copy.sh remove"
	;;
remove)
	if [ -d "$DIR" ] && [ "$(cat "$DIR/test-copy" 2>/dev/null)" != "$NAME" ]; then
		echo "$DIR wasn't made by this script for $NAME. Nothing is deleted." >&2; exit 1
	fi
	quit
	forget_keys
	defaults delete "$ID" >/dev/null 2>&1 || true
	tccutil reset All "$ID" >/dev/null 2>&1 || true
	rm -rf "$LIB/Application Support/$NAME" "$LIB/Application Support/$ID" "$LIB/Caches/$ID" \
		"$LIB/HTTPStorages/$ID" "$LIB/HTTPStorages/$ID.binarycookies" "$LIB/WebKit/$ID" \
		"$LIB/Saved Application State/$ID.savedState" "$LIB/Preferences/$ID.plist"
	[ ! -e "$DIR/app" ] || git worktree remove --force "$DIR/app"
	rm -rf "$DIR"
	git worktree prune
	left="$(find "$LIB" -maxdepth 3 \( -name "*$ID*" -o -name "$NAME" \) 2>/dev/null || true)"
	[ -z "$left" ] || { echo "Still there:"; echo "$left"; exit 1; }
	echo "$NAME is gone. Your comics and your own LCS weren't touched."
	;;
*) echo "usage: test-copy.sh open [comics folder]... | remove" >&2; exit 2 ;;
esac
