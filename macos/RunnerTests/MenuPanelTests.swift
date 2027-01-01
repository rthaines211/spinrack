import XCTest
@testable import SpinRack

/// The words, numbers and colours of the menu bar panel. Foundation only, so this file also
/// runs on Linux with ShopPalette.swift and PanelFacts.swift.
final class MenuPanelTests: XCTestCase {
    private let us = Locale(identifier: "en_US")
    private var utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    private func status(_ s: [String: Any]) -> PanelStatus {
        PanelStatus(["folders": [["path": "/Users/me/Comics", "online": true, "hasComics": true]], "port": 8081].merging(s) { $1 })
    }

    private func facts(_ devices: String = "[]") throws -> NowFacts {
        try JSONDecoder().decode(NowFacts.self, from: Data("""
        {"devices":\(devices),"series":214,"folders":[{"path":"/Volumes/LongBox","series":152}],
         "just_in":[{"id":"s1","name":"Saga"}],
         "pages":[{"date":"2026-12-30","pages":40},{"date":"2026-12-31","pages":32}],"review":5}
        """.utf8))
    }

    // MARK: colours

    /// What `ShopColors` gives: light sign, dark sign, dark accent and what goes on it
    /// (test/config/menu_panel_words_test.dart keeps them true).
    func testColoursAreTheWindows() {
        let table: [(String, UInt32, UInt32, UInt32, UInt32)] = [
            ("electric", 0x0060C2, 0x004F9E, 0x61B0FF, 0x111111),
            ("comic-red", 0xC40A00, 0xA50900, 0xFF8D87, 0x111111),
            ("violet", 0x9711DA, 0x7C0EB4, 0xD593F6, 0x111111),
            ("amber", 0x7F5C00, 0x664A00, 0xFFB800, 0x111111),
            ("green", 0x186E2E, 0x155D27, 0x30D158, 0x111111),
            ("cobalt", 0x0047AB, 0x0047AB, 0x73ADFF, 0x111111),
            ("navy", 0x1E3A8A, 0x1E3A8A, 0x96ABE8, 0x111111),
        ]
        for (name, sign, darkSign, accent, onAccent) in table {
            let a = ShopPalette.accent(preset: name, hex: nil)
            let light = ShopPalette(dark: false, accent: a), dark = ShopPalette(dark: true, accent: a)
            XCTAssertEqual(light.sign.hex, sign, name)
            XCTAssertEqual(light.accent.hex, sign, name)
            XCTAssertEqual(dark.sign.hex, darkSign, name)
            XCTAssertEqual(dark.accent.hex, accent, name)
            XCTAssertEqual(dark.onAccent.hex, onAccent, name)
        }
    }

    func testEveryAccentReads() {
        for name in ["electric", "comic-red", "violet", "amber", "green", "cobalt", "navy"] {
            let a = ShopPalette.accent(preset: name, hex: nil)
            for dark in [false, true] {
                let p = ShopPalette(dark: dark, accent: a)
                XCTAssertGreaterThanOrEqual(ShopPalette.onSign.contrast(p.sign), 4.5, name)
                XCTAssertGreaterThanOrEqual(p.onAccent.contrast(p.accent), 4.5, name)
                XCTAssertGreaterThanOrEqual(p.tx.contrast(p.card), 4.5, name)
                XCTAssertGreaterThanOrEqual(p.t2.contrast(p.well), 4.5, name)
                XCTAssertGreaterThanOrEqual(p.warn.contrast(p.card), 4.5, name)
            }
        }
    }

    /// The Mac's Increase Contrast, and the outlines of what can be clicked with and without it.
    func testOutlinesAndIncreaseContrast() {
        for name in ["electric", "comic-red", "violet", "amber", "green", "cobalt", "navy"] {
            let a = ShopPalette.accent(preset: name, hex: nil)
            for dark in [false, true] {
                let p = ShopPalette(dark: dark, accent: a), f = ShopPalette(dark: dark, accent: a, firm: true)
                for on in [\ShopPalette.bg, \.card, \.button] {
                    XCTAssertGreaterThanOrEqual(p.buttonBorder.contrast(p[keyPath: on]), 3, name)
                    XCTAssertGreaterThanOrEqual(f.buttonBorder.contrast(f[keyPath: on]), 4.5, name)
                }
                XCTAssertEqual(f.bg, p.bg)
                XCTAssertGreaterThanOrEqual(f.t2.contrast(f.card), 7, name)
                XCTAssertGreaterThanOrEqual(f.onAccent.contrast(f.accent), 7, name)
                XCTAssertGreaterThanOrEqual(ShopPalette.onSign.contrast(f.sign), 7, name)
                XCTAssertGreaterThan(f.hair.contrast(f.card), p.hair.contrast(p.card))
            }
        }
    }

