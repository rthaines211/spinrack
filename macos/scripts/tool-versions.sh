#!/bin/bash
# Usage: tool-versions.sh <folder with the server's go.mod>
# Prints the tools this Mac would make LCS with, as macos/tool-versions does: "Flutter 3.41.9".
# Go is asked in that folder, because a go.mod can make it fetch a newer Go than the installed one.
set -uo pipefail
said() { echo "$1 ${2:-unknown}"; }
said Flutter "$(flutter --version --machine 2>/dev/null | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p' | head -1)"
said Go "$(cd "$1" && go env GOVERSION 2>/dev/null | sed 's/^go//')"
said Xcode "$(xcodebuild -version 2>/dev/null | sed -n 's/^Xcode //p')"
