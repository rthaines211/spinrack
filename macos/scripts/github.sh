# For publish.sh and take-back.sh (`. github.sh`): where the releases are.
#
# Normally that is GitHub. With LCS_REHEARSAL=http://127.0.0.1:<port> (rehearse.sh) it is
# rehearsal_github.py on this Mac, and the real GitHub is out of reach: gh gets a made-up
# host, a made-up login and no settings of its own, and everything that these scripts ask
# the internet for goes to that address, which answers nothing else.
REPO=rthaines211/spinrack
if [ -n "${LCS_REHEARSAL:-}" ]; then
	[[ "$LCS_REHEARSAL" =~ ^http://127\.0\.0\.1:[0-9]+$ ]] || { echo "LCS_REHEARSAL must be http://127.0.0.1:<port>." >&2; exit 1; }
	unset NO_PROXY no_proxy
	export HTTP_PROXY="$LCS_REHEARSAL" HTTPS_PROXY="$LCS_REHEARSAL" ALL_PROXY="$LCS_REHEARSAL"
	export http_proxy="$LCS_REHEARSAL" https_proxy="$LCS_REHEARSAL" all_proxy="$LCS_REHEARSAL"
	export GH_HOST=github.localhost GH_TOKEN=rehearsal GITHUB_TOKEN=rehearsal
	export GH_ENTERPRISE_TOKEN=rehearsal GITHUB_ENTERPRISE_TOKEN=rehearsal
	export GH_CONFIG_DIR=build/lcs-rehearsal/gh
	HUB="github.localhost/$REPO" WEB="$LCS_REHEARSAL/$REPO"
	echo "REHEARSAL at $LCS_REHEARSAL: nothing here reaches GitHub."
else
	unset GH_HOST
	HUB="github.com/$REPO" WEB="https://github.com/$REPO"
fi
FEED="$WEB/releases/latest/download/appcast.xml"
sum() { shasum -a 256 "$1" | cut -d' ' -f1; }
