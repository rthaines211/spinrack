#!/bin/bash
# Makes the LCS download: builds, signs, has Apple notarize, packs LCS.dmg and writes the
# signed update feed. Publishes nothing (publish.sh does). Setup and steps:
# docs/lcs/shipping.md.
#
#   release.sh --check   only say what is missing
#   release.sh           make build/lcs-release/{LCS.dmg,LCS-update.dmg,appcast.xml,release.env}
#   release.sh --trial   the same from any branch, for trying out; publish.sh refuses it.
#                        Its feed says that LCS-update.dmg is where rehearse.sh serves it, or at
#                        LCS_DOWNLOAD_PREFIX. LCS_SKIP_TESTS=1 leaves the tests out.
#
# How it reaches people who have LCS already, beside any of these:
#   --urgent    a safety fix: LCS says so and can't skip it. Later releases stay urgent for who
#               still has an older LCS, by themselves.
#   --gradual   offered to a seventh of them a day, so that a bad one reaches few: take-back.sh
#               stops it. "Check for Updates" and the download page have it at once.
#
# The tests run first: the server's, the app's and the Mac's own. One that fails stops it
# before anything is made.
#
# It never asks for an Apple password or a key: notarytool, codesign and Sparkle's tools
# read them from the keychain.
set -euo pipefail
cd "$(dirname "$0")/../.."
S=macos/scripts
OUT=build/lcs-release
REPO=rthaines211/spinrack
PROFILE="${NOTARY_PROFILE:-spinrack-notary}"
SPARKLE_BIN="${SPARKLE_BIN:-build/macos/SourcePackages/artifacts/sparkle/Sparkle/bin}"
SERVER_DIR="${GUTTER_SERVER_DIR:-$HOME/Projects/gutter-server}"
PATH="$PATH:/opt/homebrew/bin:/usr/local/go/bin:/usr/local/bin" # for go, last
# Apple silicon only while Flutter can't build both with Xcode 27 (CLAUDE.md, Build & Run).
ARCHS="${LCS_ARCHS:-arm64}"

MODE=make REACH=everyone
usage() { echo "usage: release.sh [--check | --trial] [--urgent | --gradual]" >&2; exit 2; }
for a in "$@"; do
	case "$a" in
	--check | --trial) [ "$MODE" = make ] || usage; MODE="$a" ;;
	--urgent | --gradual) [ "$REACH" = everyone ] || usage; REACH="${a#--}" ;;
	*) usage ;;
	esac
done
step() { echo; echo "== $*"; }

# --- What is missing, all of it at once ---------------------------------------------

problems=0
need() { problems=$((problems + 1)); echo "$problems. $1"; echo "   $2"; }
plist() { plutil -extract "$1" raw -o - macos/Runner/Info.plist 2>/dev/null || true; }

[ "$(uname)" = Darwin ] || { echo "release.sh needs a Mac." >&2; exit 1; }
VERSION="$(sed -n 's/^version: *\([0-9.]*\)+[0-9]*.*/\1/p' pubspec.yaml)"
BUILD="$(sed -n 's/^version: *[0-9.]*+\([0-9]*\).*/\1/p' pubspec.yaml)"
[ -n "$VERSION" ] && [ -n "$BUILD" ] || { echo "can't read the version in pubspec.yaml" >&2; exit 1; }
FEED="$(plist SUFeedURL)"
NOTES="docs/lcs/releases/$VERSION.md"
TAG="lcs-v$VERSION"

case "$REACH" in
urgent) echo "LCS $VERSION ($BUILD), urgent: nobody can skip it" ;;
gradual) echo "LCS $VERSION ($BUILD), offered to everyone over 7 days" ;;
*) echo "LCS $VERSION ($BUILD)" ;;
esac
git fetch --quiet origin main || need "Can't reach the app's repo." "Check: git fetch origin main"
git -C "$SERVER_DIR" fetch --quiet origin main || need "Can't reach the server's repo at $SERVER_DIR." "Check: git -C $SERVER_DIR fetch origin main"
[ -z "$(git status --porcelain)" ] || need "There are uncommitted changes." "See: git status"
[ "$MODE" = --trial ] || [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] ||
	need "This isn't the latest main." "A download is always made from main: git switch main && git pull"
