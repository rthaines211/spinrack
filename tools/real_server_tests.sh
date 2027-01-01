#!/bin/sh
# Tests the app against the real LCS server, not a stand-in: test/real_server.
#
#   tools/real_server_tests.sh [<server program or checkout>]
#
# Without one it builds the server from ../local-comic-server as it is there.
# Needs Go and Flutter.
set -eu
cd "$(dirname "$0")/.."
from=${1:-../local-comic-server}
[ -e "$from" ] || { echo "There is no LCS server at $from. Name a checkout or a built server." >&2; exit 2; }
if [ -d "$from" ]; then
	made=$(mktemp -d)
	trap 'rm -rf "$made"' EXIT
	(cd "$from" && go build -o "$made/lcs" .)
	from=$made/lcs
fi
# An absolute path: each test runs the server from a folder of its own.
from=$(cd "$(dirname "$from")" && pwd)/$(basename "$from")
"${FLUTTER:-flutter}" pub get > /dev/null
LCS_SERVER=$from "${FLUTTER:-flutter}" test --no-pub --reporter expanded test/real_server
