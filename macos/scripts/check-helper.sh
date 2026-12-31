#!/bin/sh
# Usage: check-helper.sh <LCS.app>. Fails unless the bundled helper is
# universal, validly signed, allowed to draw PDFs quickly and has the flags the app passes
# (-bookmark, -offline, -mcp, -unpack); an older helper exits on a flag it doesn't know.
set -u
H="${1:?usage: check-helper.sh <app>}/Contents/MacOS/LCS Server"
[ -x "$H" ] || { echo "FAIL: no helper at $H"; exit 1; }
A=$(lipo -archs "$H") || exit 1
case "$A" in *arm64*) ;; *) echo "FAIL: no arm64 ($A)"; exit 1;; esac
case "$A" in *x86_64*) ;; *) echo "FAIL: no x86_64 ($A)"; exit 1;; esac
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
