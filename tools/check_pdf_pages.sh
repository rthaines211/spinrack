#!/bin/bash
# Tries ios/Runner/PdfPages.swift on a Mac: the same code that draws a PDF
# comic's pages on the iPad, on pages it makes itself, then on the
# PDFs given or a made-up one of 200 pages.
#
#   tools/check_pdf_pages.sh [comic.pdf ...]
#
# Checks page size, rotation, crop, locked and cut-off files, and that memory
# stays flat over a long comic. The pictures are kept to look at.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
cp tools/check_pdf_pages.swift "$out/main.swift"
swiftc -O ios/Runner/PdfPages.swift "$out/main.swift" -o "$out/check"
"$out/check" "$out"
if [ $# -eq 0 ]; then
  "$out/check" "$out" --make-long
  set -- "$out/long.pdf"
fi
for pdf in "$@"; do "$out/check" "$out" --time "$pdf"; done
echo "All good."
