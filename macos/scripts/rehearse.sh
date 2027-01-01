#!/bin/bash
# Rehearses publishing LCS, and taking it back, with the real scripts, the real gh and the
# files that release.sh really made, against a made-up GitHub on this Mac. Nothing is
# public and GitHub is never reached (github.sh). Run it after make lcs-trial or
# make lcs-release:
#
#   rehearse.sh            publish, check the downloads, take it back, check again
#   rehearse.sh --serve    publish and keep serving, to try an update in another Mac
#                          account (docs/lcs/shipping.md, "Try it"). Control-C ends it.
set -euo pipefail
cd "$(dirname "$0")/../.."
S=macos/scripts
MODE="${1:-all}"
case "$MODE" in all | --serve) ;; *) echo "usage: rehearse.sh [--serve]" >&2; exit 2 ;; esac
[ -f build/lcs-release/release.env ] || { echo "Nothing to rehearse with. Run make lcs-trial first." >&2; exit 1; }
PORT="${LCS_REHEARSAL_PORT:-8765}" # release.sh --trial puts this one in the update feed
export LCS_REHEARSAL="http://127.0.0.1:$PORT"
D=build/lcs-rehearsal
rm -rf "$D"; mkdir -p "$D/gh"
VERSION="$(sed -n 's/^VERSION=//p' build/lcs-release/release.env)"
TAG="lcs-v$VERSION"

python3 "$S/rehearsal_github.py" "$PORT" "$D/files" 2>"$D/server.log" &
HUB_PID=$!
trap 'kill $HUB_PID 2>/dev/null || true' EXIT
for _ in $(seq 50); do
	kill -0 $HUB_PID 2>/dev/null || { cat "$D/server.log" >&2; echo "Port $PORT is taken. Set LCS_REHEARSAL_PORT." >&2; exit 1; }
	curl -fsS --noproxy '*' -o /dev/null "$LCS_REHEARSAL/lcs" 2>/dev/null && break
	sleep 0.1
done
step() { echo; echo "== $*"; }

step "A made-up LCS 0.0.1 is already out"
(
	. "$S/github.sh" >/dev/null
	mkdir -p "$D/before"
	echo "a made-up LCS 0.0.1" >"$D/before/LCS.dmg"
	cat >"$D/before/appcast.xml" <<-EOF
		<item><sparkle:version>1</sparkle:version><enclosure url="$WEB/releases/download/lcs-v0.0.1/LCS.dmg" length="$(wc -c <"$D/before/LCS.dmg" | tr -d ' ')" sparkle:edSignature="made up"/></item>
	EOF
	gh release create lcs-v0.0.1 --repo "$HUB" --target main --title "LCS 0.0.1" --notes "Made up." \
		--latest "$D/before/LCS.dmg" "$D/before/appcast.xml"
)

step "Publishing LCS $VERSION"
"$S/publish.sh" <<<"$VERSION"
step "What people would get now"
python3 "$S/check_download.py" --rehearsal "$LCS_REHEARSAL" --expect "$TAG"

if [ "$MODE" = --serve ]; then
	echo
	echo "Serving it. The update feed: $LCS_REHEARSAL/rthaines211/spinrack/releases/latest/download/appcast.xml"
	echo "Press Control-C to stop."
	wait $HUB_PID
	exit
fi

step "Taking LCS $VERSION back"
export LCS_FIX_DIR="$PWD/$D"
FIX=""
undo() {
	kill $HUB_PID 2>/dev/null || true
	# The made-up fix goes again; a real one of the same name is somewhere else and stays.
	if [ -n "$FIX" ]; then git worktree remove --force "$D/$FIX" && git branch -q -D "$FIX"; fi
}
trap undo EXIT
"$S/take-back.sh" <<<"$VERSION"
FIX="$(cd "$D" && ls -d lcs-* 2>/dev/null || true)"
step "What people would get now"
python3 "$S/check_download.py" --rehearsal "$LCS_REHEARSAL" --expect lcs-v0.0.1

if grep -v -e '^[A-Z]* /' -e '^[A-Z]* http://\(api\.\)\{0,1\}github\.localhost/' -e "^[A-Z]* $LCS_REHEARSAL/" "$D/files/asked.txt"; then
	echo "Something asked for another address (above). It got no answer." >&2; exit 1
fi
echo
echo "The rehearsal went well. Nothing is published."
