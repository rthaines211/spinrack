set -u
mkdir -p /tmp/s/LCS.app/Contents/{MacOS,Resources} /tmp/i.iconset; cp /bin/ls /tmp/s/LCS.app/Contents/MacOS/LCS
I=macos/Runner/Assets.xcassets/AppIcon.appiconset
for p in 16 32 128 256 512; do cp $I/app_icon_$p.png /tmp/i.iconset/icon_${p}x$p.png; done; cp $I/app_icon_256.png /tmp/i.iconset/icon_128x128@2x.png
iconutil -c icns /tmp/i.iconset -o /tmp/s/LCS.app/Contents/Resources/A.icns
plutil -create xml1 /tmp/s/LCS.app/Contents/Info.plist
for kv in CFBundleExecutable=LCS CFBundleIdentifier=x.y CFBundleIconFile=A CFBundlePackageType=APPL; do plutil -insert ${kv%=*} -string ${kv#*=} /tmp/s/LCS.app/Contents/Info.plist; done
macos/scripts/make-dmg.sh /tmp/s/LCS.app /tmp/LCS.dmg || exit 1
sw_vers -productVersion
for look in light dark; do
  [ $look = dark ] && osascript -e 'tell app "System Events" to tell appearance preferences to set dark mode to true'
  hdiutil attach /tmp/LCS.dmg >/dev/null; open /Volumes/LCS; sleep 6
  osascript -e 'tell app "Finder" to get {bounds of window 1, icon size of icon view options of window 1, background picture of icon view options of window 1, position of item "LCS.app" of window 1}'
  screencapture -x /tmp/$look.png; osascript -e 'tell app "Finder" to close every window'; hdiutil detach /Volumes/LCS >/dev/null
  sips -Z 1300 -s format jpeg -s formatOptions 60 /tmp/$look.png --out /tmp/p >/dev/null; echo "PICTURE $look.png $(base64 -i /tmp/p | tr -d '\n')"
done
