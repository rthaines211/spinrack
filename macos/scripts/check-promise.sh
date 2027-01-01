#!/bin/bash
# Usage: check-promise.sh <LCS.app>    fails unless the app is what its release notes promise
#        check-promise.sh --notes      fails when the notes don't say for which Macs it is
# The version and build number come from pubspec.yaml, the kinds of Mac and the oldest macOS
# from docs/lcs/releases/<version>.md: "a Mac with Apple silicon … and macOS 13 or later".
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
bad=0
fail() { echo "FAIL: $*"; bad=1; }

VERSION="$(sed -n 's/^version: *\([0-9.]*\)+.*/\1/p' "$ROOT/pubspec.yaml")"
BUILD="$(sed -n 's/^version: *[0-9.]*+\([0-9]*\).*/\1/p' "$ROOT/pubspec.yaml")"
NOTES="docs/lcs/releases/$VERSION.md"
MACOS="$(sed -nE 's/.*macOS ([0-9]+(\.[0-9]+)*) or later.*/\1/p' "$ROOT/$NOTES" | head -1)"
CHIPS=""
grep -q 'Apple silicon' "$ROOT/$NOTES" && CHIPS="arm64"
grep -qE '(Intel (and|or) Apple silicon|Apple silicon (and|or) Intel)' "$ROOT/$NOTES" && CHIPS="arm64 x86_64"
[ -n "$MACOS" ] && [ -n "$CHIPS" ] ||
	{ echo "FAIL: $NOTES doesn't say for which Macs it is, like \"a Mac with Apple silicon and macOS 13 or later\""; exit 1; }
[ "${1:?usage: check-promise.sh <app> | --notes}" != --notes ] || exit 0

APP="$1"
plist() { plutil -extract "$1" raw -o - "$APP/Contents/Info.plist" 2>/dev/null || true; }
short() { sed -E 's/(\.0)+$//' <<<"$1"; } # 13.0 is 13
newer() { [ "$(short "$1")" != "$(short "$2")" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$1" ]; }

[ "$(plist CFBundleShortVersionString)" = "$VERSION" ] || fail "the app is version $(plist CFBundleShortVersionString), not $VERSION"
[ "$(plist CFBundleVersion)" = "$BUILD" ] || fail "the app is build $(plist CFBundleVersion), not $BUILD"
oldest="$(plist LSMinimumSystemVersion)"
[ "$(short "$oldest")" = "$(short "$MACOS")" ] || fail "the app asks for macOS ${oldest:-nothing}, its notes promise macOS $MACOS"

# What Info.plist says is only words: each program also carries its own.
for p in "MacOS/$(plist CFBundleExecutable)" "MacOS/LCS Server"; do
	has="$(lipo -archs "$APP/Contents/$p" | tr ' ' '\n' | grep . | sort | xargs)"
	[ "$has" = "$CHIPS" ] || fail "$p is for ${has:-no Mac}, its notes promise $CHIPS"
	# "minos", or "version" in the older kind; the "version" under a tool is another thing.
	needs="$(vtool -show-build "$APP/Contents/$p" | awk '$1 == "cmd" { old = $2 ~ /VERSION_MIN/ } $1 == "minos" || (old && $1 == "version") { print $2 }')"
	[ -n "$needs" ] || fail "$p doesn't say which macOS it needs"
	for v in $needs; do
		! newer "$v" "$MACOS" || fail "$p needs macOS $v, its notes promise macOS $MACOS"
	done
done
[ "$bad" = 0 ] || exit 1
echo "PASS: LCS $VERSION ($BUILD) for $CHIPS, macOS $MACOS or later, as its notes say"
