#!/bin/sh
# Tries ProblemReport.swift and StartOver.swift (the problem report's log and facts, low disk
# space, Start Over) without Xcode or the app, on a Mac or on Linux with Swift: runs
# ProblemToolsTests as a small program.
set -eu
cd "$(dirname "$0")/.."
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
sed -e '/^import XCTest/s/XCTest/Foundation/' -e '/^@testable/d' macos/RunnerTests/ProblemToolsTests.swift >"$T/Tests.swift"
{
	cat <<'M'
import Foundation
var bad = 0
class XCTestCase {}
func check(_ ok: Bool, _ what: String, _ line: UInt) { if !ok { bad += 1; print("line \(line): \(what)") } }
func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, _ m: String = "", line: UInt = #line) {
    do { let a = try a(), b = try b(); check(a == b, "got \(a)\nwant \(b) \(m)", line) } catch { check(false, "\(error)", line) }
}
func XCTAssertTrue(_ a: Bool, _ m: String = "", line: UInt = #line) { check(a, "false \(m)", line) }
func XCTAssertFalse(_ a: Bool, _ m: String = "", line: UInt = #line) { check(!a, "true \(m)", line) }
func XCTAssertNil(_ a: Any?, _ m: String = "", line: UInt = #line) { check(a == nil, "not nil \(m)", line) }
func XCTAssertNotNil(_ a: Any?, _ m: String = "", line: UInt = #line) { check(a != nil, "nil \(m)", line) }
let t = ProblemToolsTests()
M
	sed -n 's/^    func \(test[A-Za-z]*\)() throws {.*/try t.\1()/p; s/^    func \(test[A-Za-z]*\)() {.*/t.\1()/p' macos/RunnerTests/ProblemToolsTests.swift
	echo 'print(bad == 0 ? "PASS" : "FAIL: \(bad)"); exit(bad == 0 ? 0 : 1)'
} >"$T/main.swift"
"${SWIFTC:-swiftc}" -o "$T/t" macos/Runner/ProblemReport.swift macos/Runner/StartOver.swift "$T/Tests.swift" "$T/main.swift"
"$T/t"
