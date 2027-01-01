#!/bin/bash
# Usage: sign-app.sh <LCS.app> <identity>
# Signs every program in the app for download, inside out: hardened runtime, a secure
# timestamp, one identity. Not --deep: Sparkle's docs rule it out, and it would put the
# app's entitlements on code that shouldn't have them.
# https://sparkle-project.org/documentation/sandboxing/#code-signing
set -euo pipefail
APP="${1:?usage: sign-app.sh <app> <identity>}"
ID="${2:?usage: sign-app.sh <app> <identity>}"
RUNNER="$(cd "$(dirname "$0")/.." && pwd)/Runner"
F="$APP/Contents/Frameworks"

sign() { codesign --force --sign "$ID" --options runtime --timestamp "$@"; }

SP="$F/Sparkle.framework/Versions/B"
[ -d "$SP" ] || { echo "error: no Sparkle.framework in $APP" >&2; exit 1; }
sign "$SP/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SP/XPCServices/Downloader.xpc"
sign "$SP/Autoupdate"
sign "$SP/Updater.app"

for code in "$F"/*.dylib "$F"/*.framework; do
	[ -e "$code" ] || continue
	sign "$code"
done
# Finder's covers. macOS runs an extension only in a sandbox, so both carry that entitlement.
# It needs no provisioning profile and nothing in the Apple account.
for appex in "$APP"/Contents/PlugIns/*.appex; do
	sign --entitlements "$RUNNER/../Covers/Covers.entitlements" "$appex"
done
sign --identifier com.ryanhaines.spinrack.server --entitlements "$RUNNER/Helper.entitlements" "$APP/Contents/MacOS/LCS Server"
sign --entitlements "$RUNNER/Release.entitlements" "$APP"
