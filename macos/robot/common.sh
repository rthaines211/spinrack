# For start.sh and update.sh (`. common.sh`): a clean Mac account to try LCS in, and the robot.
#
# They install LCS, answer its questions and use its real settings and keychain item, so they
# run only in an account that has no LCS: a Mac of GitHub's, or a new user on your own Mac.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ID=com.ryanhaines.spinrack
SUPPORT="$HOME/Library/Application Support/SpinRack"
APP="$HOME/Applications/LCS.app"
PORT=18231 # not LCS's usual one: an update has to keep what someone changed
COMICS="$HOME/Robot Comics"
TMP="$(mktemp -d)"
PICTURES="${PICTURES:-$PWD/build/lcs-robot}"
mkdir -p "$PICTURES"

clean_account() {
	[ "$(uname)" = Darwin ] || { echo "This needs a Mac." >&2; exit 1; }
	for f in "$SUPPORT" "$APP" /Applications/LCS.app "$HOME/Library/Preferences/$ID.plist" "$COMICS"; do
		[ ! -e "$f" ] || { echo "$f is there already. Run this in a Mac account that never had LCS: it would change yours." >&2; exit 1; }
	done
	if nc -z 127.0.0.1 "$PORT" 2>/dev/null; then echo "Port $PORT is taken." >&2; exit 1; fi
	swiftc -O -o "$TMP/robot" "$HERE/robot.swift"
}

lcs() { "$TMP/robot" "$ID" "$@"; }
n=0
picture() { # picture <name>: the whole screen
	n=$((n + 1))
	screencapture -x "$PICTURES/$(printf %02d $n)-$1.png" || echo "No picture: allow screen recording for Terminal in System Settings."
}
step() { echo; echo "== $*"; }

failed() {
	trap - ERR
	echo; echo "FAILED at: $1" >&2
	picture failed
	echo "-- what was on screen"; lcs tree || true
	echo "-- LCS's own log"; tail -n 40 "$SUPPORT/helper.log" 2>/dev/null || true
	exit 1
}
trap 'failed "$BASH_COMMAND"' ERR

# install <LCS.app or LCS.dmg>: to Applications in the home folder, as a person would.
install() {
	mkdir -p "$HOME/Applications"
	case "$1" in
	*.dmg)
		local at; at="$(hdiutil attach -nobrowse -readonly "$1" | sed -n 's/.*\(\/Volumes\/.*\)/\1/p' | tail -1)"
		ditto "$at/LCS.app" "$APP"
		hdiutil detach "$at" -quiet ;;
	*) ditto "$1" "$APP" ;;
	esac
	echo "LCS $(version), $(lipo -archs "$APP/Contents/MacOS/LCS")"
}
version() { plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist"; }

# What macOS would say to someone who downloaded it. Only a real release passes.
judged() {
	spctl --assess --type execute -vv "$APP" 2>&1 | tee "$TMP/spctl"
	grep -q "source=Notarized Developer ID" "$TMP/spctl"
}

serving() { # waits until this LCS answers, at most a minute
	for _ in $(seq 60); do
		curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$PORT/healthz" 2>/dev/null && return
		sleep 1
	done
	echo "The server doesn't answer on port $PORT." >&2
	return 1
}
closed() { # quits LCS as macOS does when the Mac shuts down: no question
	osascript -e "tell application id \"$ID\" to quit"
	for _ in $(seq 40); do pgrep -f "^$APP/Contents/MacOS/" >/dev/null || return 0; sleep 0.5; done
	echo "LCS doesn't quit." >&2
	return 1
}
password() { # the one its server got, without asking the keychain
	ps eww -o command= -p "$(pgrep -f "^$APP/Contents/MacOS/(LCS Server|gutter-server)" | head -1)" | tr ' ' '\n' | sed -n 's/^GUTTER_PASSWORD=//p'
}