    func testAccentFollowsSettings() {
        XCTAssertEqual(ShopPalette.accent(preset: nil, hex: nil).hex, 0x0A84FF)
        XCTAssertEqual(ShopPalette.accent(preset: "custom", hex: "12AB34").hex, 0x12AB34)
        XCTAssertEqual(ShopPalette.accent(preset: "custom", hex: "nope").hex, 0x0A84FF)
        XCTAssertEqual(ShopPalette.accent(preset: "gone", hex: nil).hex, 0x0A84FF)
    }

    func testAutomaticFollowsTheMac() throws {
        let name = "app.spinrack.test.\(UUID().uuidString)"
        let saved = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { saved.removePersistentDomain(forName: name) }
        saved.set("automatic", forKey: "flutter.theme_scheme")
        saved.set("Dark", forKey: "AppleInterfaceStyle")
        XCTAssertTrue(ShopPalette(defaults: saved).dark)
        saved.set("Light", forKey: "AppleInterfaceStyle")
        XCTAssertFalse(ShopPalette(defaults: saved).dark)
        // A picked theme stays, whatever the Mac does.
        saved.set("oledBlack", forKey: "flutter.theme_scheme")
        XCTAssertTrue(ShopPalette(defaults: saved).dark)
        saved.set("Dark", forKey: "AppleInterfaceStyle")
        saved.set("sepiaPaper", forKey: "flutter.theme_scheme")
        XCTAssertFalse(ShopPalette(defaults: saved).dark)
    }

    // MARK: the sign

    func testSignSaysWhatDevicesCanDo() {
        let s = status(["state": "running"]).sign
        XCTAssertEqual(s.word, "Open")
        XCTAssertEqual(s.line, "Your devices can read from this Mac.")
        XCTAssertEqual(s.spoken, "Server running")
        XCTAssertEqual(s.buttons.map(\.action), [.stop])
    }

    func testScanCountsSeries() {
        let s = status(["state": "scanning", "scanned": 31, "total": 214]).sign
        XCTAssertEqual(s.line, "31 of 214 series scanned. You can read while it works.")
        XCTAssertEqual(s.progress!, 31.0 / 214, accuracy: 0.001)
        XCTAssertNil(status(["state": "scanning"]).sign.progress)
    }

    func testStoppedOffersStart() {
        let s = status(["state": "stopped"]).sign
        XCTAssertFalse(s.open)
        XCTAssertEqual(s.buttons.map(\.action), [.start])
        XCTAssertEqual(status(["state": "stopped", "folders": [[String: Any]]()]).sign.buttons.map(\.action), [.addFolder])
        XCTAssertEqual(status(["state": "stopped"]).warnings(series: [:]), [])
    }

    func testTakenPortOffersTheFreeOne() {
        let st = status(["state": "stopped", "problem": "port", "suggestedPort": 8082, "detail": "Port 8081 is in use by another app."])
        XCTAssertEqual(st.sign.line, "Another app is using LCS’s port, 8081.")
        XCTAssertEqual(st.sign.buttons, [.init(title: "Use Port 8082", action: .usePort(8082), filled: true)])
        XCTAssertEqual(st.warnings(series: [:]).map(\.title), ["Your devices need the new address"])
    }

    func testAnotherAccountsLCSIsNamed() {
        let st = status(["state": "stopped", "problem": "port", "suggestedPort": 8082, "portHolder": "Sam"])
        XCTAssertEqual(st.sign.line, "LCS already runs in Sam’s account on this Mac.")
        XCTAssertEqual(st.sign.buttons.map(\.action), [.usePort(8082)])
    }

