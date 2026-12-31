import Foundation
import XCTest
@testable import SpinRack

/// LCS beside everything else on a Mac: notifications, coming back after a crash, opening a
/// comic from Finder, backups.
final class NeighborTests: XCTestCase {
    private var tmp: URL!
    private var defaults: UserDefaults!
    private let suite = "neighbor-tests"

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("neighbor-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tmp)
        defaults.removePersistentDomain(forName: suite)
    }

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    // MARK: new devices

    func testOnlySpinRacksCountAsDevices() throws {
        let seen = try JSONDecoder().decode(SeenDevices.self, from: Data("""
        {"devices":[
          {"id":"a","name":"iPad","user_agent":"Dart/3.11"},
          {"id":"b","name":"Dart/3.11","user_agent":"Dart/3.11"},
          {"id":"me","name":"Mac","user_agent":"Dart/3.11"},
          {"id":"ua:1","name":"Safari","user_agent":"Mozilla"},
          {"id":"c","name":"curl","user_agent":"curl"},
          {"id":"claude-lcs","name":"Claude","user_agent":"Go"}]}
        """.utf8))
        XCTAssertEqual(seen.readers(own: "me").map(\.id), ["a", "b"])
        XCTAssertEqual(seen.readers(own: "me").map(\.name), ["iPad", "SpinRack"])
    }

    func testADeviceIsToldOnce() {
        var n = DeviceNotices()
        let a = (id: "a", name: "iPad"), b = (id: "b", name: "iPhone"), c = (id: "c", name: "iPad")
        XCTAssertEqual(n.new([a], watched: false).map(\.id), [], "here before LCS looked")
        XCTAssertEqual(n.new([a, b], watched: false).map(\.id), ["b"])
        XCTAssertEqual(n.new([a, b], watched: false).map(\.id), [])
        XCTAssertEqual(n.new([a, b, c], watched: true).map(\.id), [], "the window shows it")
        // Gone from the server's list and back, after a restart of LCS.
        var later = DeviceNotices(known: n.known)
        XCTAssertEqual(later.new([a], watched: false).map(\.id), [])
        XCTAssertEqual(later.new([a, b, c], watched: false).map(\.id), [])
        // The first one ever is news.
        var first = DeviceNotices()
        _ = first.new([], watched: false)
        XCTAssertEqual(first.new([a], watched: false).map(\.id), ["a"])
    }

    // MARK: since when a folder is away

    func testAFolderRemembersWhenItWasLastThere() {
        var t = FolderTimes(defaults: defaults)
        t.note([("/a", true, nil), ("/nas", true, at(0))], at: at(1))
        XCTAssertEqual(t.seen["/nas"], at(0).timeIntervalSince1970, "a share: when it last said something")
        t.note([("/a", true, nil), ("/nas", true, at(4))], at: at(5))
        XCTAssertEqual(t.seen["/a"], at(1).timeIntervalSince1970, "written seldom")
        t.note([("/a", true, nil), ("/nas", false, at(6))], at: at(7))
        XCTAssertEqual(t.away, ["/nas": at(7).timeIntervalSince1970])
        XCTAssertEqual(t.seen["/nas"], at(6).timeIntervalSince1970)
        t.note([("/a", true, nil), ("/nas", false, at(6))], at: at(30))
        XCTAssertEqual(t.away["/nas"], at(7).timeIntervalSince1970, "since the first time")

        // LCS is opened again: still away since then.
        t = FolderTimes(defaults: defaults)
        t.note([("/a", false, nil), ("/nas", false, nil)], at: at(60))
        XCTAssertEqual(t.away["/nas"], at(7).timeIntervalSince1970)
        XCTAssertEqual(t.away["/a"], at(60).timeIntervalSince1970)
        XCTAssertEqual(t.seen["/a"], at(30).timeIntervalSince1970, "not seen since LCS was closed")

        // Back, and a folder that was removed.
        t.note([("/nas", true, nil)], at: at(70))
        XCTAssertEqual(t.away, [:])
        XCTAssertEqual(Array(t.seen.keys), ["/nas"])
    }

    // MARK: problems

