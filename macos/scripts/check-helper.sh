#!/bin/sh
# Usage: check-helper.sh <LCS.app>. Fails unless the bundled helper is for the
# same kinds of Mac as the app, no more and no fewer, validly signed, allowed to draw PDFs quickly and has the flags the app passes
# (-bookmark, -offline, -mcp, -unpack); an older helper exits on a flag it doesn't know.
set -u
H="${1:?usage: check-helper.sh <app>}/Contents/MacOS/LCS Server"
[ -x "$H" ] || { echo "FAIL: no helper at $H"; exit 1; }
A=$(lipo -archs "$H") || exit 1
NAME=$(plutil -extract CFBundleExecutable raw -o - "$1/Contents/Info.plist") || exit 1
WANT=$(lipo -archs "$1/Contents/MacOS/$NAME") || exit 1
sorted() { echo "$1" | tr ' ' '\n' | grep . | sort | tr '\n' ' '; }
[ "$(sorted "$A")" = "$(sorted "$WANT")" ] || { echo "FAIL: the server is for $A, the app for $WANT"; exit 1; }
codesign --verify --strict "$H" || { echo "FAIL: signature"; exit 1; }
codesign -d --entitlements - --xml "$H" 2>/dev/null | grep -q allow-unsigned-executable-memory ||
	{ echo "FAIL: no Helper.entitlements, so PDF pages would take 3 to 40 seconds"; exit 1; }
for F in -bookmark -offline -mcp -unpack; do
	"$H" -h 2>&1 | grep -Eq -e "^ *$F( |\$)" || { echo "FAIL: -h does not mention $F"; exit 1; }
done
# A server from before -version can't be asked.
if "$H" -h 2>&1 | grep -Eq -e "^ *-version( |\$)"; then
	V=$("$H" -version) || { echo "FAIL: -version"; exit 1; }
	W=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$1/Contents/Info.plist") || exit 1
	[ "$V" = "$W" ] || { echo "FAIL: the server says it is $V, the app is $W"; exit 1; }
fi
echo "PASS: $A, signed, -bookmark, -offline, -mcp, -unpack, version ${V:-not known}"
