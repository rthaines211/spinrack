#!/bin/bash
# LCS's first start, walked through like a person would, with a picture of every step:
#
#   macos/robot/start.sh <LCS.app or LCS.dmg>             pictures in build/lcs-robot
#   LCS_JUDGE=1 macos/robot/start.sh LCS.dmg              also asks macOS whether it would open it
#
# Chooses a folder of made-up comics, waits for the covers, sees the code for the iPad, and
# opens a comic. Only in a Mac account without LCS (common.sh), with Terminal allowed under
# Accessibility and Screen Recording.
set -Eeuo pipefail
LCS="${1:?usage: start.sh <LCS.app or LCS.dmg>}"
. "$(dirname "$0")/common.sh"
clean_account
python3 "$HERE/library.py" make "$COMICS"

step "Installing"
install "$LCS"
[ -z "${LCS_JUDGE:-}" ] || judged
defaults write "$ID" port -int "$PORT"
open "$APP"

choose_folder() {
	lcs press "Add Folder"
	lcs see "Choose the folders your comics are in"
	lcs key cmd-shift-g
	sleep 2
	lcs type "$COMICS"
	sleep 1
	lcs key return
	sleep 2
	picture choosing
	lcs key return
	lcs see "Robot Comics"
	picture folder
	lcs press "^Continue"
}

step "Welcome"
lcs see "Get Started|Choose your comics folders" 60 | tee "$TMP/first"
picture welcome
if grep -q "Choose your" "$TMP/first"; then
	# LCS 1.3.0, for update.sh: another first start, with fewer pages.
	step "The first start of LCS 1.3.0"
	choose_folder
	lcs see "Found 4 series" 120
	picture covers
	lcs press "^Continue"
	lcs see "Read on your iPad"
	picture code
	lcs press "^Continue"
	lcs press "^Skip"
else
	lcs press "Get Started"

	step "Choosing a folder"
	choose_folder

	step "Waiting for the covers"
	lcs see "Your comics are in" 120
	lcs see "LCS found"
	picture covers
	lcs press "^Continue"

	step "The code for the iPad"
	lcs press "Yes, connect it"
	lcs press "Show Code"
	sleep 3
	picture code
	lcs press "^Continue"

	step "The rest of setup"
	lcs press "^Skip"
	lcs see "You're ready"
	picture ready
	lcs press "Start Reading"
fi

step "Opening a comic"
sleep 3
picture series
lcs press "Robot Patrol"
sleep 2
picture one-series
lcs press "^Read (#1|Robot Patrol)"
sleep 5
lcs key right
sleep 2
picture comic
serving
echo; echo "The first start works. Pictures: $PICTURES"
