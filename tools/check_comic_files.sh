#!/bin/bash
# Tries ios/Runner/ComicFiles.swift on a Mac: the same code that lists and
# fetches comics picked in Files on the iPad, on a folder it makes itself.
#
#   tools/check_comic_files.sh [folder]
#
# Given a folder in a cloud's folder in Finder (Dropbox, Google Drive,
# OneDrive, iCloud Drive), it also lists that one and fetches its first comic,
# which downloads it if it is online-only.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
cp tools/check_comic_files.swift "$out/main.swift"
swiftc -O ios/Runner/ComicFiles.swift "$out/main.swift" -o "$out/check"
"$out/check" "$out" "$@"
echo "All good."
