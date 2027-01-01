#!/bin/bash
# Installs an older LCS, uses it, lets it update itself, and checks that nothing is lost:
#
#   macos/robot/update.sh <older LCS.app or LCS.dmg> <folder with the new LCS.dmg and appcast.xml>
#   macos/robot/update.sh <older LCS.app or LCS.dmg>      from the real update feed, once it's out
#
# The folder is build/lcs-release after `make lcs-trial`; it is served to this Mac only. It goes
# through the first start (start.sh), reads, sorts and matches made-up comics, presses Check for
# Updates… and Install, and compares afterwards: comics, places, bookmarks, collections, queues,
# matches, typed details, the password, the port and the folders. Only in a Mac account
# without LCS, like start.sh.
set -Eeuo pipefail
OLD="${1:?usage: update.sh <older LCS> [<folder with the new one>]}"
NEW="${2:-}"
[ -z "$NEW" ] || { [ -s "$NEW/LCS.dmg" ] && [ -s "$NEW/appcast.xml" ]; } || { echo "No LCS.dmg and appcast.xml in $NEW" >&2; exit 1; }
"$(dirname "$0")/start.sh" "$OLD"
. "$(dirname "$0")/common.sh"
swiftc -O -o "$TMP/robot" "$HERE/robot.swift"
n=20 # after start.sh's pictures
before="$(version)"
served='' meanwhile=''
trap 'kill $served $meanwhile 2>/dev/null || true' EXIT

step "Using it for a while"
closed
rm -f "$HOME/Robot Matching.db"
python3 "$HERE/library.py" matching "$HOME/Robot Matching.db"
echo "localcv_db_path: $HOME/Robot Matching.db" >>"$SUPPORT/config.yaml"
# Sparkle would ask whether it may check by itself, over everything else.
defaults write "$ID" SUEnableAutomaticChecks -bool false
open "$APP"; serving
LCS_ROBOT_PASSWORD="$(password)"; export LCS_ROBOT_PASSWORD
[ -n "$LCS_ROBOT_PASSWORD" ]
python3 "$HERE/library.py" use "$PORT"
facts() {
	python3 "$HERE/library.py" facts "$PORT" "$SUPPORT/gutter.db" "$TMP/$1.json"
	echo "$(password | shasum -a 256) $(defaults read "$ID" port)" >"$TMP/$1.login"
}
facts before

step "The update"
if [ -n "$NEW" ]; then
	address="$(sed -n 's/.*<enclosure[^>]* url="\([^"]*\)".*/\1/p' "$NEW/appcast.xml" | head -1)"
	at="$(sed -n 's|^http://127\.0\.0\.1:\([0-9]*\)/.*|\1|p' <<<"$address")"
	[ -n "$at" ] || { echo "The feed's download is at $address, not on this Mac. Use one from make lcs-trial." >&2; exit 1; }
	python3 "$HERE/serve.py" "$at" "$NEW" >"$TMP/served" 2>&1 &
	served=$!
	defaults write "$ID" SUFeedURL "http://127.0.0.1:$at/appcast.xml"
	closed; open "$APP"; serving # Sparkle reads the address as it starts
fi
lcs press "^Check for Updates" 30
lcs see "new version of LCS|LCS .* is now available" 60
picture update
lcs press "^Install Update"
lcs see "Install and Relaunch" 180
# LCS saves its login again as its server stops, so stand-in.sh --trust has to go on meanwhile.
[ -z "${LCS_WHILE_UPDATING:-}" ] || while sleep 0.3; do bash -c "$LCS_WHILE_UPDATING" || true; done >"$TMP/meanwhile" 2>&1 &
meanwhile=$!
lcs press "Install and Relaunch"

step "LCS comes back"
for _ in $(seq 90); do
	[ "$(version)" = "$before" ] || ! pgrep -f "^$APP/Contents/MacOS/LCS\$" >/dev/null || break
	sleep 1
done
after="$(version)"
[ "$after" != "$before" ] || { echo "Still LCS $before." >&2; false; }
echo "LCS $before is now LCS $after"
codesign --verify --deep --strict "$APP"
serving
lcs see "/Robot Comics|^Series" 60 # its window too: no question of the keychain is in the way
kill "$meanwhile" 2>/dev/null || true
sleep 3
facts after
picture after
python3 "$HERE/library.py" same "$TMP/before.json" "$TMP/after.json"
cmp "$TMP/before.login" "$TMP/after.login" && echo "The password and the port are the same."
echo; echo "The update from $before to $after lost nothing. Pictures: $PICTURES"
