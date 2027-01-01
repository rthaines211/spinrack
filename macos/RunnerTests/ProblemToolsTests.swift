import XCTest
@testable import SpinRack

/// Also run by tools/check_problem_tools.sh, without Xcode.
final class ProblemToolsTests: XCTestCase {
    private func dir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("tools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func write(_ s: String, _ u: URL) throws {
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: u)
    }

    // MARK: the log

    func testTheAppWritesTheServersClock() {
        let at = Date(timeIntervalSince1970: 1_798_747_501) // 2026-12-31T20:05:01Z
        XCTAssertEqual(ProblemReport.stamp(at, zone: TimeZone(secondsFromGMT: -5 * 3600)!), "2026/12/31 15:05:01")
        let lines = ["2026/12/31 15:05:00 scan: done", ProblemReport.stamp(at, zone: TimeZone(secondsFromGMT: -5 * 3600)!) + " [app] helper stopped",
                     "2026/12/31 15:05:02 stopping"]
        XCTAssertEqual(lines.sorted(), lines)
    }

    func testAFreshLogGoesOnInTheOlderOne() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let log = d.appendingPathComponent("helper.log"), old = d.appendingPathComponent("helper.log.1")
        try write((1...500).map { "old \($0)\n\n" }.joined(), old)
        try write("new 1\nnew 2\nnew 3\n", log)
        let got = ProblemReport.lastLines(200, of: log, older: old)
        XCTAssertEqual(got.count, 200)
        XCTAssertEqual(got.first, "old 304")
        XCTAssertEqual(Array(got.suffix(4)), ["old 500", "new 1", "new 2", "new 3"])
        // A full one needs no other.
        try write((1...500).map { "new \($0)\n" }.joined(), log)
        XCTAssertEqual(ProblemReport.lastLines(200, of: log, older: old).first, "new 301")
        // Neither has to be there.
        let none = d.appendingPathComponent("none")
        XCTAssertEqual(ProblemReport.lastLines(200, of: none, older: old).count, 200)
        XCTAssertEqual(ProblemReport.lastLines(200, of: none, older: none), [])
    }

    func testOnlyTheEndOfALongLogIsRead() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let log = d.appendingPathComponent("helper.log")
        try write((1...60_000).map { "a line that is long enough \($0)\n" }.joined(), log)
        let got = ProblemReport.lastLines(200, of: log, older: d)
        XCTAssertEqual(got.count, 200)
        XCTAssertEqual(got.last, "a line that is long enough 60000")
        XCTAssertEqual(got.first, "a line that is long enough 59801")
    }

    /// A crash lists everything the server did: what led to it must still be in the report.
    func testACrashDoesntPushOutWhatLedToIt() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let log = d.appendingPathComponent("helper.log")
        let list = (1...300).map { "goroutine \($0) [select]:\nmain.work()\n\t/src/main.go:\($0)\n" }.joined(separator: "\n")
        try write("2026/12/31 15:00:00 opening Batman 001.cbz\nfatal error: out of memory\n\n\(list)2026/12/31 15:00:01 [app] helper exited with status 2\n", log)
        let got = ProblemReport.lastLines(200, of: log, older: d.appendingPathComponent("none"))
        XCTAssertEqual(got, ["2026/12/31 15:00:00 opening Batman 001.cbz", "fatal error: out of memory",
                             "goroutine 1 [select]:", "main.work()", "\t/src/main.go:1",
                             "(897 more lines of what the server was doing)", "2026/12/31 15:00:01 [app] helper exited with status 2"])
    }

    // MARK: this Mac

    func testFacts() {
        let at = Date(timeIntervalSince1970: 1_798_747_501)
        let all = ProblemReport.Facts(chip: "Apple M4", memory: 16 << 30, free: 12_345_000_000, series: 1800, issues: 24_000,
                                      libraryFile: 85_000_000, lastScan: at)
        XCTAssertEqual(all.lines, ["Chip: Apple M4", "Memory: 16 GB", "Free space: 12.3 GB", "Series: 1800",
                                   "Library size: 24000 issues, library file 85 MB", "Last scan: \(ProblemReport.stamp(at))"])
        let none = ProblemReport.Facts(memory: 8 << 30)
        XCTAssertEqual(none.lines, ["Chip: unknown", "Memory: 8 GB", "Free space: unknown", "Series: unknown",
                                    "Library size: issues unknown, no library file", "Last scan: unknown"])
    }

    func testTheLibrarysSizeHasWhatIsStillBesideIt() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let db = d.appendingPathComponent("gutter.db")
        XCTAssertNil(ProblemReport.size(of: db))
        try write("12345", db)
        XCTAssertEqual(ProblemReport.size(of: db), 5)
        try write("123", d.appendingPathComponent("gutter.db-wal"))
        XCTAssertEqual(ProblemReport.size(of: db), 8)
    }

    func testLowSpace() {
        func warns(_ free: Int64?, library: Int64 = 0, warned: Bool = false) -> Bool {
            DiskSpace.warning(free: free, library: library, warned: warned) != nil
        }
        XCTAssertFalse(warns(nil))
        XCTAssertFalse(warns(1_000_000_000))
        XCTAssertTrue(warns(999_999_999))
        XCTAssertTrue(warns(0))
        XCTAssertTrue(warns(1_400_000_000, warned: true))
        XCTAssertFalse(warns(1_500_000_000, warned: true))
        XCTAssertTrue(warns(3_000_000_000, library: 2_000_000_000), "a big library needs its own size again")
        XCTAssertEqual([0, 640_000_000, 999_999_999, 1_000_000_000, 1_250_000_000, 245_900_000_000].map(DiskSpace.words),
                       ["0 MB", "640 MB", "999 MB", "1 GB", "1.2 GB", "245 GB"])
    }

    // MARK: starting over

    private func settings(_ name: String) -> UserDefaults {
        let d = UserDefaults(suiteName: name)!
        d.set(18081, forKey: "port")
        d.set(true, forKey: "flutter.mac_first_run_done")
        d.set([Data([1, 2])], forKey: "folderBookmarks")
        d.set(true, forKey: "SUEnableAutomaticChecks")
        d.set("test-service", forKey: "keychainService")
        return d
    }

    func testStartOverKeepsACopyOfEverything() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let name = "lcs-tests-\(UUID().uuidString)", defaults = settings(name)
        defer { defaults.removePersistentDomain(forName: name) }
        let support = d.appendingPathComponent("SpinRack")
        for f in ["gutter.db", "gutter.db-wal", "config.yaml", "helper.pid", "lcs.lock", "device_keys.json", "covers/a/1.jpg", "db-backups/x.db"] {
            try write(f, support.appendingPathComponent(f))
        }
        let start = StartOver(support: support, defaults: defaults, domain: name)
        start.runIfAsked()
        XCTAssertEqual(defaults.integer(forKey: "port"), 18081, "not asked for")

        defaults.set(true, forKey: StartOver.askedKey)
        XCTAssertFalse(StartOver.hasCopies(support))
        start.runIfAsked(now: Date(timeIntervalSince1970: 1_798_747_501))
        XCTAssertNil(defaults.string(forKey: StartOver.failedKey))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: support.path).sorted(), ["Before Starting Over", "device_keys.json", "helper.pid", "lcs.lock"])
        XCTAssertTrue(StartOver.hasCopies(support))
        let copies = support.appendingPathComponent(StartOver.copies)
        let copy = copies.appendingPathComponent(try FileManager.default.contentsOfDirectory(atPath: copies.path)[0])
        for f in ["gutter.db", "gutter.db-wal", "config.yaml", "covers/a/1.jpg", "db-backups/x.db"] {
            XCTAssertEqual(try String(contentsOf: copy.appendingPathComponent(f), encoding: .utf8), f)
        }
        let kept = try PropertyListSerialization.propertyList(from: Data(contentsOf: copy.appendingPathComponent("settings.plist")), format: nil) as? [String: Any]
        XCTAssertEqual(kept?["port"] as? Int, 18081)
        XCTAssertNil(defaults.object(forKey: "port"))
        XCTAssertNil(defaults.object(forKey: "folderBookmarks"))
        XCTAssertNil(defaults.object(forKey: "flutter.mac_first_run_done"), "first run shows again")
        XCTAssertTrue(defaults.bool(forKey: "SUEnableAutomaticChecks"))
        XCTAssertTrue(defaults.bool(forKey: "migratedFromLCS"), "or the older app's folders come back")
        XCTAssertEqual(defaults.string(forKey: "keychainService"), "test-service")

        // Not again at the next start, and a second time keeps both copies.
        try write("new", support.appendingPathComponent("gutter.db"))
        start.runIfAsked()
        XCTAssertTrue(FileManager.default.fileExists(atPath: support.appendingPathComponent("gutter.db").path))
        try start.run(now: Date(timeIntervalSince1970: 1_798_750_000))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: copies.path).count, 2)
    }

    func testAStartOverThatFailsChangesNothing() throws {
        let d = try dir(); defer { try? FileManager.default.removeItem(at: d) }
        let name = "lcs-tests-\(UUID().uuidString)", defaults = settings(name)
        defer { defaults.removePersistentDomain(forName: name) }
        let support = d.appendingPathComponent("SpinRack")
        try write("db", support.appendingPathComponent("gutter.db"))
        try write("in the way", support.appendingPathComponent(StartOver.copies)) // a file where the folder goes
        defaults.set(true, forKey: StartOver.askedKey)
        StartOver(support: support, defaults: defaults, domain: name).runIfAsked()
        XCTAssertNotNil(defaults.string(forKey: StartOver.failedKey))
        XCTAssertFalse(defaults.bool(forKey: StartOver.askedKey))
        XCTAssertEqual(defaults.integer(forKey: "port"), 18081)
        XCTAssertTrue(FileManager.default.fileExists(atPath: support.appendingPathComponent("gutter.db").path))
    }
}
