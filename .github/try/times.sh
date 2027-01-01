#!/bin/bash
# Before and after, on the same Mac, in turns.
set -u
ID=com.ryanhaines.spinrack
mkdir -p ~/Comics; for n in 1 2 3 4 5 6; do cp assets/sample/pepper_carrot_001.cbz ~/Comics/"Saga 00$n.cbz"; done
defaults write $ID flutter.mac_first_run_done -bool true
open -n -a "$PWD/new/LCS.app" ~/Comics; sleep 25
tail -5 ~/Library/Application\ Support/SpinRack/helper.log
osascript -e "tell application \"$PWD/new/LCS.app\" to quit"; sleep 6
for round in 1 2; do for k in old new; do echo "== $k"; tools/measure_launch.sh "$PWD/$k/LCS.app" 4; done; done