COMMIT="$("$S/server-version.sh" 2>/dev/null)" || { COMMIT=""; need "macos/server-version names no server." "Run: $S/server-version.sh origin/main"; }
if [ -n "$COMMIT" ]; then
	if ! git -C "$SERVER_DIR" cat-file -e "$COMMIT^{commit}" 2>/dev/null; then
		need "Server $COMMIT isn't in $SERVER_DIR." "Check: git -C $SERVER_DIR fetch origin"
	elif [ "$MODE" != --trial ] && ! git -C "$SERVER_DIR" merge-base --is-ancestor "$COMMIT" origin/main; then
		need "Server $COMMIT isn't on the server's main." "Merge it there, or run: $S/server-version.sh origin/main"
	else
		newer="$(git -C "$SERVER_DIR" rev-list --count "$COMMIT..origin/main")"
		[ "$newer" = 0 ] || echo "The server's main has $newer newer commits than the server of this LCS. That's fine if you meant it."
	fi
	other="${GUTTER_SERVER_REF:+$(git -C "$SERVER_DIR" rev-parse --verify --quiet "$GUTTER_SERVER_REF^{commit}" || echo unknown)}"
	[ -z "$other" ] || [ "$other" = "$COMMIT" ] ||
		need "GUTTER_SERVER_REF asks for server $other, and macos/server-version says $COMMIT." "Run: unset GUTTER_SERVER_REF"
fi
if [ ! -s "$NOTES" ]; then
	need "No release notes for $VERSION." "Write $NOTES"
elif grep -q TODO "$NOTES"; then
	need "The release notes for $VERSION aren't finished." "Replace the TODO in $NOTES"
elif ! said="$("$S/check-promise.sh" --notes)"; then
	need "${said#FAIL: }." "The finished app is compared with it."
fi
# Asked now and not by publish.sh an hour later. GitHub answers with a draft of some notes only to
# someone who may publish, and makes nothing. A trial is never published.
if [ "$MODE" = --trial ]; then :
elif ! command -v gh >/dev/null; then
	need "GitHub's gh isn't installed, and make lcs-publish needs it." "brew install gh && gh auth login"
elif ! gh api --hostname github.com "repos/$REPO" >/dev/null 2>&1; then
	need "gh isn't signed in to GitHub (or GitHub can't be reached)." "gh auth login, or see: gh auth status"
elif ! gh api --hostname github.com -X POST "repos/$REPO/releases/generate-notes" -f tag_name="$TAG" -f target_commitish=main >/dev/null 2>&1; then
	need "gh's GitHub account may not publish in $REPO." "gh auth status shows the account. Use the repo's owner: gh auth switch, or gh auth login"
fi
command -v go >/dev/null || need "Go isn't installed." "brew install go"

IDS="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"$/\1/p' | sort -u)"
ID="${LCS_SIGN_IDENTITY:-$IDS}"
if [ -z "$ID" ]; then
	need "No Developer ID certificate on this Mac." "Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application"
elif [ "$(wc -l <<<"$ID" | tr -d ' ')" != 1 ]; then
	need "More than one Developer ID certificate." "Set LCS_SIGN_IDENTITY to the one to use."
fi
xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 ||
	need "Apple's notary login isn't saved (or Apple can't be reached)." "xcrun notarytool store-credentials $PROFILE"

KEY="$(plist SUPublicEDKey)"
if [ ! -x "$SPARKLE_BIN/generate_keys" ]; then
	need "Sparkle's tools aren't here yet." "FLUTTER_XCODE_ARCHS=$ARCHS flutter build macos --release"
elif ! MINE="$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null)"; then
	need "No update key in this Mac's keychain." "$SPARKLE_BIN/generate_keys"
elif [ "$KEY" != "$MINE" ]; then
	need "SUPublicEDKey in macos/Runner/Info.plist isn't this Mac's update key." "It should be: $MINE"