    func testOfflineFolderIsNamedWhileTheOthersAreServed() {
        let folders: [[String: Any]] = [["path": "/Users/me/Comics", "online": true], ["path": "/Volumes/LongBox", "online": false]]
        let st = status(["state": "running", "problem": "offline", "folders": folders])
        XCTAssertEqual(st.sign.line, "Your devices can read from your other folder.")
        let w = st.warnings(series: ["/Volumes/LongBox": 152])
        XCTAssertEqual(w.map(\.title), ["LongBox is offline"])
        XCTAssertEqual(w[0].line, "Connect the drive. Its 152 series stay listed, and your reading places are kept.")
        XCTAssertEqual(w[0].button?.action, .retry)
    }

    /// Today's menu had both here: Stop also ends the waiting.
    func testOnlyFolderOfflineOffersStopAndRetry() {
        let st = status(["state": "offline", "problem": "offline", "folders": [["path": "/Volumes/LongBox", "online": false]]])
        XCTAssertEqual(st.sign.buttons.map(\.action), [.stop, .retry])
        XCTAssertFalse(st.sign.open)
    }

    func testCrashAndOtherStopsLeadToTheLogs() {
        let crash = status(["state": "stopped", "problem": "crash", "detail": "Server exited (1); restarting in 2s. See logs."])
        XCTAssertEqual(crash.warnings(series: [:]).map(\.button?.action), [.showLogs])
        let gaveUp = status(["state": "stopped", "problem": "crash", "gaveUp": true, "detail": "Server exited (1)."])
        XCTAssertEqual(gaveUp.warnings(series: [:]).map(\.button?.action), [.openServer], "not: it starts again by itself")
        let other = status(["state": "stopped", "problem": "other", "detail": "Can't read the server password from the keychain."])
        XCTAssertEqual(other.warnings(series: [:]).map(\.line), ["Can't read the server password from the keychain."])
        let keychain = status(["state": "stopped", "problem": "password", "detail": "x"])
        XCTAssertEqual(keychain.warnings(series: [:]).map(\.button?.action), [.openServer], "a new password is made there")
    }

    func testAFullDiskAndABlockedKeyAreSaidWhileItServes() {
        let w = status(["state": "running", "lowSpace": "640 MB", "keyBlocked": true]).warnings(series: [:])
        XCTAssertEqual(w.map(\.title), ["This Mac’s disk is almost full", "LCS can’t use your ComicVine key"])
        XCTAssertEqual(w[0].line, "640 MB free. Once it’s full, LCS can’t save reading places or matches.")
        XCTAssertEqual(w.map(\.button?.action), [.openServer, .openServer])
        XCTAssertEqual(status(["state": "running", "keyBlocked": false]).warnings(series: [:]), [])
    }

    // MARK: devices

    private let now = "2026-12-31T18:00:00Z"

    private func device(_ id: String, _ name: String, ua: String = "Dart/3.11 (dart:io)", seen: String = "2026-12-31T17:59:00Z",
                        read: String = "null") -> String {
        #"{"id":"\#(id)","name":"\#(name)","user_agent":"\#(ua)","last_seen":"\#(seen)","read":\#(read)}"#
    }

    private func read(_ at: String, reading: Bool = true) -> String {
        #"{"comic_id":"c1","title":"Saga #12","page":27,"total":52,"reading":\#(reading),"at":"\#(at)"}"#
    }

    func testWhoIsReading() throws {
        let f = try facts("[" + [
            device("a", "iPhone", read: read("2026-12-31T17:40:00.123456789Z", reading: false)),
            device("b", "iPad", read: read("2026-12-31T17:58:00Z")),
            device("me", "Mac"),
            device("c", "Dart/3.11 (dart:io)"),
            device("ua:1", "Safari", ua: "Safari"), device("claude-lcs", "Claude"), device("", "x"),
            device("old", "iPad", seen: "2026-11-01T00:00:00Z"),
        ].joined(separator: ",") + "]")
        let d = PanelWords.devices(f, own: "me", now: at(now), serving: true)
        XCTAssertEqual(d.map(\.id).first, "b")
        XCTAssertEqual(Set(d.map(\.id)), ["a", "b", "c", "me"])
        XCTAssertEqual(d.first { $0.id == "me" }?.name, "This Mac")
        XCTAssertEqual(d.first { $0.id == "c" }?.name, "SpinRack")
        XCTAssertEqual(d.first { $0.id == "a" }?.kind, .phone)
        XCTAssertEqual(d.filter(\.reading).map(\.percent), [52])
        XCTAssertNotNil(d.first { $0.id == "a" }?.readAt)
    }

