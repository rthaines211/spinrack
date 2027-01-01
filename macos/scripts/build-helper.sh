#!/bin/sh
# Xcode build phase: builds gutter-server from the commit in macos/server-version, in the
# repo at GUTTER_SERVER_DIR (never its working tree), for the same kinds of Mac as the app
# (ARCHS), puts it in Contents/MacOS as "LCS Server" and signs it (hardened runtime, Helper.entitlements).
# GUTTER_SERVER_REF builds another server, for trying one out; a release refuses that.
set -eu
export PATH="/opt/homebrew/bin:/usr/local/go/bin:/usr/local/bin:$PATH"
DIR="${GUTTER_SERVER_DIR:-$HOME/Projects/gutter-server}"
PINNED="$("$SRCROOT/scripts/server-version.sh")"
REF="${GUTTER_SERVER_REF:-$PINNED}"
git -C "$DIR" rev-parse --git-dir >/dev/null 2>&1 ||
	{ echo "error: GUTTER_SERVER_DIR ($DIR) is not a git repo" >&2; exit 1; }
git -C "$DIR" rev-parse --verify --quiet "$REF^{commit}" >/dev/null ||
	{ echo "error: server $REF not found in $DIR. Run: git -C $DIR fetch origin" >&2; exit 1; }
COMMIT="$(git -C "$DIR" rev-parse "$REF^{commit}")"
[ "$COMMIT" = "$PINNED" ] || echo "warning: this LCS gets server $COMMIT, not the $PINNED in macos/server-version"
SRC="$DERIVED_FILE_DIR/server-src"
rm -rf "$SRC"; mkdir -p "$SRC"
git -C "$DIR" archive "$COMMIT" | tar -x -C "$SRC"
cd "$SRC"
# An older server would write details into comics without keeping the originals first.
grep -q 'writeback_originals' config/config.go ||
	{ echo "error: server $REF is too old for this LCS: it can't keep a copy of a comic before writing into it" >&2; exit 1; }
OUT="$DERIVED_FILE_DIR/helper"; mkdir -p "$OUT"
MIN="-mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET"
# Only the halves the app has, and without debugging data: what Go prints at a crash still names
# its functions and lines, and the server is 40% smaller packed. The names that macOS's own crash
# report needs are taken out last (strip) and kept beside the app, for debug-files.sh.
set --
for carch in ${ARCHS:-arm64 x86_64}; do
	arch=$carch; [ $carch = x86_64 ] && arch=amd64
	CGO_ENABLED=1 GOOS=darwin GOARCH=$arch CC="clang -arch $carch" \
		CGO_CFLAGS="-O2 $MIN" CGO_LDFLAGS="$MIN" \
		go build -trimpath -ldflags "-w -X github.com/rthaines211/gutter-server/server/admin.Version=${FLUTTER_BUILD_NAME:-dev}" \
		-o "$OUT/gutter-server-$arch" .
	set -- "$@" "$OUT/gutter-server-$arch"
done
# "LCS Server" is what the firewall's question and Activity Monitor show.
DEST="$TARGET_BUILD_DIR/$EXECUTABLE_FOLDER_PATH/LCS Server"
mkdir -p "$(dirname "$DEST")"
rm -f "$(dirname "$DEST")/gutter-server" # its name before, left by an older build
lipo -create "$@" -output "$DEST"
cp "$DEST" "$BUILT_PRODUCTS_DIR/LCS Server.names"
strip "$DEST"
codesign -f -s "${EXPANDED_CODE_SIGN_IDENTITY:--}" -i "$PRODUCT_BUNDLE_IDENTIFIER.server" -o runtime --timestamp=none \
	--entitlements "$SRCROOT/Runner/Helper.entitlements" "$DEST"

# What the app must show for the code it bundles (LCS > Licenses).
RES="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
mkdir -p "$RES"
# Xcode unpacks the Sparkle package beside its Build folder.
SPARKLE="${BUILD_DIR%/Build/*}/SourcePackages/artifacts/sparkle/Sparkle"
"$SRCROOT/scripts/bundled-licenses.sh" "$SRC" "$COMMIT" \
	"$RES/bundled-licenses.txt" "Sparkle=$SPARKLE/LICENSE"

# What LCS shows once after an update (lib/services/whats_new.dart). A version whose notes
# aren't written yet shows nothing.
NOTES="$SRCROOT/../docs/lcs/releases/${FLUTTER_BUILD_NAME:-dev}.md"
rm -f "$RES/whats-new.md"
[ ! -f "$NOTES" ] || cp "$NOTES" "$RES/whats-new.md"