fi

# Sparkle compares build numbers: the same or a lower one never reaches anyone.
LIVE="$(mktemp)"; trap 'rm -f "$LIVE"' EXIT
case "$(curl -sSL -o "$LIVE" -w '%{http_code}' "$FEED" || true)" in
200)
	last="$(sed -n 's/.*<sparkle:version>\([0-9]*\)<.*/\1/p' "$LIVE" | sort -n | tail -1)"
	[ -n "$last" ] && [ "$BUILD" -gt "$last" ] ||
		need "Build $BUILD isn't newer than the published one (${last:-unreadable})." "Raise the number after + in pubspec.yaml." ;;
404) echo "Nothing is published yet: this is the first LCS." ;;
*) need "Can't read the published feed." "$FEED" ;;
esac

# The last urgent build: who has an older one still needs the fix, whatever came after it.
# "" is for an urgent one now, which is urgent for all.
URGENT=none
if grep -q '<sparkle:criticalUpdate' "$LIVE"; then
	URGENT="$(sed -n 's/.*<sparkle:criticalUpdate[^>]*sparkle:version="\([0-9]*\)".*/\1/p' "$LIVE" | head -1)"
	URGENT="${URGENT:-$last}"
fi
[ "$REACH" != urgent ] || URGENT=""
[ "${URGENT:-none}" = none ] || echo "For LCS before build $URGENT this is urgent, as that one was."

# Other tools can be fine, but never by accident.
TOOLS="$(mktemp -d)"; trap 'rm -rf "$LIVE" "$TOOLS"' EXIT
[ -z "$COMMIT" ] || git -C "$SERVER_DIR" show "$COMMIT:go.mod" >"$TOOLS/go.mod" 2>/dev/null || rm -f "$TOOLS/go.mod"
# Go fetches the version in the file by itself: with whatever is installed, a server that the
# tests never saw, maybe with known holes, would go out.
GO="$(sed -n 's/^Go //p' macos/tool-versions)"
export GOTOOLCHAIN="go$GO"
asks="$(sed -n 's/^go //p' "$TOOLS/go.mod" 2>/dev/null || true)"
[ "$(printf '%s\n' "$GO" "$asks" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$GO" ] ||
	need "The server needs Go $asks, and macos/tool-versions says $GO." "Change it there."
MADE_WITH="$("$S/tool-versions.sh" "$TOOLS")"
while read -r tool version; do
	want="$(sed -n "s/^$tool //p" macos/tool-versions)"
	[ "$version" = "$want" ] || echo "Note: this Mac has $tool $version, and macos/tool-versions says $want. Use that one, or change the file if you meant it."
done <<<"$MADE_WITH"

if [ "$problems" -gt 0 ]; then echo; echo "Not ready: $problems to fix."; exit 1; fi
echo "Ready. Server $COMMIT, signed by \"$ID\"."
[ "$MODE" != --check ] || exit 0
PREFIX="https://github.com/$REPO/releases/download/$TAG/"
[ "$MODE" != --trial ] || PREFIX="${LCS_DOWNLOAD_PREFIX:-http://127.0.0.1:8765/$REPO/releases/download/$TAG/}"

# --- Test ----------------------------------------------------------------------------

rm -rf "$OUT" # whatever comes now, nothing old can be published
T=build/lcs-tests
rm -rf "$T/server"; mkdir -p "$T/server"
git -C "$SERVER_DIR" archive "$COMMIT" | tar -x -C "$T/server"
if [ "$MODE" = --trial ] && [ "${LCS_SKIP_TESTS:-}" = 1 ]; then
	step "Not testing (LCS_SKIP_TESTS)"
else
	broken() { echo "$1 Nothing was made." >&2; exit 1; }
	step "Testing the server"
	(cd "$T/server" && go vet . && go test ./...) || broken "The server's tests failed."
	step "Testing the app"
	{ flutter analyze --no-fatal-infos && flutter test; } || broken "The app's tests failed."
	step "Testing the Mac's own part"
	flutter build macos --config-only --debug
	GUTTER_SERVER_DIR="$SERVER_DIR" GUTTER_SERVER_REF="$COMMIT" \
		xcodebuild test -quiet -workspace macos/Runner.xcworkspace -scheme Runner \
		-destination 'platform=macOS,arch=arm64' -only-testing:RunnerTests -derivedDataPath "$T/mac" \
		ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- || broken "The Mac tests failed."