    /// Also when the last answer is an old one: the server stopped, or was too busy to answer.
    func testReadingEndsAfterFiveMinutesAndWithTheServer() throws {
        let f = try facts("[" + device("b", "iPad", read: read("2026-12-31T17:58:00Z")) + "]")
        func reading(_ now: String, serving: Bool = true) -> Bool {
            PanelWords.devices(f, own: nil, now: at(now), serving: serving)[0].reading
        }
        XCTAssertTrue(reading("2026-12-31T18:02:00Z"))
        XCTAssertFalse(reading("2026-12-31T18:03:01Z"))
        XCTAssertFalse(reading("2026-12-31T18:00:00Z", serving: false))
    }

    // MARK: folders and scans

    func testFolderLines() throws {
        let st = status(["folders": [["path": "/Volumes/LongBox", "online": false, "hasComics": NSNull()],
                                     ["path": "/Users/me/New", "online": true, "hasComics": false]] as [[String: Any]]])
        let f = PanelWords.folders(st, try facts())
        XCTAssertEqual(f.map(\.name), ["LongBox", "New"])
        XCTAssertEqual(f.map(\.line), ["152 series, on a drive", "No comics in it yet, on this Mac"])
    }

    func testAFolderLCSMayNotReadSaysSo() throws {
        let st = status(["state": "running", "folders": [["path": "/Users/me/Comics", "online": true, "hasComics": false,
                                                          "denied": "privacy"]] as [[String: Any]]])
        XCTAssertEqual(PanelWords.folders(st, nil).map(\.line), ["LCS isn’t allowed to read it"])
        let w = st.warnings(series: [:])
        XCTAssertEqual(w.map(\.title), ["LCS can’t read Comics"])
        XCTAssertEqual(w.first?.button?.action, .openServer)
    }

    func testALostShareReconnects() {
        func one(_ f: [String: Any]) -> PanelStatus {
            status(["state": "offline", "problem": "offline",
                    "folders": [["path": "/Volumes/NAS", "online": false, "share": true].merging(f) { $1 }]])
        }
        XCTAssertEqual(one([:]).sign.buttons.map(\.title), ["Stop", "Reconnect"])
        XCTAssertEqual(one([:]).warnings(series: [:]).first?.button?.title, "Reconnect")
        XCTAssertEqual(one(["why": "unreachable"]).warnings(series: ["/Volumes/NAS": 9]).first?.line,
                       "Your Mac can’t reach it. Check that it’s on. Its 9 series stay listed, and your reading places are kept.")
        XCTAssertNil(one(["connecting": true]).warnings(series: [:]).first?.button)
        XCTAssertEqual(one(["connecting": true]).sign.buttons.map(\.title), ["Stop"])
    }

