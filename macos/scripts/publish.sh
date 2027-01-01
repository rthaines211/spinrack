#!/bin/bash
# Publishes what release.sh made: a GitHub release with LCS.dmg, the same file as
# LCS-update.dmg for installed copies, and appcast.xml. From then on anyone can download it and every installed LCS is offered it. Asks for the version first.
# rehearse.sh runs this same script against a made-up GitHub on this Mac.
set -euo pipefail
cd "$(dirname "$0")/../.."
. macos/scripts/github.sh
OUT=build/lcs-release
[ -f "$OUT/release.env" ] || { echo "Nothing to publish. Run make lcs-release first." >&2; exit 1; }
value() { sed -n "s/^$1=//p" "$OUT/release.env"; }
VERSION="$(value VERSION)" BUILD="$(value BUILD)" TAG="$(value TAG)" DMG_SHA256="$(value DMG_SHA256)" APPCAST_SHA256="$(value APPCAST_SHA256)"
[ "$(value MODE)" = make ] || [ -n "${LCS_REHEARSAL:-}" ] || { echo "This is a trial build. Run make lcs-release from main." >&2; exit 1; }
[ "$(sum "$OUT/LCS.dmg")" = "$DMG_SHA256" ] && [ "$(sum "$OUT/LCS-update.dmg")" = "$DMG_SHA256" ] && [ "$(sum "$OUT/appcast.xml")" = "$APPCAST_SHA256" ] ||
	{ echo "LCS.dmg, LCS-update.dmg or appcast.xml changed since it was made. Run make lcs-release again." >&2; exit 1; }
if gh api --hostname "${HUB%%/*}" "repos/$REPO/releases/tags/$TAG" >/dev/null 2>&1; then
	echo "$TAG is already published." >&2; exit 1
fi

if [ -z "${LCS_REHEARSAL:-}" ]; then
	echo "This publishes LCS $VERSION ($BUILD) at $HUB for anyone to download,"
	case "$(value REACH)" in
	urgent) echo "and offers it to every installed LCS as urgent: nobody can skip it. It can't be taken back from people who got it." ;;
	gradual) echo "and offers it to every installed LCS over 7 days. It can't be taken back from people who got it." ;;
	*) echo "and offers it to every installed LCS. It can't be taken back from people who got it." ;;
	esac
fi
printf 'Type the version to publish: '
read -r answer
[ "$answer" = "$VERSION" ] || { echo "Not published."; exit 1; }

# Kept on this Mac before anyone can have it: they are made once and can't be made again.
[ -n "${LCS_REHEARSAL:-}" ] || macos/scripts/debug-files.sh keep "$OUT/debug" "$VERSION ($BUILD)"

# gh uploads the files to a draft and publishes last, so the feed never names a missing file.
gh release create "$TAG" --repo "$HUB" --target "$(value APP_COMMIT)" --title "LCS $VERSION" \
	--notes-file "$OUT/notes.md" --latest "$OUT/LCS.dmg" "$OUT/LCS-update.dmg" "$OUT/appcast.xml"

LIVE="$(mktemp)"; trap 'rm -f "$LIVE"' EXIT
curl -fsSL -o "$LIVE" "$FEED" && [ "$(sum "$LIVE")" = "$APPCAST_SHA256" ] ||
	{ echo "Published, but $FEED doesn't answer with the new feed yet. Check it in a minute." >&2; exit 1; }
echo "Published. Installed copies find it on their next check."
