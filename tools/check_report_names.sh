#!/bin/sh
# Tries ReportNames.swift (what keeps names out of LCS's problem report) without Xcode or
# the app, on a Mac or on Linux with Swift: runs ReportNamesTests as a small program.
set -eu
cd "$(dirname "$0")/.."
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
sed -e '/^import XCTest/d' -e '/^@testable/d' macos/RunnerTests/ReportNamesTests.swift >"$T/Tests.swift"
cat >"$T/main.swift" <<'S'
import Foundation
var bad = 0
class XCTestCase {}
func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { if a != b { bad += 1; print("got  \(a)\nwant \(b)\n") } }
let t = ReportNamesTests()
t.testNamesNobody(); t.testKeepsWhatHelps(); t.testAPlainNameIsLeftAlone(); t.testAFolderWithTwoNames(); t.testPlaces()
print(bad == 0 ? "PASS" : "FAIL: \(bad)"); exit(bad == 0 ? 0 : 1)
S
"${SWIFTC:-swiftc}" -o "$T/t" macos/Runner/ReportNames.swift "$T/Tests.swift" "$T/main.swift"
"$T/t"