fi

# --- Build ---------------------------------------------------------------------------

step "Building"
# Only a real download offers itself in Finder for comic files: a trial would take them from
# the LCS someone uses.
RANK=Alternate; [ "$MODE" != --trial ] || RANK=None
GUTTER_SERVER_DIR="$SERVER_DIR" GUTTER_SERVER_REF="$COMMIT" FLUTTER_XCODE_ARCHS="$ARCHS" \
	FLUTTER_XCODE_LCS_COMIC_RANK="$RANK" \
	flutter build macos --release
[ -z "$(git status --porcelain)" ] || { git status --short; echo "The build changed files in the repo. Commit them and start again." >&2; exit 1; }

inside="$(go version "build/macos/Build/Products/Release/LCS.app/Contents/MacOS/LCS Server" | sed 's/.*go//')"
[ "$inside" = "$GO" ] || { echo "The server was built with Go ${inside:-unknown}, not $GO as macos/tool-versions says." >&2; exit 1; }

step "Signing"
mkdir -p "$OUT/work" "$OUT/feed"
APP="$OUT/work/LCS.app"
ditto build/macos/Build/Products/Release/LCS.app "$APP"
xattr -cr "$APP"
[ "$(plutil -extract CFBundleDocumentTypes.1.LSHandlerRank raw -o - "$APP/Contents/Info.plist")" = "$RANK" ] ||
	{ echo "The app should offer itself for comic files as $RANK." >&2; exit 1; }
"$S/sign-app.sh" "$APP" "$ID"
"$S/check-release.sh" "$APP" "$COMMIT"

# Before Apple gets anything: without them nobody can read a crash of this LCS later.
step "Gathering its debugging files"
"$S/debug-files.sh" gather "$APP" build/macos/Build/Products/Release "$OUT/debug"

step "Opening every kind of comic with the finished server"
"$T/server/scripts/check-server.sh" "$APP"

# --- Notarize ------------------------------------------------------------------------

