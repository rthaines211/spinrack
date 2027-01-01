#!/bin/bash
# What the finished app does on a real Mac. Each part goes on when one fails.
set -u
T="$(cd "$(dirname "$0")" && pwd)"; R="$T/../.."; O="$PWD/out"; mkdir -p "$O"
LS=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
shot() { screencapture -x "$O/$1.png"; }
C=~/Comics; mkdir -p "$C/Annuals"
S="$R/assets/sample/pepper_carrot_001.cbz"
for n in 001 002 003; do cp "$S" "$C/Pepper&Carrot $n.cbz"; done
cp "$S" "$C/Annuals/Pepper&Carrot Annual 001.cbz"
echo "not a comic" > "$C/Broken 001.cbz"
swiftc -o /tmp/thumb "$T/thumb.swift"; swiftc -o /tmp/icon "$T/icon.swift"; swiftc -o /tmp/service "$T/service.swift"
echo "== before LCS"; mkdir -p "$O/none"; /tmp/thumb "$O/none" "$C"/*.cbz
ditto "$1" /Applications/LCS.app; $LS -f /Applications/LCS.app; sleep 3
echo "== extensions"; pluginkit -m -v | grep -i ryanhaines
echo "== with LCS"; mkdir -p "$O/covers"; /tmp/thumb "$O/covers" "$C"/*.cbz
/tmp/icon /Applications/LCS.app "$O"
echo "== Finder"
osascript -e 'tell app "Finder"' -e "open POSIX file \"$C\"" -e 'set current view of window 1 to icon view' -e 'set icon size of icon view options of window 1 to 128' -e 'set bounds of window 1 to {80, 80, 900, 620}' -e end 2>&1 | tail -2
sleep 6; shot finder
(qlmanage -p "$C/Pepper&Carrot 001.cbz" >/tmp/ql 2>&1 & sleep 6; screencapture -x "$O/quicklook.png"; pkill qlmanage); tail -3 /tmp/ql
echo "== Add to LCS"; /System/Library/CoreServices/pbs -flush; /System/Library/CoreServices/pbs -update
/System/Library/CoreServices/pbs -dump_pboard | grep -B3 -A18 "Add to LCS" | head -40
/tmp/service "$C"; sleep 15; shot service
tail -20 ~/Library/Application\ Support/SpinRack/helper.log
defaults read com.ryanhaines.spinrack folderPaths
echo "== icon looks"
for look in RegularLight RegularDark ClearDark TintedDark; do
  defaults write -g AppleIconAppearanceTheme "$look"; killall Dock; sleep 4; shot "dock-$look"
done
