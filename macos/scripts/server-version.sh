#!/bin/sh
# The server that belongs to this LCS is one commit of github.com/rthaines211/local-comic-server,
# kept in macos/server-version. Every build of the same LCS then has the same server in it.
#
#   server-version.sh          print it
#   server-version.sh <ref>    keep another one, such as origin/roadmap-next. Commit the file
#                              with the app change that needs it.
set -eu
FILE="$(cd "$(dirname "$0")/.." && pwd)/server-version"
DIR="${GUTTER_SERVER_DIR:-$HOME/Projects/gutter-server}"
if [ $# = 0 ]; then
	V="$(grep -E '^[0-9a-f]{40}$' "$FILE" 2>/dev/null || true)"
	[ "$(printf '%s\n' "$V" | grep -c .)" = 1 ] || { echo "error: $FILE must name one server commit" >&2; exit 1; }
	echo "$V"
	exit 0
fi
case "$1" in origin/*) git -C "$DIR" fetch --quiet origin "${1#origin/}" ;; esac
V="$(git -C "$DIR" rev-parse --verify --quiet "$1^{commit}")" || { echo "error: no $1 in $DIR" >&2; exit 1; }
[ -n "$(git -C "$DIR" branch -r --contains "$V")" ] ||
	{ echo "error: $V isn't on GitHub, so nobody else could build this LCS. Push it first." >&2; exit 1; }
{
	echo "# The server inside this LCS: a commit of github.com/rthaines211/local-comic-server."
	echo "# Change it with macos/scripts/server-version.sh <ref>."
	echo "$V"
} >"$FILE"
echo "LCS now has server $(git -C "$DIR" log -1 --format='%h, %s' "$V")"