# notarytool can exit 0 for a refused upload, so read the status.
notarize() {
	local reply="$OUT/work/notary-$2.json" status id
	xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format json >"$reply" || true
	status="$(plutil -extract status raw -o - "$reply" 2>/dev/null || true)"
	if [ "$status" != Accepted ]; then
		id="$(plutil -extract id raw -o - "$reply" 2>/dev/null || true)"
		echo "Apple didn't accept $1: ${status:-no answer}" >&2
		[ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2 || true
		exit 1
	fi
}

# The app gets its own ticket, so it opens offline once it's out of the disk image.
step "Notarizing the app (Apple takes a few minutes)"
ditto -c -k --keepParent "$APP" "$OUT/work/LCS.zip"
notarize "$OUT/work/LCS.zip" app
xcrun stapler staple "$APP"

step "Packing and notarizing LCS.dmg"
DMG="$OUT/work/LCS.dmg"
"$S/make-dmg.sh" "$APP" "$DMG"
codesign --force --sign "$ID" --timestamp "$DMG"
notarize "$DMG" dmg
xcrun stapler staple "$DMG"

step "Asking macOS whether it would open them"
spctl --assess --type execute -vv "$APP" 2>&1 | tee "$OUT/work/spctl-app.txt"
grep -q 'source=Notarized Developer ID' "$OUT/work/spctl-app.txt" || { echo "macOS would refuse LCS.app" >&2; exit 1; }
spctl --assess --type open --context context:primary-signature -vv "$DMG" 2>&1 | tee "$OUT/work/spctl-dmg.txt"
grep -q 'source=Notarized Developer ID' "$OUT/work/spctl-dmg.txt" || { echo "macOS would refuse LCS.dmg" >&2; exit 1; }

# --- Update feed ---------------------------------------------------------------------

# One release in the feed: every copy updates straight to the newest. Updates have a name of
# their own, LCS-update.dmg, for the same file: GitHub counts each name by itself, so LCS.dmg's
# count is of people who download it.
step "Writing the signed update feed (allow it to use the key if macOS asks)"
cp "$DMG" "$OUT/feed/LCS-update.dmg"
cp "$NOTES" "$OUT/feed/LCS-update.md"
marks=()
[ "$URGENT" = none ] || marks+=(--critical-update-version "$URGENT")
[ "$REACH" != gradual ] || marks+=(--phased-rollout-interval 86400) # seconds, and there are 7 groups
"$SPARKLE_BIN/generate_appcast" ${marks[@]+"${marks[@]}"} --maximum-deltas 0 --embed-release-notes \
	--download-url-prefix "$PREFIX" \
	--link "https://github.com/$REPO/releases/tag/$TAG" \
	-o "$OUT/feed/appcast.xml" "$OUT/feed"
for want in 'sparkle:edSignature="' "<sparkle:version>$BUILD<" "${PREFIX}LCS-update.dmg\""; do
	grep -qF "$want" "$OUT/feed/appcast.xml" || { echo "appcast.xml has no $want" >&2; exit 1; }
done
marked() { ! grep -qF "<sparkle:$1" "$OUT/feed/appcast.xml" || echo yes; }
[ "$(marked criticalUpdate)" = "$([ "$URGENT" = none ] || echo yes)" ] &&
	[ "$(marked phasedRolloutInterval)" = "$([ "$REACH" != gradual ] || echo yes)" ] ||
	{ echo "appcast.xml doesn't say how the update reaches people ($REACH)." >&2; exit 1; }

mv "$DMG" "$OUT/feed/LCS-update.dmg" "$OUT/feed/appcast.xml" "$OUT/"
DMG_SHA256="$(shasum -a 256 "$OUT/LCS.dmg" | cut -d' ' -f1)"
{
	cat "$NOTES"
	echo
	echo "For Macs with Apple silicon, macOS $(plutil -extract LSMinimumSystemVersion raw -o - "$APP/Contents/Info.plist") or later."
	echo
	cat <<EOF
## Check your download

You don't have to: macOS checks LCS itself before it opens. To be sure that you have exactly this file, paste this in Terminal:

\`\`\`sh
shasum -a 256 ~/Downloads/LCS.dmg
\`\`\`

It must answer with this fingerprint (SHA-256). GitHub shows the same one beside **LCS.dmg** under Assets, below.

\`\`\`
$DMG_SHA256
\`\`\`

If it's another one, delete the file and download it again. LCS-update.dmg is the same file under a second name, for LCS's own updates.
EOF
	echo
	echo "Source: [LCS server](https://github.com/rthaines211/local-comic-server/tree/$COMMIT) (AGPL-3.0)," \
		"[Mac app](https://github.com/$REPO/tree/$(git rev-parse HEAD)) (PolyForm Noncommercial)." \
		"Made with $(paste -sd, - <<<"$MADE_WITH" | sed 's/,/, /g')."
} >"$OUT/notes.md"
cat >"$OUT/release.env" <<EOF
MODE=${MODE#--}
REACH=$REACH
VERSION=$VERSION
BUILD=$BUILD
TAG=$TAG
REPO=$REPO
FEED=$FEED
APP_COMMIT=$(git rev-parse HEAD)
SERVER_COMMIT=$COMMIT
DMG_SHA256=$DMG_SHA256
$(sed 's/ /=/' <<<"$MADE_WITH" | tr '[:lower:]' '[:upper:]')
APPCAST_SHA256=$(shasum -a 256 "$OUT/appcast.xml" | cut -d' ' -f1)
EOF
echo
echo "Made $OUT/LCS.dmg. Nothing is published."
echo "Next: make lcs-rehearse, then try it (docs/lcs/shipping.md, \"Try it\")."
[ "$MODE" = --trial ] || echo "Then make lcs-publish."