    func testAFolderIsToldOnceAfterTenMinutes() {
        var p = ProblemNotices()
        let away = ProblemNotices.Facts(offline: ["/Volumes/Media/Comics"])
        var r = p.look(away, now: at(0))
        XCTAssertEqual(r.tell, [])
        XCTAssertEqual(r.next, at(10))
        XCTAssertEqual(p.look(away, now: at(9)).tell, [])
        r = p.look(away, now: at(10))
        XCTAssertEqual(r.tell.map(\.title), ["A comics folder is offline"])
        XCTAssertTrue(r.tell[0].body.contains("“Comics”"))
        XCTAssertNil(r.next, "nothing to wait for")
        for m in [11.0, 60, 600] { XCTAssertEqual(p.look(away, now: at(m)).tell, []) }
        // LCS was opened again meanwhile.
        var later = ProblemNotices(told: p.told)
        XCTAssertEqual(later.look(away, now: at(700)).tell, [])
        XCTAssertEqual(later.look(away, now: at(800)).tell, [])
        // Back, and away again: that is another problem.
        XCTAssertEqual(later.look(.init(), now: at(801)).over, ["folder:/Volumes/Media/Comics"])
        XCTAssertEqual(later.look(away, now: at(802)).tell, [])
        XCTAssertEqual(later.look(away, now: at(812)).tell.count, 1)
    }

    func testAShortAbsenceAndASleepAreNoProblem() {
        var p = ProblemNotices()
        let away = ProblemNotices.Facts(offline: ["/a"])
        _ = p.look(away, now: at(0))
        _ = p.look(.init(), now: at(9))
        XCTAssertEqual(p.look(away, now: at(11)).tell, [])
        p.woke()
        XCTAssertEqual(p.look(away, now: at(500)).tell, [])
        XCTAssertEqual(p.look(away, now: at(510)).tell.count, 1)
    }

    func testAServerThatKeepsStoppingIsToldAtTheThirdStop() {
        var p = ProblemNotices()
        XCTAssertEqual(p.look(.init(server: "crash", stops: 1), now: at(0)).tell, [])
        XCTAssertEqual(p.look(.init(stops: 1), now: at(1)).tell, [])
        XCTAssertEqual(p.look(.init(server: "crash", stops: 2), now: at(5)).tell, [])
        let r = p.look(.init(server: "crash", stops: 3), now: at(9))
        XCTAssertEqual(r.tell.map(\.body), ["The server keeps stopping. Open LCS to see why."])
        // It is up for a moment, and stops again.
        XCTAssertEqual(p.look(.init(stops: 3), now: at(10)).over, [])
        XCTAssertEqual(p.look(.init(server: "crash", stops: 4), now: at(11)).tell, [])
        // An hour without a stop.
        XCTAssertEqual(p.look(.init(stops: 4), now: at(72)).over, [ProblemNotices.serverKey])
    }

    func testOneNotificationForEachProblem() {
        var p = ProblemNotices()
        let f = ProblemNotices.Facts(offline: ["/a", "/b"], server: "port")
        _ = p.look(f, now: at(0))
        let r = p.look(f, now: at(10))
        XCTAssertEqual(r.tell.map(\.key), ["folder:/a", "folder:/b", "server"])
        XCTAssertEqual(r.tell[2].body, "Another app uses LCS’s port. Open LCS to use a free one.")
        XCTAssertEqual(p.look(.init(offline: ["/b"]), now: at(11)).over, ["folder:/a", "server"])
    }

    // MARK: new comics

    private func arrived(_ comics: Int, _ names: [String], of count: Int? = nil, latest: Int64 = 10) -> Arrived {
        Arrived(comics: comics, series: names.map { .init(id: $0, name: $0, comics: 1, comic_id: "c", title: "\($0) #12") },
                series_count: count ?? names.count, latest: latest)
    }

    func testWordsForNewComics() {
        XCTAssertEqual(arrived(1, ["Saga"]).title, "New comic")
        XCTAssertEqual(arrived(1, ["Saga"]).body, "Saga #12")
        XCTAssertEqual(arrived(3, ["Saga"]).title, "3 new comics")
        XCTAssertEqual(arrived(3, ["Saga"]).body, "Saga")
        XCTAssertEqual(arrived(3, ["Saga", "Batman"]).body, "Saga and Batman")
        XCTAssertEqual(arrived(3, ["Saga", "Batman", "Bone"]).body, "Saga, Batman and Bone")
        XCTAssertEqual(arrived(9, ["Saga", "Batman", "Bone", "X", "Y"], of: 7).body, "Saga, Batman and 5 more series")
    }

    func testReadsTheServersAnswer() throws {
        let json = #"{"comics":2,"series":[{"id":"s","name":"Saga","comics":2,"comic_id":"c","title":"Saga #1"}],"series_count":1,"latest":5}"#
        XCTAssertEqual(try JSONDecoder().decode(Arrived.self, from: Data(json.utf8)).body, "Saga")
    }

