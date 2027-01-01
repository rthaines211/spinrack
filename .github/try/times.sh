#!/bin/bash
# Before and after, on the same Mac, in turns.
set -u
ID=com.ryanhaines.spinrack
mkdir -p ~/Comics; for n in 1 2 3 4 5 6; do cp assets/sample/pepper_carrot_001.cbz ~/Comics/"Saga 00$n.cbz"; done
defaults write $ID flutter.mac_first_run_done -bool true
for round in 1 2; do for k in old new; do
  echo "== $k"; A="$PWD/$k/LCS.app"
  # Signed for this Mac only, so each build may read only what it saved itself.
  security delete-generic-password -s $ID.server >/dev/null 2>&1
  while security delete-generic-password -s flutter_secure_storage_service >/dev/null 2>&1; do :; done
  open -n -a "$A" ~/Comics; sleep 15; osascript -e "tell application \"$A\" to quit"; sleep 4
  tools/measure_launch.sh "$A" 5 || screencapture -x "$PWD/stuck-$k-$round.png"
done; done
for f in stuck*.png; do [ -f "$f" ] && { sips -Z 1200 -s format jpeg "$f" --out /tmp/p >/dev/null; echo "PICTURE $f $(base64 -i /tmp/p | tr -d '\n')"; }; done
pkill -f LCS.app/Contents/MacOS; true
