set -u
A="$1"; O=$PWD/out; mkdir -p $O
swiftc -O -o /tmp/robot macos/robot/robot.swift || exit 1
R() { echo "--- $*"; /tmp/robot LCS "$@"; }
shot() { screencapture -x $O/$1.png; }
mkdir -p ~/Comics/Pepper; for n in 001 002 003; do cp assets/sample/pepper_carrot_001.cbz "$HOME/Comics/Pepper/Pepper&Carrot $n.cbz"; done
ditto "$A" /Applications/LCS.app; open /Applications/LCS.app; sleep 15
R tree menus; shot 1
R press "Get Started"; sleep 2; R tree; shot 2
R press "Add Folder"; sleep 3; R tree; shot 3
R key cmd-shift-g; sleep 2; R type "$HOME/Comics"; sleep 1; R key return; sleep 2; shot 4; R key return; sleep 6; R tree; shot 5
R press "^Continue"; sleep 15; R tree; shot 6
R press "^Continue"; sleep 3; R tree; R press "Yes, connect"; sleep 2; R tree; shot 7
R press "Show Code"; sleep 3; R tree; shot 8
R press "^Continue"; sleep 2; R tree; shot 9; R press "Skip"; sleep 2; R tree; R press "Start Reading"; sleep 4; R tree; shot 10
tail -30 ~/Library/Application\ Support/SpinRack/helper.log
cd $O; for f in *.png; do sips -Z 1000 -s format jpeg -s formatOptions 45 $f --out /tmp/p >/dev/null; echo "PICTURE $f $(base64 -i /tmp/p | tr -d '\n')"; done
