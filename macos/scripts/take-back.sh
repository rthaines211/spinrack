#!/bin/bash
# Takes the newest LCS down when it turns out to be bad (docs/lcs/shipping.md, "Take a
# release back"):
#
#   1. makes the release before it the newest again, for downloads and for updates;
#   2. hides the bad one (a draft: only you see it, and nothing is deleted);
#   3. checks that a new download really gets the one before;
#   4. starts the fixed release: a new folder and branch with the next version in it.
#
#   take-back.sh --check   only say what it would do
#   take-back.sh           do it, after asking for the version
#
# It can't take LCS back from people who have it: Sparkle never goes back to an older
# version. They get the fixed one, which needs a higher build number. Step 4 sees to that.
set -euo pipefail
cd "$(dirname "$0")/../.."
. macos/scripts/github.sh
MODE="${1:-do}"
case "$MODE" in do | --check) ;; *) echo "usage: take-back.sh [--check]" >&2; exit 2 ;; esac
api() { gh api --hostname "${HUB%%/*}" "$@"; }

BAD="$(api "repos/$REPO/releases/latest" --jq .tag_name 2>/dev/null)" || { echo "There is no published LCS to take back." >&2; exit 1; }
[[ "$BAD" =~ ^lcs-v[0-9]+(\.[0-9]+)*$ ]] || { echo "The newest release is $BAD, which isn't LCS." >&2; exit 1; }
# Published ones with both files, by version; the one before the bad one.
GOOD="$(api "repos/$REPO/releases?per_page=100" --jq '.[] | select((.draft or .prerelease) | not)
	| select(([.assets[].name] | contains(["LCS.dmg"])) and ([.assets[].name] | contains(["appcast.xml"]))) | .tag_name' |
	grep -E '^lcs-v[0-9.]+$' | { cat; echo "$BAD"; } | sort -u -V | grep -Fx -B1 "$BAD" | head -1)"
[ "$GOOD" != "$BAD" ] || GOOD=""

# What the fixed one is called. Its build number must be higher than every one people have.
AT="$(api "repos/$REPO/releases/tags/$BAD" --jq .target_commitish)"
[ -n "${LCS_REHEARSAL:-}" ] || git fetch --quiet origin main "refs/tags/$BAD:refs/tags/$BAD"
git cat-file -e "$AT^{commit}" 2>/dev/null || AT="$BAD"
number() { sed -n 's/^version: *[0-9.]*+\([0-9]*\).*/\1/p'; }
B1="$(git show "$AT:pubspec.yaml" | number)"
B2="$(git show origin/main:pubspec.yaml | number)"
BUILD=$(((B1 > B2 ? B1 : B2) + 1))
V="${BAD#lcs-v}"
NEXT="${V%.*}.$((${V##*.} + 1))"

echo "The newest LCS is ${BAD#lcs-v}. This will:"
if [ -n "$GOOD" ]; then
	echo "1. Give new downloads and update checks LCS ${GOOD#lcs-v} again."
else
	echo "1. Stop all downloads: there is no LCS before this one. The website's download button"
	echo "   leads nowhere until the fixed one is out."
fi
echo "2. Hide ${BAD#lcs-v}. Nothing is deleted."
echo "3. Check what people get."
echo "4. Start LCS $NEXT ($BUILD), the fixed one, in a new folder. Nothing in this one changes."
echo "People who already have ${BAD#lcs-v} keep it until $NEXT is out."
# Asked now, so that it doesn't stop halfway.
git var GIT_COMMITTER_IDENT >/dev/null || { echo "Git doesn't know who you are, and step 4 commits. Nothing changed." >&2; exit 1; }
[ "$MODE" != --check ] || exit 0
printf 'Type the version to take back: '
read -r answer
[ "$answer" = "${BAD#lcs-v}" ] || { echo "Nothing changed."; exit 1; }
change() { api -X PATCH "repos/$REPO/releases/$(api "repos/$REPO/releases/tags/$1" --jq .id)" "${@:2}" >/dev/null; }