    func testNewComicsAreGroupedAndNotToldTwice() throws {
        var a = ArrivalNotices()
        a.caughtUp(to: 5) // the first look only says where to begin
        XCTAssertEqual(a.due(now: at(0)), at(1))
        XCTAssertFalse(a.tells(arrived(0, [], latest: 5), now: at(1)))
        XCTAssertTrue(a.tells(arrived(2, ["Saga"], latest: 7), now: at(1)))
        XCTAssertFalse(a.tells(arrived(2, ["Saga"], latest: 7), now: at(2)), "nothing came since")
        XCTAssertEqual(a.seen, 5, "unread, so the next one says all of them")
        XCTAssertEqual(a.due(now: at(3)), at(31))
        a = try JSONDecoder().decode(ArrivalNotices.self, from: JSONEncoder().encode(a))
        XCTAssertTrue(a.tells(arrived(3, ["Saga"], latest: 9), now: at(31)))
        a.caughtUp() // read
        XCTAssertEqual(a.seen, 9)
        XCTAssertNil(a.told)
        XCTAssertEqual(a.due(now: at(90)), at(91))
    }

    // MARK: back after a crash

    func testItStopsComingBackWhenItCrashesEachTime() throws {
        let app = tmp.appendingPathComponent("Test.app")
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let bundle = try XCTUnwrap(Bundle(path: app.path))
        XCTAssertEqual(Reopening.app(bundle, defaults, now: at(0)), app.path)
        for m in [0.0, 1, 2] {
            XCTAssertNotNil(Reopening.app(bundle, defaults, now: at(m)))
            Reopening.count(defaults, now: at(m))
        }
        XCTAssertNil(Reopening.app(bundle, defaults, now: at(3)))
        XCTAssertNotNil(Reopening.app(bundle, defaults, now: at(13)))
    }

    func testTheWindowComesBackOnlyWhenItWasOpen() {
        XCTAssertFalse(Reopening.windowWasOpen(defaults))
        Reopening.windowIs(open: true, defaults)
        XCTAssertTrue(Reopening.windowWasOpen(defaults))
    }

    // MARK: a comic from Finder

    func testReadsWhatTheHelperSays() {
        XCTAssertEqual(ComicUnpacker.pages("12/40").map { [$0.0, $0.1] }, [12, 40])
        for s in ["", "12", "12/0", "a/b", "1/2/3", "/4"] { XCTAssertNil(ComicUnpacker.pages(s)) }
        guard case .success("{}") = ComicUnpacker.answer(last: "{}", status: 0) else { return XCTFail() }
        func failure(_ last: String, _ status: Int32) -> String? {
            if case .failure(let e) = ComicUnpacker.answer(last: last, status: status) { return e.errorDescription }
            return nil
        }
        XCTAssertEqual(failure("The file is damaged.", 1), "The file is damaged.")
        XCTAssertEqual(failure("12/40", 2), "LCS couldn’t open this file.")
        XCTAssertEqual(failure("", 9), "LCS couldn’t open this file.")
        var lines = ComicUnpacker.Lines()
        XCTAssertEqual(lines.add(Data("1/2\n2".utf8)), ["1/2"])
        XCTAssertEqual(lines.add(Data("/2\n{\"a\":1}\n".utf8)), ["2/2", "{\"a\":1}"])
        XCTAssertEqual(lines.last, "{\"a\":1}")
    }

    private func helper(_ script: String) throws -> URL {
        let f = tmp.appendingPathComponent("helper.sh")
        try ("#!/bin/sh\n" + script).write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        return f
    }

    @MainActor
    func testUnpacksWithTheHelper() async throws {
        let exe = try helper("printf '1/2\\n2/2\\n'; printf '{\"args\":\"%s\"}\\n' \"$*\"\n")
        let unpacker = ComicUnpacker()
        var seen: [Int] = []
        let said: Result<String, ComicUnpacker.Failure> = await withCheckedContinuation { c in
            unpacker.unpack(exe, path: "/a b.cbz", into: "/out") { n, _ in seen.append(n) } done: { c.resume(returning: $0) }
        }
        XCTAssertEqual(seen, [1, 2])
        XCTAssertEqual(try said.get(), #"{"args":"-unpack /a b.cbz /out"}"#)
    }

    @MainActor
    func testCancelEndsTheHelper() async throws {
        let exe = try helper("echo 1/9\nexec sleep 30\n")
        let unpacker = ComicUnpacker()
        let from = Date()
        let said: Result<String, ComicUnpacker.Failure> = await withCheckedContinuation { c in
            unpacker.unpack(exe, path: "a", into: "b") { _, _ in unpacker.stop() } done: { c.resume(returning: $0) }
        }
        XCTAssertThrowsError(try said.get())
        XCTAssertLessThan(Date().timeIntervalSince(from), 10)
    }

    // MARK: backups

    func testCoversAndDownloadsStayOutOfTimeMachine() throws {
        OutOfBackups.keep(in: tmp)
        for name in OutOfBackups.folders {
            let v = try tmp.appendingPathComponent(name).resourceValues(forKeys: [.isExcludedFromBackupKey])
            XCTAssertEqual(v.isExcludedFromBackup, true, name)
        }
    }
}
