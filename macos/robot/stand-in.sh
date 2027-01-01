#!/bin/bash
# Makes a stand-in release out of any built LCS, for trying updates on GitHub's Macs, where
# there is no Developer ID, no notary and not the real update key:
#
#   stand-in.sh <LCS.app> <version> <build> <folder>      LCS.app, LCS.dmg and appcast.xml
#   stand-in.sh --trust <folder> <folder>...              again and again as LCS updates (LCS_WHILE_UPDATING of update.sh)
#
# The apps get a certificate and an update key made on the spot. With Apple's certificate
# macOS knows two versions as one app by its team; here --trust tells it which two belong
# together, so a real release can still ask for the keychain where this one doesn't. It
# changes what this Mac trusts: on GitHub's Macs only.
set -euo pipefail
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "stand-in.sh changes what a Mac trusts. Only on GitHub's Macs." >&2; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
W="$RUNNER_TEMP/stand-in"; mkdir -p "$W"
CHAIN="$HOME/Library/Keychains/stand-in.keychain-db"
SPARKLE="$(dirname "$(find "$ROOT/macos/Pods/Sparkle" "$ROOT/build/macos/SourcePackages/artifacts" "$W/sparkle" -name generate_appcast -type f 2>/dev/null | head -1)")"
[ -x "$SPARKLE/generate_keys" ] || { echo "Sparkle's tools aren't here: build LCS first." >&2; exit 1; }

if [ ! -f "$W/key" ]; then
	security create-keychain -p robot "$CHAIN"
	security set-keychain-settings "$CHAIN"
	security unlock-keychain -p robot "$CHAIN"
	security list-keychains -d user -s "$CHAIN" login.keychain-db
	security default-keychain -d user -s "$CHAIN"
	cat >"$W/cert.conf" <<-EOC
		[req]
		distinguished_name = d
		x509_extensions = x
		prompt = no
		[d]
		CN = LCS Stand-in
		[x]
		keyUsage = critical, digitalSignature
		extendedKeyUsage = critical, codeSigning
	EOC
	/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 2 -config "$W/cert.conf" -keyout "$W/cert.key" -out "$W/cert.pem" 2>/dev/null
	/usr/bin/openssl pkcs12 -export -inkey "$W/cert.key" -in "$W/cert.pem" -out "$W/cert.p12" -passout pass:robot
	security import "$W/cert.p12" -k "$CHAIN" -P robot -T /usr/bin/codesign >/dev/null
	security set-key-partition-list -S apple-tool:,apple: -s -k robot "$CHAIN" >/dev/null
	sudo security add-trusted-cert -d -r trustRoot -p codeSign -k /Library/Keychains/System.keychain "$W/cert.pem"
	"$SPARKLE/generate_keys" --account stand-in >/dev/null
	"$SPARKLE/generate_keys" --account stand-in -x "$W/key"
	"$SPARKLE/generate_keys" --account stand-in -p >"$W/key.pub"
fi

if [ "$1" = --trust ]; then
	shift
	hashes="$(for d in "$@"; do codesign -d --verbose=4 "$d/LCS.app" 2>&1 | sed -n 's/^CDHash=/cdhash:/p'; done | paste -sd, -)"
	# LCS keeps the server's password, and the app its logins: everything in this keychain.
	security dump-keychain "$CHAIN" | sed -n -e 's/^ *"acct"<blob>="\(.*\)"$/\1/p' -e 's/^ *"svce"<blob>="\(.*\)"$/\1/p' -e '/^class:/p' |
		awk '/^class: "genp"/ { n = 2; next } /^class:/ { n = 0; next } n == 2 { a = $0; n = 1; next } n == 1 { print a "\t" $0; n = 0 }' |
		while IFS=$'\t' read -r account service; do
			echo "both may read: $service"
			security set-generic-password-partition-list -s "$service" -a "$account" -S "$hashes" -k robot "$CHAIN" >/dev/null </dev/null
		done
	exit
fi

IN="$1" VERSION="$2" BUILD="$3" OUT="$4"
mkdir -p "$OUT"
rm -rf "$OUT/LCS.app"; ditto "$IN" "$OUT/LCS.app"
P="$OUT/LCS.app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$P"
plutil -replace CFBundleVersion -string "$BUILD" "$P"
plutil -replace SUPublicEDKey -string "$(cat "$W/key.pub")" "$P"
# As sign-app.sh does, without Apple's clock and without the hardened runtime, which takes
# only frameworks of Apple's own teams.
sed -e 's/ --options runtime --timestamp / /' "$ROOT/macos/scripts/sign-app.sh" >"$W/sign-app.sh"
sed -i '' "s|^RUNNER=.*|RUNNER=\"$ROOT/macos/Runner\"|" "$W/sign-app.sh"
bash "$W/sign-app.sh" "$OUT/LCS.app" "LCS Stand-in"
"$ROOT/macos/scripts/make-dmg.sh" "$OUT/LCS.app" "$OUT/LCS.dmg"
mkdir -p "$W/feed"; rm -f "$W/feed"/*
cp "$OUT/LCS.dmg" "$W/feed/"
"$SPARKLE/generate_appcast" --ed-key-file "$W/key" --maximum-deltas 0 \
	--download-url-prefix "http://127.0.0.1:8765/rthaines211/spinrack/releases/download/lcs-v$VERSION/" -o "$OUT/appcast.xml" "$W/feed"
grep -q 'sparkle:edSignature="' "$OUT/appcast.xml"