    func testScanLine() throws {
        func line(_ json: String) throws -> String? { try JSONDecoder().decode(ScanFacts.self, from: Data(json.utf8)).line }
        XCTAssertEqual(try line(#"{"new_count":4,"removed_count":1}"#), "4 new series, 1 removed")
        XCTAssertEqual(try line(#"{"new_count":0,"removed_count":2}"#), "2 series removed")
        XCTAssertNil(try line(#"{"new_count":0,"removed_count":0,"found":null}"#))
        let found = { (a: Int, b: Int, c: Int, d: Int) in
            #"{"found":{"new_series":\#(a),"new_issues":\#(b),"removed_series":\#(c),"removed_issues":\#(d)}}"#
        }
        XCTAssertEqual(try line(found(4, 90, 0, 0)), "4 new series")
        XCTAssertEqual(try line(found(0, 1, 0, 0)), "1 new comic")
        XCTAssertEqual(try line(found(0, 3, 0, 2)), "3 new comics, 2 removed")
        XCTAssertEqual(try line(found(0, 0, 0, 1)), "1 comic removed")
        XCTAssertEqual(try line(found(0, 0, 0, 0)), "Nothing new")
    }

    /// Go's zero time is a scan that never was.
    func testNoScanYet() {
        XCTAssertNil(PanelWords.date("0001-01-01T00:00:00Z"))
        XCTAssertNil(PanelWords.date(nil))
        XCTAssertEqual(PanelWords.date("2026-12-31T18:12:03.5-08:00"), at("2026-12-31T18:12:03-08:00"))
    }

    // MARK: the rest

    func testUptime() {
        let n = at(now)
        func up(_ s: TimeInterval) -> String { PanelWords.uptime(.running, since: n.addingTimeInterval(-s), stopped: nil, now: n) }
        XCTAssertEqual(up(20), "Up for less than a minute")
        XCTAssertEqual(up(60), "Up for 1 minute")
        XCTAssertEqual(up(7300), "Up for 2 hours")
        XCTAssertEqual(up(3 * 86400 + 5), "Up for 3 days")
        func stopped(_ s: String?) -> String {
            PanelWords.uptime(.stopped, since: n, stopped: s.map(at), now: n, calendar: utc, locale: us)
                .replacingOccurrences(of: "\u{202F}", with: " ")
        }
        XCTAssertEqual(stopped("2026-12-31T06:20:00Z"), "Stopped at 6:20 AM")
        XCTAssertEqual(stopped("2026-12-28T06:20:00Z"), "Stopped Dec 28")
        XCTAssertEqual(stopped(nil), "Not running")
    }

    func testWeekEndsToday() throws {
        let w = PanelWords.week(try facts(), locale: us)
        XCTAssertEqual(w.map(\.letter), ["W", "T"])
        XCTAssertEqual(w.map(\.today), [false, true])
        XCTAssertEqual(w.map(\.day), ["Wednesday", "Thursday"])
    }

    func testReviewCounts() {
        XCTAssertNil(PanelWords.review(0))
        XCTAssertEqual(PanelWords.review(1)?.title, "1 series needs a look")
        XCTAssertEqual(PanelWords.review(5)?.title, "5 series need a look")
    }

    /// test/config/server_url_test.dart reads such a code back.
    func testCodeWithPassword() {
        XCTAssertEqual(PanelWords.code(url: "http://192.168.1.20:8081", password: "a b+c&d%é", name: "Sam’s Mac"),
                       "lcs://connect?url=http%3A%2F%2F192.168.1.20%3A8081&password=a%20b%2Bc%26d%25%C3%A9&name=Sam%E2%80%99s%20Mac")
        XCTAssertFalse(PanelWords.code(url: "http://a", password: "b").contains("name"))
    }

    /// The window asks the same (test/config/menu_panel_words_test.dart).
    func testStopAsksWhileSomeoneReads() {
        func device(_ name: String, _ kind: PanelDevice.Kind = .pad, reading: Bool = true) -> PanelDevice {
            PanelDevice(id: name, name: name, kind: kind, lastSeen: Date(), comicID: nil, title: nil,
                        page: 1, total: 20, readAt: Date(), reading: reading)
        }
        XCTAssertNil(PanelWords.stopQuestion([]))
        XCTAssertNil(PanelWords.stopQuestion([device("This Mac", .mac), device("A", reading: false)]))
        XCTAssertEqual(PanelWords.stopQuestion([device("A"), device("This Mac", .mac)]),
                       "Someone is reading on “A”. Pages they haven’t loaded yet won’t open until you start the server again.")
        XCTAssertEqual(PanelWords.stopQuestion([device("A"), device("B")]),
                       "“A” and “B” are being read on. Pages they haven’t loaded yet won’t open until you start the server again.")
        XCTAssertEqual(PanelWords.stopQuestion([device("A"), device("B"), device("C")]),
                       "3 devices are being read on. Pages they haven’t loaded yet won’t open until you start the server again.")
    }

    func testTheAppOnThePortIsNamed() {
        let st = status(["state": "stopped", "problem": "port", "suggestedPort": 8082, "portApp": "Docker Desktop"])
        XCTAssertEqual(st.sign.line, "Docker Desktop is using LCS’s port, 8081.")
    }

    func testASlowStartIsSaid() {
        XCTAssertEqual(status(["state": "starting"]).warnings(series: [:]), [])
        XCTAssertEqual(status(["state": "starting", "slowStart": "silent"]).warnings(series: [:]).map(\.title),
                       ["The server is taking long to start"])
        let ready = status(["state": "starting", "slowStart": "preparing"]).warnings(series: [:])
        XCTAssertEqual(ready.map(\.title), ["LCS is getting your library ready"])
        XCTAssertNil(ready[0].button)
    }
}