# The good one first, so there is no moment without a download.
[ -z "$GOOD" ] || change "$GOOD" -f make_latest=true
change "$BAD" -F draft=true

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
right() {
	if [ -z "$GOOD" ]; then
		[ "$(curl -sSL -o /dev/null -w '%{http_code}' "$FEED")" = 404 ] &&
			[ "$(curl -sSL -o /dev/null -w '%{http_code}' "$WEB/releases/latest/download/LCS.dmg")" = 404 ]
		return
	fi
	[ "$(api "repos/$REPO/releases/latest" --jq .tag_name)" = "$GOOD" ] || return 1
	local f want
	for f in LCS.dmg LCS-update.dmg appcast.xml; do
		want="$(api "repos/$REPO/releases/tags/$GOOD" --jq ".assets[] | select(.name == \"$f\") | .digest")"
		[ -n "$want" ] || [ "$f" != LCS-update.dmg ] || continue # 1.3.0 has only LCS.dmg, and its feed names that
		curl -fsSL -o "$TMP/$f" "$WEB/releases/latest/download/$f" || return 1
		[ "sha256:$(sum "$TMP/$f")" = "$want" ] || return 1
	done
}
done=""
for wait in 0 5 15 30 60; do
	sleep "$wait"
	if right; then done=1; break; fi
	echo "GitHub doesn't answer with it yet. Looking again."
done
if [ -z "$done" ]; then
	echo "BAD: people may still get ${BAD#lcs-v}. Look at https://github.com/$REPO/releases:" >&2
	echo "${BAD#lcs-v} must say Draft${GOOD:+, and ${GOOD#lcs-v} must say Latest}." >&2
	exit 1
fi
if [ -n "$GOOD" ]; then
	echo "GOOD: new downloads and update checks get LCS ${GOOD#lcs-v}."
else
	echo "GOOD: nobody can download LCS now. Take the download button off the website too."
fi

# --- The fixed release ---------------------------------------------------------------

DIR="${LCS_FIX_DIR:-$(cd .. && pwd)}/lcs-$NEXT"
if [ -e "$DIR" ] || git show-ref --quiet --verify "refs/heads/lcs-$NEXT"; then
	echo "LCS $NEXT was started before: $DIR, or branch lcs-$NEXT. Left as it is."
	exit 0
fi
git worktree add --quiet -b "lcs-$NEXT" "$DIR" "$AT"
sed "s/^version: .*/version: $NEXT+$BUILD/" "$DIR/pubspec.yaml" >"$TMP/pubspec" && cat "$TMP/pubspec" >"$DIR/pubspec.yaml"
cat >"$DIR/docs/lcs/releases/$NEXT.md" <<EOF
TODO: what was wrong in ${BAD#lcs-v}, in one plain line, and that this fixes it.
EOF
git -C "$DIR" add pubspec.yaml "docs/lcs/releases/$NEXT.md"
git -C "$DIR" commit --quiet -m "Start LCS $NEXT, the fix for ${BAD#lcs-v}"
echo
echo "LCS $NEXT ($BUILD) is started in $DIR, from the code of ${BAD#lcs-v}. Next:"
if [ -e "$DIR/macos/server-version" ]; then
	echo "1. Fix it there. A fix in the server: macos/scripts/server-version.sh <its commit>"
else # 1.3.0 is from before the app named its server
	echo "1. Fix it there. A fix in the server: put GUTTER_SERVER_REF=<its commit> before make lcs-release"
fi
echo "2. Write docs/lcs/releases/$NEXT.md. The release stops while it says TODO."
echo "3. Bring branch lcs-$NEXT into main by a pull request, then: make lcs-release"
echo "4. make lcs-publish. Everyone who has ${BAD#lcs-v} is offered it."
