import AppKit
import CoreServices
import Darwin
import Security
import XCTest
@testable import SpinRack

@MainActor
final class ServerSupervisorTests: XCTestCase {
    // Never the real service: tests write a password here and delete it in tearDown.
    private let service = "com.ryanhaines.spinrack.server.tests"
    private var tmp: URL!
    private var suite: String!
    private var defaults: UserDefaults!
    private var helper: URL!
    private var sup: ServerSupervisor?
    private var listener: Int32 = -1

    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("sup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        suite = "spinrack.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        // A free port well away from 8081, so no test ever binds the real one.
        defaults.set(ServerSupervisor.nextFreePort(after: 18200), forKey: "port")
        helper = tmp.appendingPathComponent("fake-helper")
        try "#!/bin/sh\nexec sleep 600\n".write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
    }

    override func tearDown() async throws {
        sup?.stop()
        sup = nil
        if listener >= 0 { close(listener) }
        Keychain.setPassword(nil, service: service)
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: tmp)
    }

    private func make() -> ServerSupervisor {
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                 helperURL: helper, keychainService: service)
        sup = s
        return s
    }

    private func folder(_ name: String) throws -> URL {
        let u = tmp.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func folders(_ s: ServerSupervisor) -> [[String: Any]] {
        s.status()["folders"] as? [[String: Any]] ?? []
    }

    func testMergeConfigReplacesAndAppends() {
        XCTAssertEqual(ServerSupervisor.mergeConfig("a: 1\nb: 2\n", setting: [("b", "3"), ("c", "4")]),
                       "a: 1\nb: 3\nc: 4\n")
    }

    /// The helper has to see the damage, to put a copy aside and say so.
    func testMergeConfigKeepsDamagedBytes() {
        let damaged = Data("port: 1\nx: ".utf8) + Data([0xFF, 0x80]) + Data("\n".utf8)
        XCTAssertEqual(
            ServerSupervisor.mergeConfig(damaged, setting: [("port", "2"), ("db_path", "\"/Us\u{e9}/a.db\"")]),
            Data("port: 2\nx: ".utf8) + Data([0xFF, 0x80]) + Data("\ndb_path: \"/Us\u{e9}/a.db\"\n".utf8))
        XCTAssertEqual(ServerSupervisor.mergeConfig(Data("a: \u{e9}".utf8), setting: [("b", "1")]),
                       Data("a: \u{e9}\nb: 1\n".utf8))
        XCTAssertEqual(ServerSupervisor.mergeConfig(Data(), setting: [("b", "1")]), Data("b: 1\n".utf8))
    }

    func testSetPortIgnoresOutOfRange() {
        let s = make()
        let before = s.status()["port"] as? Int
        s.setPort(70000)
        s.setPort(0)
        XCTAssertEqual(s.status()["port"] as? Int, before)
    }

    func testOutOfRangeStoredPortFallsBack() {
        defaults.set(70000, forKey: "port")
        XCTAssertEqual(make().status()["port"] as? Int, 8081)
    }

    func testLeftoverMountPoint() {
        let u = { URL(fileURLWithPath: $0) }
        let share = u("/Volumes/Comics")
        // Mounted.
        XCTAssertFalse(Drives.leftoverMountPoint(recorded: share, current: u("/Volumes/Comics/"), path: u("/Volumes/Comics/DC")))
        // Unmounted: the leftover mount point sits on the boot volume.
        XCTAssertTrue(Drives.leftoverMountPoint(recorded: share, current: u("/"), path: u("/Volumes/Comics/DC")))
        // Remounted elsewhere: the bookmark followed the volume.
        XCTAssertFalse(Drives.leftoverMountPoint(recorded: share, current: u("/Volumes/Comics-1"), path: u("/Volumes/Comics-1/DC")))
        XCTAssertFalse(Drives.leftoverMountPoint(recorded: nil, current: u("/"), path: u("/Volumes/Comics/DC")))
        XCTAssertFalse(Drives.leftoverMountPoint(recorded: u("/"), current: u("/Volumes/X"), path: u("/Volumes/X/a")))
    }

    func testPasswordUpdateKeepsOneItem() {
        XCTAssertTrue(Keychain.setPassword("first", service: service))
        XCTAssertTrue(Keychain.setPassword("second", service: service))
        XCTAssertEqual(Keychain.password(service: service), "second")
    }

    func testRefusedPasswordChangesNothing() {
        XCTAssertTrue(Keychain.setPassword("old", service: service))
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                 helperURL: helper, keychainService: service, writePassword: { _, _ in false })
        XCTAssertFalse(s.setPassword("new"))
        XCTAssertEqual(s.status()["password"] as? String, "old")
        XCTAssertEqual(Keychain.password(service: service), "old")
    }

    func testNetworkOrderAndPick() {
        func net(_ id: String, vpn: Bool = false) -> ServerSupervisor.Network {
            .init(id: id, name: id, url: "http://\(id)", vpn: vpn)
        }
        let all = ServerSupervisor.usualOrder(
            [net("utun4", vpn: true), net("bridge100"), net("en0"), net("en7")], known: ["en0", "en7"])
        XCTAssertEqual(all.map(\.id), ["en0", "en7", "bridge100", "utun4"])
        XCTAssertEqual(ServerSupervisor.useFirst(all, picked: "en7").map(\.id), ["en7", "en0", "bridge100", "utun4"])
        XCTAssertEqual(ServerSupervisor.useFirst(all, picked: "gone"), all)
        // The one this Mac goes online with is the home network; a VPN never is.
        let mixed = [net("utun4", vpn: true), net("en7"), net("bridge100"), net("en0")]
        XCTAssertEqual(ServerSupervisor.usualOrder(mixed, known: ["en0", "en7"], main: "en0").map(\.id), ["en0", "en7", "bridge100", "utun4"])
        XCTAssertEqual(ServerSupervisor.usualOrder(mixed, known: ["en0", "en7"], main: "utun4").map(\.id), ["en7", "en0", "bridge100", "utun4"])
    }

    /// The two things the window asks of this Mac about sleep: what pmset says, in the words
    /// `macSleepOf` knows, and the page of System Settings that can change it.
    func testSleepSettings() {
        let report = ServerSupervisor.sleepReport()
        XCTAssertTrue(report.contains("AC Power:"), report)
        XCTAssertNotNil(report.range(of: #"(?m)^\s*sleep\s+\d+"#, options: .regularExpression), report)
        let folder = "/System/Library/ExtensionKit/Extensions"
        let ids = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
            .compactMap { Bundle(path: "\(folder)/\($0)")?.bundleIdentifier }
        XCTAssertTrue(ids.contains("com.apple.Battery-Settings.extension"), ids.sorted().joined(separator: "\n"))
    }

    func testCarrierRange() {
        XCTAssertTrue(ServerSupervisor.carrierRange("100.101.2.3"))
        for ip in ["192.168.1.5", "10.0.0.4", "172.16.0.2", "100.20.1.1", "100.128.0.1"] {
            XCTAssertFalse(ServerSupervisor.carrierRange(ip), ip)
        }
    }

    /// Offered, but only used once it's picked.
    func testLastingNameComesLast() {
        let wifi = ServerSupervisor.Network(id: "en0", name: "Wi-Fi", url: "http://192.168.1.5:8081", vpn: false)
        let vpn = ServerSupervisor.Network(id: "utun4", name: "VPN", url: "http://100.101.2.3:8081", vpn: true)
        let all = ServerSupervisor.withLastingName([wifi, vpn], name: "Mac-mini", port: 8081)
        XCTAssertEqual(all.map(\.url), [wifi.url, vpn.url, "http://Mac-mini.local:8081"])
        XCTAssertEqual(ServerSupervisor.useFirst(all, picked: nil).first, wifi)
        XCTAssertEqual(ServerSupervisor.useFirst(all, picked: "name").first?.url, "http://Mac-mini.local:8081")
        XCTAssertEqual(ServerSupervisor.withLastingName([vpn], name: "Mac-mini", port: 8081), [vpn])
        XCTAssertEqual(ServerSupervisor.withLastingName([wifi], name: nil, port: 8081), [wifi])
    }

    func testFirstPasswordIsFourWords() {
        XCTAssertGreaterThan(PasswordWords.all.count, 600)
        XCTAssertEqual(Set(PasswordWords.all).count, PasswordWords.all.count)
        for w in PasswordWords.all {
            XCTAssertNotNil(w.range(of: "^[a-z]{3,6}$", options: .regularExpression), w)
        }
        let p = Keychain.newPassword()
        XCTAssertEqual(p.split(separator: "-").filter { PasswordWords.all.contains(String($0)) }.count, 4, p)
        XCTAssertNotEqual(p, Keychain.newPassword())
    }

    func testFolderWatchMatters() {
        let new = kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemIsFile
        func matters(_ path: String, _ flags: Int) -> Bool {
            FolderWatch.matters(path, flags, in: ["/Users/me/Comics", "/Volumes/.nas/DC"])
        }
        XCTAssertTrue(matters("/Users/me/Comics/Saga/Saga 001.cbz", new))
        XCTAssertTrue(matters("/Users/me/Comics/Saga", kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemIsDir))
        XCTAssertTrue(matters("/Volumes/.nas/DC/Batman.cbr", kFSEventStreamEventFlagItemRemoved))
        XCTAssertTrue(matters("/Users/me/Comics/Extras/.lcsignore", new))
        XCTAssertTrue(matters("/Users/me/Comics", kFSEventStreamEventFlagMustScanSubDirs))
        XCTAssertFalse(matters("/Users/me/Comics/Saga/.DS_Store", new))
        XCTAssertFalse(matters("/Users/me/Comics/.Trashes/501/Saga 001.cbz", new))
        // Opened in Finder, or given a tag.
        XCTAssertFalse(matters("/Users/me/Comics/Saga/Saga 001.cbz", kFSEventStreamEventFlagItemXattrMod))
    }

    func testFolderWatchTells() throws {
        let dir = try folder("Watched")
        let told = expectation(description: "told")
        told.assertForOverFulfill = false
        let watch = FolderWatch([dir.path]) { told.fulfill() }
        defer { watch.stop() }
        Thread.sleep(forTimeInterval: 1) // the stream opens on its own queue
        try Data("x".utf8).write(to: dir.appendingPathComponent("New 001.cbz"))
        wait(for: [told], timeout: 15)
    }

    func testChangedRequest() {
        let r = BesideServer.changedRequest(port: 8081, password: "maple-comet")
        XCTAssertEqual(r.url?.absoluteString, "http://127.0.0.1:8081/library/changed")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Basic " + Data("spinrack:maple-comet".utf8).base64EncodedString())
    }

    func testFolderIsLoose() throws {
        let dir = try folder("Saga")
        XCTAssertFalse(ServerSupervisor.folderIsLoose(dir))
        try Data().write(to: dir.appendingPathComponent("Saga 001.CBZ"))
        XCTAssertTrue(ServerSupervisor.folderIsLoose(dir))
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Extras"), withIntermediateDirectories: true)
        XCTAssertFalse(ServerSupervisor.folderIsLoose(dir))
    }

    func testUseFolderAbove() throws {
        let child = try folder("Library/Saga")
        let s = make()
        try s.addFolder(child)
        let path = try XCTUnwrap(folders(s).first?["path"] as? String)
        try s.useFolderAbove(path: path)
        XCTAssertEqual(folders(s).compactMap { $0["path"] as? String }.map { URL(fileURLWithPath: $0).lastPathComponent }, ["Library"])
    }

    func testHelperArgumentsOneBookmarkPerFolder() {
        let cfg = URL(fileURLWithPath: "/s/config.yaml")
        let f0 = URL(fileURLWithPath: "/s/folder-0.bookmark"), f1 = URL(fileURLWithPath: "/s/folder-1.bookmark")
        XCTAssertEqual(ServerSupervisor.helperArguments(config: cfg, bookmarkFiles: [f0, f1], offline: []),
                       ["-config", cfg.path, "-bookmark", f0.path, "-bookmark", f1.path])
        XCTAssertEqual(ServerSupervisor.helperArguments(config: cfg, bookmarkFiles: [f0], offline: ["/Volumes/A", "/Volumes/B"]),
                       ["-config", cfg.path, "-bookmark", f0.path, "-offline", "/Volumes/A", "-offline", "/Volumes/B"])
    }

    func testBackoffCapsAtSixty() {
        XCTAssertEqual(ServerSupervisor.backoff(failures: 1), 2)
        XCTAssertEqual(ServerSupervisor.backoff(failures: 3), 8)
        XCTAssertEqual(ServerSupervisor.backoff(failures: 10), 60)
    }

    func testAddFolderDedupesAndPersists() throws {
        let dir = try folder("comics")
        let s = make()
        try s.addFolder(dir)
        try s.addFolder(dir)
        XCTAssertEqual(folders(s).count, 1)
        XCTAssertNil(s.helperPID, "addFolder before boot must not start the helper")

        let again = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                     helperURL: helper, keychainService: service)
        let listed = folders(again)
        XCTAssertEqual(listed.count, 1)
        XCTAssertEqual((listed.first?["path"] as? String).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path },
                       dir.resolvingSymlinksInPath().path)
        XCTAssertEqual(listed.first?["online"] as? Bool, true)
    }

    func testOfflineFolderHoldsStart() throws {
        let dir = try folder("share")
        let s = make()
        try s.addFolder(dir)
        try FileManager.default.removeItem(at: dir)
        s.boot()
        XCTAssertEqual(s.status()["state"] as? String, ServerSupervisor.State.offline.rawValue)
        XCTAssertEqual(folders(s).first?["online"] as? Bool, false)
        XCTAssertNil(s.helperPID)
    }

    func testPortInUseReportsNextFree() throws {
        let port = ServerSupervisor.nextFreePort(after: 18300)
        listener = try listen(port)
        let s = make()
        try s.addFolder(try folder("comics"))
        s.setPort(port)
        s.boot()
        let st = s.status()
        XCTAssertEqual(st["state"] as? String, ServerSupervisor.State.stopped.rawValue)
        XCTAssertTrue((st["detail"] as? String ?? "").contains("\(port)"), "detail: \(st["detail"] ?? "")")
        XCTAssertNil(s.helperPID)
        let suggested = try XCTUnwrap(st["suggestedPort"] as? Int)
        XCTAssertNotEqual(suggested, port)
        close(try listen(suggested))
    }

    /// The menu bar panel's Use Port: also after Stop, where a new port alone starts nothing.
    func testUsePortStartsOnTheFreePort() throws {
        let port = ServerSupervisor.nextFreePort(after: 18320)
        listener = try listen(port)
        let s = make()
        try s.addFolder(try folder("comics"))
        s.setPort(port)
        s.boot()
        let free = try XCTUnwrap(s.status()["suggestedPort"] as? Int)
        s.stop()
        s.usePort(free)
        XCTAssertNotNil(s.helperPID)
        XCTAssertEqual(s.status()["port"] as? Int, free)
        XCTAssertTrue(s.status()["suggestedPort"] is NSNull)
    }

    func testStoppedAtIsKeptOnlyForAServerThatRan() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.stop()
        XCTAssertNil(s.stoppedAt)
        XCTAssertNil(s.localRequest("now"), "nothing is sent while the helper is off")
        s.boot()
        XCTAssertEqual(s.localRequest("now")?.url?.path, "/now")
        s.stop()
        XCTAssertNotNil(s.stoppedAt)
    }

    func testPanelStaysOnTheScreen() {
        let room = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let mid = StatusPanel.frame(anchor: NSRect(x: 700, y: 876, width: 30, height: 24), height: 600, room: room)
        XCTAssertEqual(mid.midX, 715, accuracy: 1)
        XCTAssertEqual(mid.maxY, 871, accuracy: 1)
        let edge = StatusPanel.frame(anchor: NSRect(x: 1420, y: 876, width: 20, height: 24), height: 2000, room: room)
        XCTAssertLessThanOrEqual(edge.maxX, 1440)
        XCTAssertGreaterThanOrEqual(edge.minY, 0)
    }

    func testStopKillsHelper() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        let pid = try XCTUnwrap(s.helperPID)
        XCTAssertEqual(kill(pid, 0), 0, "helper should be running")
        s.stop()
        XCTAssertNotEqual(kill(pid, 0), 0, "helper should be gone")
        XCTAssertEqual(s.status()["state"] as? String, ServerSupervisor.State.stopped.rawValue)
    }

    func testFailedKeychainReadNeverReplacesPassword() throws {
        Keychain.setPassword(nil, service: service)
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                 helperURL: helper, keychainService: service,
                                 readPassword: { _ in (nil, errSecInteractionNotAllowed) })
        sup = s
        try s.addFolder(try folder("comics"))
        s.boot()
        let st = s.status()
        XCTAssertEqual(st["state"] as? String, ServerSupervisor.State.stopped.rawValue)
        XCTAssertEqual(st["detail"] as? String, "Your Mac's keychain won't give LCS the server's password.")
        XCTAssertEqual(problem(s), "password")
        XCTAssertNil(s.helperPID)
        XCTAssertEqual(Keychain.read(service: service).status, errSecItemNotFound, "no new password written")
    }

    func testHasComicsFindsNestedFile() throws {
        let dir = try folder("lib")
        let deep = dir.appendingPathComponent("a/b/c")
        try FileManager.default.createDirectory(at: deep, withIntermediateDirectories: true)
        try Data().write(to: deep.appendingPathComponent("x.CBZ"))
        XCTAssertTrue(ServerSupervisor.folderHasComics(dir))
    }

    func testHasComicsFalseForEmptyTree() throws {
        let dir = try folder("empty")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("notes.txt"))
        try Data().write(to: dir.appendingPathComponent("sub/cover.jpg"))
        XCTAssertFalse(ServerSupervisor.folderHasComics(dir))
    }

    func testHasComicsRunsOffMainAndReportsNilWhileChecking() async throws {
        let dir = try folder("comics")
        try Data().write(to: dir.appendingPathComponent("Saga 001.cbz"))
        let s = make()
        let done = expectation(description: "check finished")
        done.assertForOverFulfill = false // later changes (stop in tearDown) report it again
        s.observe { [weak self] in
            guard let self else { return }
            if self.folders(s).first?["hasComics"] as? Bool == true { done.fulfill() }
        }
        try s.addFolder(dir)
        XCTAssertTrue(folders(s).first?["hasComics"] is NSNull, "unknown while checking")
        XCTAssertEqual(folders(s).first?["writable"] as? Bool, true)
        await fulfillment(of: [done], timeout: 5)
    }

    func testComicVineKeyPassedAsEnv() {
        XCTAssertTrue(Keychain.setPassword("cv-key", service: service, account: Keychain.comicVineAccount))
        defer { Keychain.setPassword(nil, service: service, account: Keychain.comicVineAccount) }
        let s = make()
        XCTAssertTrue(s.hasComicVineKey())
        XCTAssertEqual(s.helperEnvironment()["GUTTER_COMICVINE_KEY"], "cv-key")
        Keychain.setPassword(nil, service: service, account: Keychain.comicVineAccount)
        XCTAssertNil(s.helperEnvironment()["GUTTER_COMICVINE_KEY"])
    }

    func testGuestPasswordIsNeverTheOwners() {
        XCTAssertTrue(Keychain.setPassword("mine", service: service))
        defer { Keychain.setPassword(nil, service: service, account: Keychain.guestAccount) }
        let s = make()
        XCTAssertNil(s.helperEnvironment()["GUTTER_GUEST_PASSWORD"])
        XCTAssertFalse(s.setGuestPassword("mine"))
        XCTAssertTrue(s.setGuestPassword("friends"))
        XCTAssertEqual(s.helperEnvironment()["GUTTER_GUEST_PASSWORD"], "friends")
        XCTAssertEqual(s.status()["guestPassword"] as? String, "friends")
        XCTAssertTrue(s.setGuestPassword(""))
        XCTAssertNil(s.helperEnvironment()["GUTTER_GUEST_PASSWORD"])
        XCTAssertEqual(s.helperEnvironment()["LCS_APP"], "1")
    }

    // MARK: backup

    /// Serves until stopped; with -backup or -restore says one line and ends.
    private func helperThatBacksUp() throws {
        try """
        #!/bin/sh
        case "$3" in
          -backup) echo "Saved $(basename "$4")."; exit 0;;
          -restore) sleep 1; [ "$(basename "$4")" = good.db ] || { echo "Not a backup."; exit 1; }; echo "Restored $5."; exit 0;;
        esac
        exec sleep 600
        """.write(to: helper, atomically: true, encoding: .utf8)
    }

    func testBackUpLeavesTheServerRunning() async throws {
        try helperThatBacksUp()
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        let pid = try XCTUnwrap(s.helperPID)
        let said = try await s.backUp(to: tmp.appendingPathComponent("a b.db"))
        XCTAssertEqual(said, "Saved a b.db.")
        XCTAssertEqual(s.helperPID, pid)
    }

    func testRestoreStopsTheServerAndStartsItAgain() async throws {
        try helperThatBacksUp()
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        let pid = try XCTUnwrap(s.helperPID)
        async let said = s.restore(from: tmp.appendingPathComponent("good.db"), keepPlaces: false)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertNil(s.helperPID)
        s.boot() // Start pressed, or a drive came back, in the middle of it
        XCTAssertNil(s.helperPID, "the library is being replaced")
        let answer = try await said
        XCTAssertEqual(answer, "Restored -backup-places.")
        XCTAssertNotEqual(try XCTUnwrap(s.helperPID), pid)

        do {
            _ = try await s.restore(from: tmp.appendingPathComponent("a comic.cbz"), keepPlaces: true)
            XCTFail("that was no backup")
        } catch { XCTAssertEqual(error.localizedDescription, "Not a backup.") }
        XCTAssertNotNil(s.helperPID, "serving again")
    }

    func testRestoreLeavesAStoppedServerStopped() async throws {
        try helperThatBacksUp()
        let s = make()
        try s.addFolder(try folder("comics"))
        _ = try await s.restore(from: tmp.appendingPathComponent("good.db"), keepPlaces: true)
        XCTAssertNil(s.helperPID)
    }

    /// It still has the library open.
    func testRestoreWaitsForAHelperThatWontEnd() async throws {
        try helperThatBacksUp()
        var there = true
        let s = make(FakeDrives(), oldHelper: { _ in there })
        try s.addFolder(try folder("comics"))
        try "4242\n".write(to: tmp.appendingPathComponent("support/helper.pid"), atomically: true, encoding: .utf8)
        s.patience.restore = 0.3
        do {
            _ = try await s.restore(from: tmp.appendingPathComponent("good.db"), keepPlaces: true)
            XCTFail("replaced under a running server")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Nothing was changed"), error.localizedDescription) }
        s.patience.restore = 10
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { there = false }
        let said = try await s.restore(from: tmp.appendingPathComponent("good.db"), keepPlaces: true)
        XCTAssertEqual(said, "Restored .")
    }

    // MARK: problem

    private func problem(_ s: ServerSupervisor) -> String? { s.status()["problem"] as? String }

    func testProblemOffline() throws {
        let dir = try folder("share")
        let s = make()
        try s.addFolder(dir)
        XCTAssertTrue(s.status()["problem"] is NSNull)
        try FileManager.default.removeItem(at: dir)
        s.boot()
        XCTAssertEqual(problem(s), "offline")
        s.stop()
        XCTAssertNil(problem(s), "the user stopped it")
    }

    func testProblemPortClearsOnceStarted() throws {
        let port = ServerSupervisor.nextFreePort(after: 18400)
        listener = try listen(port)
        let s = make()
        try s.addFolder(try folder("comics"))
        s.setPort(port)
        s.boot()
        XCTAssertEqual(problem(s), "port")
        s.setPort(try XCTUnwrap(s.status()["suggestedPort"] as? Int))
        XCTAssertNotNil(s.helperPID)
        XCTAssertNil(problem(s))
    }

    func testANewPasswordReplacesOnlyOneThatCantBeRead() throws {
        var stored: [String] = []
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                 helperURL: helper, keychainService: service,
                                 readPassword: { _ in (nil, errSecAuthFailed) },
                                 replaceStored: { new, _ in stored.append(new); return true })
        sup = s
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertTrue(s.replacePassword())
        XCTAssertEqual(s.status()["password"] as? String, stored.last)
        XCTAssertEqual(stored.last?.split(separator: "-").count, 4)
        XCTAssertNotNil(s.helperPID)
        XCTAssertFalse(s.replacePassword(), "it can be read: devices would be locked out for nothing")
        XCTAssertEqual(stored.count, 1)
    }

    /// The reason of this helper, not of one before it.
    func testAStoppedServerSaysWhy() async throws {
        try "#!/bin/sh\necho '2026/12/31 10:00:00 stopped because: The disk is full.' >&2\nexit 1\n"
            .write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let s = make()
        try s.addFolder(try folder("comics"))
        let said = expectation(description: "says why")
        said.assertForOverFulfill = false
        s.observe { [weak s] in
            if s?.status()["detail"] as? String == "The disk is full. LCS tries again in 2 seconds." { said.fulfill() }
        }
        s.boot()
        await fulfillment(of: [said], timeout: 5)
    }

    func testSettingsThatCantBeReadAreKept() throws {
        let s = make()
        let cfg = s.support.appendingPathComponent("config.yaml")
        try "localcv_db_path: /cv.db\n".write(to: cfg, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: cfg.path)
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertNotNil(s.helperPID)
        let name = try XCTUnwrap(s.status()["settingsAside"] as? String)
        let aside = s.support.appendingPathComponent(name)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: aside.path)
        XCTAssertEqual(try String(contentsOf: aside, encoding: .utf8), "localcv_db_path: /cv.db\n")
        s.forgetSettingsAside()
        XCTAssertTrue(s.status()["settingsAside"] is NSNull)
        XCTAssertTrue(FileManager.default.fileExists(atPath: aside.path))
    }

    func testAFolderThatCantBeReadIsNotCalledEmpty() throws {
        let u = try folder("closed")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: u.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path) }
        XCTAssertEqual(ServerSupervisor.checkFolder(u).denied, "permissions")
        XCTAssertNil(ServerSupervisor.checkFolder(try folder("open")).denied)
    }

    func testProblemCrashSurvivesTheAutomaticRestart() async throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        let first = try XCTUnwrap(s.helperPID)
        XCTAssertNil(problem(s))
        let crashed = expectation(description: "crash reported")
        let restarted = expectation(description: "restarted by itself")
        crashed.assertForOverFulfill = false
        restarted.assertForOverFulfill = false
        s.observe { [weak s] in
            guard let s else { return }
            if s.helperPID == nil, s.status()["problem"] as? String == "crash" { crashed.fulfill() }
            if let pid = s.helperPID, pid != first { restarted.fulfill() }
        }
        kill(first, SIGKILL)
        await fulfillment(of: [crashed, restarted], timeout: 10, enforceOrder: true)
        // Not healthy yet: a crash loop must not blink the warning on and off.
        XCTAssertEqual(problem(s), "crash")
        s.restart()
        XCTAssertNil(problem(s), "a restart by the user starts clean")
    }

    func testStopsTryingAfterFiveFailedStarts() async throws {
        let tries = tmp.appendingPathComponent("tries")
        try "#!/bin/sh\necho x >> '\(tries.path)'\nexit 1\n".write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let count = { (try? String(contentsOf: tries, encoding: .utf8))?.filter { $0 == "x" }.count ?? 0 }
        let s = make()
        s.patience.retry = 0.01
        try s.addFolder(try folder("comics"))
        XCTAssertEqual(s.status()["gaveUp"] as? Bool, false)
        s.boot()
        try await until("gave up", 15) { s.status()["gaveUp"] as? Bool == true }
        XCTAssertEqual(count(), 5)
        XCTAssertEqual(problem(s), "crash")
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(count(), 5, "no sixth try by itself")
        s.boot()
        XCTAssertEqual(s.status()["gaveUp"] as? Bool, false, "Try Again starts clean")
        try await until("tried again") { count() > 5 }
    }

    func testProblemMissingWithoutTheHelper() throws {
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                 helperURL: nil, keychainService: service)
        sup = s
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertEqual(problem(s), "missing")
        XCTAssertEqual(s.status()["detail"] as? String, ServerSupervisor.partMissing)
    }

    /// Claude reads from this Mac's own server: a new port or password goes to it too.
    func testClaudesCopyFollowsThePortAndThePassword() throws {
        let s = make()
        let claude = ReadingServer(defaults: defaults, keychainService: service,
                                   dir: tmp.appendingPathComponent("support/claude"))
        defer { Keychain.setPassword(nil, service: service, account: Keychain.readingAccount) }
        XCTAssertTrue(claude.save(url: "http://127.0.0.1:1", password: "old", issuesRead: 3, own: true))
        XCTAssertTrue(claude.setQueuesAllowed(true))
        try s.addFolder(try folder("comics"))
        XCTAssertTrue(s.setPassword("new words"))
        s.boot()
        XCTAssertNotNil(s.helperPID)
        let port = try XCTUnwrap(s.status()["activePort"] as? Int)
        XCTAssertEqual(claude.environment()["LCS_READING_URL"], "http://127.0.0.1:\(port)")
        XCTAssertEqual(claude.environment()["LCS_READING_PASSWORD"], "new words")
        XCTAssertEqual(claude.status()["queuesAllowed"] as? Bool, true)
        XCTAssertEqual(claude.status()["issuesRead"] as? Int, 3)
    }

    func testProblemNilWithoutFolders() {
        let s = make()
        s.boot()
        XCTAssertNil(problem(s))
    }

    // MARK: serving while a folder is offline

    private var argsFile: URL { tmp.appendingPathComponent("args") }

    /// The arguments the newest helper got, once it has written them.
    private func helperArgs() async throws -> [String] {
        for _ in 0..<100 {
            if let t = try? String(contentsOf: argsFile, encoding: .utf8), t.hasSuffix("END\n") {
                return t.split(separator: "\n").dropLast().map(String.init)
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("the helper never ran")
        return []
    }

    private func recordArguments() throws {
        try "#!/bin/sh\nprintf '%s\\n' \"$@\" END > '\(argsFile.path)'\nexec sleep 600\n"
            .write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
    }

    /// A supervisor with "local" online and "share" gone, not started yet.
    private func makeWithOfflineShare() throws -> (ServerSupervisor, share: URL) {
        try recordArguments()
        let share = try folder("share")
        let s = make()
        try s.addFolder(try folder("local"))
        try s.addFolder(share)
        try FileManager.default.removeItem(at: share)
        return (s, share)
    }

    private func values(_ flag: String, _ args: [String]) -> [String] {
        zip(args, args.dropFirst()).filter { $0.0 == flag }.map(\.1)
    }

    private func volume(_ name: Notification.Name, _ url: URL) {
        NSWorkspace.shared.notificationCenter.post(
            name: name, object: NSWorkspace.shared, userInfo: [NSWorkspace.volumeURLUserInfoKey: url])
    }

    func testServesTheOtherFoldersWhileOneIsOffline() async throws {
        let (s, share) = try makeWithOfflineShare()
        s.boot()
        XCTAssertNotNil(s.helperPID)
        XCTAssertEqual(problem(s), "offline")
        let args = try await helperArgs()
        XCTAssertEqual(values("-bookmark", args).count, 1)
        let offline = values("-offline", args)
        XCTAssertEqual(offline.count, 1)
        XCTAssertTrue(offline.first?.hasPrefix("/") == true && offline.first?.hasSuffix(share.path) == true, "\(offline)")

        // Once it answers it is running, and the folder is still a problem.
        let running = expectation(description: "running")
        running.assertForOverFulfill = false
        s.observe { [weak s] in if s?.status()["state"] as? String == "running" { running.fulfill() } }
        listener = try listen(try XCTUnwrap(s.status()["port"] as? Int))
        answerStatus(listener)
        await fulfillment(of: [running], timeout: 12)
        XCTAssertEqual(problem(s), "offline")
    }

    func testEveryFolderOfflineHoldsTheStart() throws {
        let a = try folder("a"), b = try folder("b")
        let s = make()
        try s.addFolder(a)
        try s.addFolder(b)
        try FileManager.default.removeItem(at: a)
        try FileManager.default.removeItem(at: b)
        s.boot()
        XCTAssertEqual(s.status()["state"] as? String, "offline")
        XCTAssertEqual(problem(s), "offline")
        XCTAssertNil(s.helperPID)
    }

    /// The server can't protect a folder nobody can name: leaving it out would delete its series.
    func testFolderWithAnUnknownPathHoldsTheStart() throws {
        let s = make()
        try s.addFolder(try folder("local"))
        var bms = try XCTUnwrap(defaults.array(forKey: "folderBookmarks") as? [Data])
        bms.append(Data("not a bookmark".utf8))
        defaults.set(bms, forKey: "folderBookmarks")
        s.boot()
        XCTAssertNil(s.helperPID)
        XCTAssertEqual(s.status()["state"] as? String, "offline")
        XCTAssertEqual(problem(s), "offline")
    }

    func testMountBringsAFolderBack() async throws {
        let (s, share) = try makeWithOfflineShare()
        s.boot()
        _ = try await helperArgs()
        let first = try XCTUnwrap(s.helperPID)

        volume(NSWorkspace.didMountNotification, URL(fileURLWithPath: "/Volumes/Unrelated"))
        XCTAssertEqual(s.helperPID, first, "another drive must not interrupt the server")

        try FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)
        try FileManager.default.removeItem(at: argsFile)
        volume(NSWorkspace.didMountNotification, share)
        XCTAssertNotEqual(s.helperPID, first)
        XCTAssertNil(problem(s))
        let args = try await helperArgs()
        XCTAssertEqual(values("-bookmark", args).count, 2)
        XCTAssertEqual(values("-offline", args), [])
    }

    func testMountStartsAServerWaitingForItsOnlyFolder() throws {
        let share = try folder("share")
        let s = make()
        try s.addFolder(share)
        try FileManager.default.removeItem(at: share)
        s.boot()
        XCTAssertNil(s.helperPID)
        try FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)
        volume(NSWorkspace.didMountNotification, share)
        XCTAssertNotNil(s.helperPID)
    }

    func testMountNeverStartsAServerTheUserStopped() throws {
        let (s, share) = try makeWithOfflineShare()
        s.boot()
        s.stop()
        try FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)
        volume(NSWorkspace.didMountNotification, share)
        XCTAssertNil(s.helperPID)
    }

    func testUnmountRestartsWithTheFolderOffline() async throws {
        try recordArguments()
        let vol = try folder("vol"), share = try folder("vol/share")
        let s = make()
        try s.addFolder(try folder("local"))
        try s.addFolder(share)
        s.boot()
        _ = try await helperArgs()
        let first = try XCTUnwrap(s.helperPID)
        let path = try XCTUnwrap(folders(s).last?["path"] as? String)
        try FileManager.default.removeItem(at: vol)
        try FileManager.default.removeItem(at: argsFile)
        volume(NSWorkspace.didUnmountNotification, URL(fileURLWithPath: path).deletingLastPathComponent())
        XCTAssertNotEqual(try XCTUnwrap(s.helperPID), first)
        XCTAssertEqual(problem(s), "offline")
        let args = try await helperArgs()
        XCTAssertEqual(values("-bookmark", args).count, 1)
        XCTAssertEqual(values("-offline", args), [path], "the path it was last opened under")
    }

    /// Answers every request on `fd` as an idle server until the socket closes.
    private func answerStatus(_ fd: Int32) {
        Thread.detachNewThread {
            while true {
                let c = accept(fd, nil, nil)
                guard c >= 0 else { return }
                var buf = [UInt8](repeating: 0, count: 4096)
                _ = read(c, &buf, buf.count)
                let body = #"{"is_scanning":false,"scanned":0,"total":0}"#
                let r = "HTTP/1.1 200 OK\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                _ = r.withCString { write(c, $0, strlen($0)) }
                close(c)
            }
        }
    }

    // MARK: drives that go away

    /// Drives under the test's control. `find` is the real one, but says that everything in
    /// `shares` is on a network share.
    private final class FakeDrives: @unchecked Sendable {
        private let lock = NSLock()
        private var _shares: [String: String] = [:], _hanging: Set<String> = [], _status: Int32 = 0
        private var _connects = 0, _onConnect: (() -> Void)?
        private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

        /// Folder name to address.
        var shares: [String: String] { get { locked { _shares } } set { locked { _shares = newValue } } }
        /// Names of folders whose drive says nothing.
        var hanging: Set<String> { get { locked { _hanging } } set { locked { _hanging = newValue } } }
        var status: Int32 { get { locked { _status } } set { locked { _status = newValue } } }
        var onConnect: (() -> Void)? { get { locked { _onConnect } } set { locked { _onConnect = newValue } } }
        var connects: Int { locked { _connects } }

        private func hang(_ path: String) {
            while hanging.contains((path as NSString).lastPathComponent) { usleep(10_000) }
        }

        var drives: Drives {
            var d = Drives()
            d.find = { bm in
                self.hang(Drives.away(bm).path)
                var f = Drives.find(bm)
                if f.url != nil, let share = self.shares[(f.path as NSString).lastPathComponent] {
                    f.network = true
                    f.share = URL(string: share)
                }
                return f
            }
            d.answers = { self.hang($0); return Drives.answers($0) }
            d.connect = { _, _ in
                self.locked { self._connects += 1 }
                self.onConnect?()
                return self.status
            }
            return d
        }
    }

    private func make(_ fake: FakeDrives, oldHelper: ((pid_t) -> Bool)? = nil) -> ServerSupervisor {
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                 helperURL: helper, keychainService: service, drives: fake.drives, isOldHelper: oldHelper)
        s.patience.slowDrive = 0.6
        s.patience.silent = 0.5
        s.patience.error = 0.2
        s.patience.askEvery = 0.1
        s.patience.mind = 0.1
        s.patience.reconnect = 0.3
        s.patience.eject = 1
        sup = s
        return s
    }

    private func until(_ what: String, _ seconds: Double = 5, _ f: () -> Bool) async throws {
        let limit = Date().addingTimeInterval(seconds)
        while !f() {
            guard Date() < limit else { return XCTFail("never: \(what)") }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func online(_ s: ServerSupervisor) -> [Bool] { folders(s).map { $0["online"] as? Bool ?? false } }

    func testASlowDriveNeverHoldsUpTheWindow() async throws {
        let fake = FakeDrives()
        let s = make(fake)
        try s.addFolder(try folder("local"))
        try s.addFolder(try folder("slow"))
        fake.hanging = ["slow"]
        let began = Date()
        s.boot()
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.5)
        XCTAssertEqual(s.status()["state"] as? String, "starting")
        XCTAssertNil(s.helperPID, "a disk that is only waking up gets its time")
        try await until("the others are served") { s.helperPID != nil }
        XCTAssertEqual(online(s), [true, false])
        XCTAssertEqual(folders(s).last?["why"] as? String, "silent")
        fake.hanging = []
        try await until("served too, once it answers") { self.online(s) == [true, true] && s.helperPID != nil }
    }

    func testAShareThatStopsAnsweringIsOfflineUntilItAnswers() async throws {
        try recordArguments()
        let fake = FakeDrives()
        fake.shares = ["share": "smb://nas/Comics"]
        let s = make(fake)
        try s.addFolder(try folder("local"))
        try s.addFolder(try folder("share"))
        s.boot()
        _ = try await helperArgs()
        let first = try XCTUnwrap(s.helperPID)
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertEqual(s.helperPID, first, "one that answers is left alone")

        try FileManager.default.removeItem(at: argsFile)
        fake.hanging = ["share"]
        try await until("offline") { self.online(s) == [true, false] && s.helperPID != nil }
        let args = try await helperArgs()
        XCTAssertEqual(values("-offline", args).count, 1, "named, so its series stay")
        XCTAssertEqual(fake.connects, 0, "it is still connected")

        fake.hanging = []
        try await until("online again") { self.online(s) == [true, true] && self.problem(s) == nil && s.helperPID != nil }
    }

    /// A supervisor serving "local" and a share that has just gone away.
    private func makeWithLostShare(_ fake: FakeDrives) async throws -> (ServerSupervisor, URL) {
        fake.shares = ["share": "smb://me@nas/Comics"]
        let share = try folder("share")
        let s = make(fake)
        try s.addFolder(try folder("local"))
        try s.addFolder(share)
        try FileManager.default.removeItem(at: share)
        s.boot()
        return (s, share)
    }

    func testALostShareIsConnectedAgainByItself() async throws {
        let fake = FakeDrives()
        fake.status = EHOSTUNREACH
        let (s, share) = try await makeWithLostShare(fake)
        try await until("tried more than once") { fake.connects > 2 }
        XCTAssertEqual(folders(s).last?["why"] as? String, "unreachable")
        fake.onConnect = { try? FileManager.default.createDirectory(at: share, withIntermediateDirectories: true) }
        fake.status = 0
        try await until("back") { self.online(s) == [true, true] && self.problem(s) == nil }
    }

    /// One that was away since before LCS kept addresses: only its bookmark knows.
    func testRetryAlsoTriesAFolderWhoseAddressIsNotKnown() async throws {
        let fake = FakeDrives()
        fake.status = EHOSTUNREACH
        let old = try folder("share")
        let s = make(fake)
        try s.addFolder(try folder("local"))
        try s.addFolder(old)
        try FileManager.default.removeItem(at: old)
        s.boot()
        try await until("offline") { self.online(s) == [true, false] }
        s.retry()
        try await until("tried") { fake.connects == 1 && self.folders(s).last?["connecting"] as? Bool == false }
        XCTAssertNil(folders(s).last?["why"] as? String, "it may be a disk that isn't plugged in")
        fake.onConnect = { try? FileManager.default.createDirectory(at: old, withIntermediateDirectories: true) }
        fake.status = 0
        s.retry()
        try await until("back") { self.online(s) == [true, true] }
    }

    /// Many a network drive shuts out a computer that keeps coming with a wrong password.
    func testARefusedLoginIsTriedOnlyOnce() async throws {
        let fake = FakeDrives()
        fake.status = EAUTH
        let (s, share) = try await makeWithLostShare(fake)
        try await until("tried") { self.folders(s).last?["why"] as? String == "login" }
        try await Task.sleep(nanoseconds: 1_000_000_000)
        XCTAssertEqual(fake.connects, 1)
        fake.onConnect = { try? FileManager.default.createDirectory(at: share, withIntermediateDirectories: true) }
        fake.status = 0
        s.reconnect(path: try XCTUnwrap(folders(s).last?["path"] as? String))
        try await until("back, because the user asked") { self.online(s) == [true, true] }
        XCTAssertEqual(fake.connects, 2)
    }

    func testNothingIsReconnectedOnceTheServerIsStopped() async throws {
        let fake = FakeDrives()
        fake.status = EHOSTUNREACH
        let (s, _) = try await makeWithLostShare(fake)
        s.stop()
        let before = fake.connects
        try await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertLessThanOrEqual(fake.connects, before)
        XCTAssertNil(s.helperPID)
    }

    func testAnEjectedDriveIsLetGoAtOnceAndLeftAlone() async throws {
        try recordArguments()
        let fake = FakeDrives()
        fake.shares = ["share": "smb://nas/Comics"]
        let vol = try folder("vol")
        let s = make(fake)
        try s.addFolder(try folder("local"))
        try s.addFolder(try folder("vol/share"))
        s.boot()
        _ = try await helperArgs()
        let first = try XCTUnwrap(s.helperPID)
        let path = try XCTUnwrap(folders(s).last?["path"] as? String)
        let at = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.removeItem(at: argsFile)

        volume(NSWorkspace.willUnmountNotification, at)
        XCTAssertNotEqual(kill(first, 0), 0, "gone before macOS looks whether the drive is in use")
        let args = try await helperArgs()
        XCTAssertEqual(values("-offline", args), [path])
        let second = try XCTUnwrap(s.helperPID)

        try FileManager.default.removeItem(at: vol)
        volume(NSWorkspace.didUnmountNotification, at)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(s.helperPID, second, "nothing more to do")
        XCTAssertEqual(folders(s).last?["why"] as? String, "ejected")
        XCTAssertEqual(fake.connects, 0, "whoever ejected it doesn't want it back in three minutes")
    }

    func testADriveThatCouldNotBeEjectedIsServedAgain() async throws {
        let s = make(FakeDrives())
        try s.addFolder(try folder("local"))
        try s.addFolder(try folder("vol/disk"))
        s.boot()
        let path = try XCTUnwrap(folders(s).last?["path"] as? String)
        volume(NSWorkspace.willUnmountNotification, URL(fileURLWithPath: path).deletingLastPathComponent())
        XCTAssertEqual(online(s), [true, false])
        try await until("back") { self.online(s) == [true, true] && s.helperPID != nil }
        XCTAssertNil(problem(s))
    }

    /// Matching data is open all the time, so a new helper would hold the drive again.
    func testTheDriveWithTheMatchingDataIsLetGoToo() async throws {
        let s = make(FakeDrives())
        try s.addFolder(try folder("local"))
        let vol = try folder("vol")
        try s.setMatchingData(vol.appendingPathComponent("localcv.db"))
        s.boot()
        XCTAssertNotNil(s.helperPID)
        volume(NSWorkspace.willUnmountNotification, vol)
        XCTAssertNil(s.helperPID)
        XCTAssertEqual(s.status()["state"] as? String, "starting")
        volume(NSWorkspace.didUnmountNotification, vol)
        XCTAssertNotNil(s.helperPID)
    }

    func testAnotherDriveIsEjectedWithoutLCS() throws {
        let s = make(FakeDrives())
        try s.addFolder(try folder("local"))
        s.boot()
        let pid = s.helperPID
        volume(NSWorkspace.willUnmountNotification, try folder("other"))
        XCTAssertEqual(s.helperPID, pid)
    }

    func testAddingAListedFolderSaysSo() async throws {
        let fake = FakeDrives()
        let s = make(fake)
        // As its bookmark has it: the temporary folder is in /var, which is /private/var.
        let dir = URL(fileURLWithPath: "/private" + (try folder("comics")).resolvingSymlinksInPath().path)
        XCTAssertEqual(try s.addFolder(dir), .added)
        guard case .listed(_, true) = try s.addFolder(dir) else { return XCTFail("it is there") }

        try FileManager.default.removeItem(at: dir)
        s.boot()
        XCTAssertEqual(online(s), [false])
        guard case .listed(let path, false) = try s.addFolder(dir) else { return XCTFail("its drive is away") }
        XCTAssertTrue(path.hasSuffix("/comics"))

        // Picked in the folder panel, so it is there after all.
        _ = try folder("comics")
        guard case .listed(_, true) = try s.addFolder(dir) else { return XCTFail("it is back") }
        XCTAssertEqual(folders(s).count, 1)
        XCTAssertNotNil(s.helperPID)
    }

    // MARK: folders and ports that change

    func testSeveralFoldersAreOneChange() async throws {
        let counter = tmp.appendingPathComponent("starts")
        try "#!/bin/sh\necho x >> '\(counter.path)'\nexec sleep 600\n".write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let starts = { ((try? String(contentsOf: counter, encoding: .utf8)) ?? "").split(separator: "\n").count }
        let s = make()
        try s.addFolder(try folder("first"))
        s.boot()
        try await until("the first start") { starts() == 1 }
        let picked = s.addFolders(try ["a", "b", "c", "d", "e"].map(folder))
        XCTAssertEqual(picked.added.count, 5)
        try await until("the restart") { starts() == 2 }
        try await Task.sleep(nanoseconds: 700_000_000)
        XCTAssertEqual(starts(), 2)
        XCTAssertEqual(folders(s).count, 6)
    }

    func testOneBadFolderDoesntKeepTheOthersOut() throws {
        let s = make()
        let picked = s.addFolders([try folder("a"), tmp.appendingPathComponent("gone"), try folder("b"), try folder("c")])
        XCTAssertEqual(picked.added.count, 3)
        XCTAssertEqual(picked.refused.map(\.name), ["gone"])
        XCTAssertEqual(folders(s).count, 3)
        let said = try XCTUnwrap(ServerChannel.say(picked))
        XCTAssertEqual(said.title, "One folder couldn’t be added")
        XCTAssertTrue(said.text.hasPrefix("gone: ") && said.text.hasSuffix("The other 3 folders were added."), said.text)
        XCTAssertNil(ServerChannel.say(.init(added: ["/a"])))
    }

    /// A stand-in for the server: idle, and it notes what it's told about the folders.
    private final class FakeServer: @unchecked Sendable {
        private let lock = NSLock()
        private var _told: [[String: Any]] = [], _keys: [String] = []
        var told: [[String: Any]] { lock.lock(); defer { lock.unlock() }; return _told }
        var keys: [String] { lock.lock(); defer { lock.unlock() }; return _keys }
        private var _asked = 0
        /// How often it was asked for its state.
        var asked: Int { lock.lock(); defer { lock.unlock() }; return _asked }

        init(_ fd: Int32, folders code: Int) {
            Thread.detachNewThread { [self] in
                while true {
                    let c = accept(fd, nil, nil)
                    guard c >= 0 else { return }
                    var got = Data(), buf = [UInt8](repeating: 0, count: 65536)
                    var text = "", length = 0
                    repeat {
                        let n = read(c, &buf, buf.count)
                        guard n > 0 else { break }
                        got.append(contentsOf: buf[..<n])
                        text = String(decoding: got, as: UTF8.self)
                        length = text.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("content-length:") }
                            .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                    } while text.range(of: "\r\n\r\n").map { text[$0.upperBound...].utf8.count < length } ?? true
                    let change = text.hasPrefix("PUT /library/folders ")
                    if change, let body = text.range(of: "\r\n\r\n"),
                       let json = try? JSONSerialization.jsonObject(with: Data(text[body.upperBound...].utf8)) as? [String: Any] {
                        let key = text.components(separatedBy: "\r\n").first { $0.lowercased().hasPrefix("x-lcs-app-key:") } ?? ""
                        lock.lock(); _told.append(json); _keys.append(String(key.dropFirst(14)).trimmingCharacters(in: .whitespaces)); lock.unlock()
                    }
                    if text.hasPrefix("GET /library/refresh/status ") { lock.lock(); _asked += 1; lock.unlock() }
                    let body = change ? "" : #"{"is_scanning":false,"scanned":0,"total":0}"#
                    let r = "HTTP/1.1 \(change ? code : 200) X\r\n" + (change && code == 204 ? "" : "Content-Length: \(body.utf8.count)\r\n")
                        + "Connection: close\r\n\r\n\(body)"
                    _ = r.withCString { write(c, $0, strlen($0)) }
                    close(c)
                }
            }
        }
    }

    /// Started, and it has answered.
    private func running(_ s: ServerSupervisor, folders code: Int = 204) async throws -> FakeServer {
        s.boot()
        listener = try listen(try XCTUnwrap(s.status()["port"] as? Int))
        let server = FakeServer(listener, folders: code)
        try await until("it answers", 12) { s.status()["state"] as? String == "running" }
        return server
    }

    func testARunningServerTakesFoldersWithoutARestart() async throws {
        let s = make()
        s.patience.poll = 0.2
        try s.addFolder(try folder("a"))
        let server = try await running(s)
        let pid = s.helperPID
        s.addFolders([try folder("b"), try folder("c")])
        try await until("it is told") { server.told.count == 1 }
        XCTAssertEqual((server.told[0]["bookmarks"] as? [String])?.count, 3)
        XCTAssertEqual(server.told[0]["offline"] as? [String], [])
        XCTAssertEqual(server.keys, [s.helperEnvironment()["LCS_APP_KEY"]])
        s.removeFolder(path: try XCTUnwrap(folders(s).last?["path"] as? String))
        try await until("it is told again") { server.told.count == 2 }
        XCTAssertEqual((server.told[1]["bookmarks"] as? [String])?.count, 2)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(s.helperPID, pid)
        XCTAssertEqual(server.told.count, 2)
    }

    /// Only the menu bar icon is there: it is asked less often, and at once when someone looks.
    func testNobodyLookingMeansFewerQuestions() async throws {
        let s = make()
        s.patience.poll = 0.2
        s.patience.pollHidden = 600
        s.patience.mindHidden = 600
        try s.addFolder(try folder("a"))
        let server = try await running(s)
        XCTAssertTrue(s.isWatched)
        s.sees(.panel, true)
        s.sees(.window, false)
        XCTAssertTrue(s.isWatched, "the panel is open")
        s.sees(.panel, false)
        try await Task.sleep(nanoseconds: 500_000_000) // one that was on its way
        let before = server.asked
        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(server.asked, before)
        s.sees(.window, true)
        try await until("it's asked at once, and goes on") { server.asked > before + 2 }
    }

    func testNotificationAndDockSettings() throws {
        let s = make()
        XCTAssertEqual(s.noticeFacts.offline, [])
        XCTAssertNil(s.noticeFacts.server)
        for key in ["notifyProblems", "notifyNewComics"] {
            XCTAssertEqual(s.status()[key] as? Bool, true)
            s.setNotify(key, false)
            XCTAssertEqual(s.status()[key] as? Bool, false)
        }
        XCTAssertEqual(s.status()["keepDockIcon"] as? Bool, false)
        s.setKeepDockIcon(true)
        XCTAssertEqual(s.status()["keepDockIcon"] as? Bool, true)
        XCTAssertEqual(s.status()["keepAwake"] as? Bool, false)
        s.setKeepAwake(true)
        XCTAssertEqual(s.status()["keepAwake"] as? Bool, true)
    }

    /// As `pmset -g assertions` tells it: on only when asked, and gone with the server.
    func testKeepsTheMacAwakeOnlyWhenAsked() throws {
        func held() throws -> Int {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["-g", "assertions"]
            p.standardOutput = out
            try p.run()
            let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return text.split(separator: "\n").filter {
                $0.contains("pid \(ProcessInfo.processInfo.processIdentifier)(")
                    && $0.contains("PreventUserIdleSystemSleep") && $0.contains("Serving comics")
            }.count
        }
        let beside = BesideServer(port: 18099, password: "x", folders: [], announce: false)
        XCTAssertEqual(try held(), 0)
        beside.keepMacAwake(true)
        beside.keepMacAwake(true)
        XCTAssertEqual(try held(), 1)
        beside.keepMacAwake(false)
        XCTAssertEqual(try held(), 0)
        beside.keepMacAwake(true)
        beside.stop()
        XCTAssertEqual(try held(), 0)
    }

    func testAServerThatWontTakeThemIsStartedAgain() async throws {
        let s = make()
        s.patience.poll = 0.2
        s.patience.mind = 0.2
        try s.addFolder(try folder("a"))
        let server = try await running(s, folders: 503)
        let pid = s.helperPID
        s.addFolders([try folder("b")])
        try await until("it is told") { server.told.count == 1 }
        // The stand-in lets go of the port, as a server that is stopped does.
        shutdown(listener, SHUT_RDWR)
        close(listener)
        listener = -1
        try await until("another one") { s.helperPID != nil && s.helperPID != pid }
        XCTAssertEqual(server.told.count, 1)
    }

    func testARenamedFolderIsFollowed() async throws {
        let s = make()
        s.patience.poll = 0.2
        s.patience.mind = 0.3
        let dir = try folder("Comics")
        try Data().write(to: dir.appendingPathComponent("a.cbz"))
        try s.addFolder(dir)
        let server = try await running(s)
        let pid = s.helperPID
        let was = try XCTUnwrap(folders(s).first?["path"] as? String)
        try FileManager.default.moveItem(at: dir, to: tmp.appendingPathComponent("My Comics"))
        try await until("the server knows") { server.told.count == 1 }
        let moved = try XCTUnwrap(server.told[0]["moved"] as? [[String: String]])
        XCTAssertTrue(moved.contains { $0["from"] == was && $0["to"]?.hasSuffix("/My Comics") == true }, "\(moved)")
        try await until("it's shown") { (self.folders(s).first?["path"] as? String)?.hasSuffix("/My Comics") == true }
        XCTAssertEqual(folders(s).first?["online"] as? Bool, true)
        XCTAssertEqual(s.helperPID, pid)
    }

    /// Renamed while LCS was closed: the start says so.
    func testAFolderRenamedMeanwhileIsToldAtTheStart() throws {
        let dir = try folder("Comics")
        let first = make()
        try first.addFolder(dir)
        XCTAssertEqual(folders(first).first?["online"] as? Bool, true)
        try FileManager.default.moveItem(at: dir, to: tmp.appendingPathComponent("My Comics"))
        let s = make()
        XCTAssertTrue((folders(s).first?["path"] as? String)?.hasSuffix("/My Comics") == true)
        let env = try XCTUnwrap(s.helperEnvironment()["LCS_MOVED"])
        let moved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(env.utf8)) as? [String: String])
        XCTAssertTrue(moved.contains { $0.key.hasSuffix("/Comics") && $0.value.hasSuffix("/My Comics") }, env)
    }

    /// As an update of macOS or a restored Mac can leave them.
    private func breakBookmarks() {
        let paths = defaults.dictionary(forKey: "folderPaths") as? [String: Data] ?? [:]
        let bad = Data("not a bookmark".utf8)
        defaults.set([bad], forKey: "folderBookmarks")
        defaults.set(paths.mapValues { _ in bad }, forKey: "folderPaths")
    }

    func testADamagedBookmarkIsMadeAgain() throws {
        let dir = try folder("comics")
        try Data().write(to: dir.appendingPathComponent("a.cbz"))
        try make().addFolder(dir)
        breakBookmarks()
        let s = make()
        s.boot()
        XCTAssertNotNil(s.helperPID)
        XCTAssertEqual(folders(s).first?["online"] as? Bool, true)
        XCTAssertNotEqual((defaults.array(forKey: "folderBookmarks") as? [Data])?.first, Data("not a bookmark".utf8))
    }

    func testAFolderWithADamagedBookmarkKeepsItsName() async throws {
        try recordArguments()
        let dir = try folder("comics") // empty, as what a lost drive leaves
        try make().addFolder(dir)
        breakBookmarks()
        let s = make()
        try s.addFolder(try folder("local"))
        s.boot()
        XCTAssertTrue((folders(s).first?["path"] as? String)?.hasSuffix("/comics") == true)
        XCTAssertNotNil(s.helperPID, "a folder with a name doesn't hold the others")
        let args = try await helperArgs()
        XCTAssertEqual(values("-offline", args).count, 1)
    }

    func testEveryKindOfPortHolderIsSeen() throws {
        for (family, address) in [(AF_INET, "127.0.0.1"), (AF_INET, "0.0.0.0"), (AF_INET6, "::1"), (AF_INET6, "::")] {
            let port = ServerSupervisor.nextFreePort(after: 18600)
            XCTAssertTrue(Ports.free(port))
            let fd = try hold(port, family, address)
            XCTAssertFalse(Ports.free(port), address)
            let s = make()
            if folders(s).isEmpty { try s.addFolder(try folder("comics")) }
            s.setPort(port)
            s.boot()
            XCTAssertEqual(problem(s), "port", address)
            XCTAssertNil(s.helperPID)
            XCTAssertTrue((s.status()["detail"] as? String)?.contains("\(port)") == true)
            s.stop()
            close(fd)
        }
    }

    func testTheAppOnAPortIsReadFromLsof() {
        let found = Ports.listeners("p501\ncDocker\\x20Desktop\nf12\np77\ncnode\nf3\nf4\n")
        XCTAssertEqual(found.map(\.pid), [501, 77])
        XCTAssertEqual(found.map(\.command), ["Docker Desktop", "node"])
        XCTAssertTrue(Ports.listeners("").isEmpty)
        XCTAssertEqual(ServerSupervisor.taken(8081, by: .app("Docker Desktop")), "Docker Desktop uses port 8081.")
    }

    func testAnotherAppOnThePortIsNamed() throws {
        let port = ServerSupervisor.nextFreePort(after: 18800)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        p.arguments = ["-lk", "127.0.0.1", "\(port)"]
        try p.run()
        defer { p.terminate() }
        for _ in 0..<50 where Ports.free(port) { usleep(50_000) }
        XCTAssertEqual(Ports.holder(of: port), .app("nc"))
    }

    func testASlowStartIsSaidUntilTheServerAnswers() async throws {
        try recordArguments() // it never answers
        let s = make()
        s.patience.poll = 0.1
        s.patience.slowStart = 0.3
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertTrue(s.status()["slowStart"] is NSNull)
        for _ in 0..<100 where s.status()["slowStart"] is NSNull { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertEqual(s.status()["slowStart"] as? String, "silent")
        s.stop()
        XCTAssertTrue(s.status()["slowStart"] is NSNull)
    }

    private func hold(_ port: Int, _ family: Int32, _ address: String) throws -> Int32 {
        let fd = socket(family, SOCK_STREAM, 0)
        // As a server has it: LCS asked this port who has it, and what is left of that
        // connection would keep the port from the next one here.
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var bound: Int32 = -1
        if family == AF_INET {
            var a = sockaddr_in()
            a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            a.sin_family = sa_family_t(AF_INET)
            a.sin_port = in_port_t(port).bigEndian
            a.sin_addr.s_addr = inet_addr(address)
            bound = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        } else {
            var a = sockaddr_in6()
            a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            a.sin6_family = sa_family_t(AF_INET6)
            a.sin6_port = in_port_t(port).bigEndian
            a.sin6_addr = address == "::" ? in6addr_any : in6addr_loopback
            bound = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) } }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(Darwin.listen(fd, 4), 0)
        return fd
    }

    func testStartsByItselfOnceThePortIsFree() async throws {
        let port = ServerSupervisor.nextFreePort(after: 18700)
        listener = try listen(port)
        let s = make()
        s.patience.mind = 0.2
        try s.addFolder(try folder("comics"))
        s.setPort(port)
        s.boot()
        XCTAssertEqual(problem(s), "port")
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertNil(s.helperPID)
        close(listener)
        listener = -1
        try await until("it starts") { s.helperPID != nil }
        XCTAssertNil(problem(s))
        XCTAssertEqual(s.status()["port"] as? Int, port)
    }

    /// Held by someone LCS's own check can't see: the server says so, and isn't started in a loop.
    func testAPortTheServerIsRefusedIsNamed() async throws {
        let counter = tmp.appendingPathComponent("starts")
        try "#!/bin/sh\necho x >> '\(counter.path)'\necho 'stopped because: Another app uses port 1. Quit it.'\nexit 1\n"
            .write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let s = make()
        s.patience.mind = 0.2
        try s.addFolder(try folder("comics"))
        s.boot()
        try await until("it is known") { self.problem(s) == "port" }
        XCTAssertTrue(s.status()["suggestedPort"] is Int)
        try await Task.sleep(nanoseconds: 2_500_000_000) // a crash would be tried again by now
        XCTAssertEqual(try String(contentsOf: counter, encoding: .utf8), "x\n")
    }

    func testABusyPortIsRefusedAndTheServerGoesOn() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        let pid = s.helperPID, was = s.status()["port"] as? Int
        let port = ServerSupervisor.nextFreePort(after: 18800)
        listener = try listen(port)
        XCTAssertThrowsError(try s.choosePort(port)) { XCTAssertTrue($0.localizedDescription.contains("\(port)")) }
        XCTAssertEqual(s.helperPID, pid)
        XCTAssertEqual(s.status()["port"] as? Int, was)
    }

    func testTheNewPortShowsWhileTheServerIsOff() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        s.stop()
        let port = ServerSupervisor.nextFreePort(after: 18900)
        try s.choosePort(port)
        XCTAssertEqual(s.status()["activePort"] as? Int, port)
        XCTAssertTrue((s.status()["urls"] as? [String] ?? []).allSatisfy { $0.hasSuffix(":\(port)") })
    }

    func testAnotherLCSIsRecognized() {
        XCTAssertTrue(Ports.isLCS(health: "OK\nserver_id: abc\n"))
        XCTAssertTrue(Ports.isLCS(health: "LCS is starting"))
        XCTAssertFalse(Ports.isLCS(health: "OK"))
        XCTAssertEqual(ServerSupervisor.taken(8081, by: .account("Sam")), "LCS already runs in Sam’s account on this Mac, on port 8081.")
        // launchd runs as root, whoever is logged in.
        XCTAssertTrue(Ports.otherUsers(running: "launchd").contains(0))
        XCTAssertEqual(Ports.otherUsers(running: "no-such-program"), [])
    }

    func testBroadFolders() {
        let ask = { (path: String, disk: String?) in BroadFolder(path, home: "/Users/sam", diskName: disk) }
        XCTAssertEqual(ask("/Users/sam/", nil), .home)
        XCTAssertEqual(ask("/", "Macintosh HD"), .disk("Macintosh HD"))
        XCTAssertEqual(ask("/Volumes/USB", "USB"), .disk("USB"))
        XCTAssertEqual(ask("/Users", nil), .homes)
        XCTAssertEqual(ask("/Applications", nil), .system)
        for fine in ["/Users/sam/Comics", "/Volumes/Comics", "/Users/sam/Documents"] { XCTAssertNil(ask(fine, nil), fine) }
        XCTAssertEqual(BroadFolder.comics(among: ["Music", "Old Comics", ".comics", "comics"]), "comics")
        XCTAssertEqual(BroadFolder.comics(among: ["Music", "Webcomics"]), "Webcomics")
        XCTAssertNil(BroadFolder.comics(among: ["Music"]))
    }

    func testOnlyOneCopyHasTheLock() throws {
        let file = tmp.appendingPathComponent("lcs.lock")
        let other = open(file.path, O_RDWR | O_CREAT, 0o600)
        XCTAssertEqual(flock(other, LOCK_EX | LOCK_NB), 0)
        XCTAssertFalse(OneCopy.take(file))
        close(other)
        XCTAssertTrue(OneCopy.take(file))
        XCTAssertTrue(OneCopy.take(file), "its own")
        OneCopy.letGo()
    }

    func testReconnectingAfterAnErrorNumber() {
        XCTAssertNil(Drives.trouble(0))
        XCTAssertNil(Drives.trouble(EEXIST), "connected already")
        XCTAssertEqual(Drives.trouble(EAUTH), .login)
        XCTAssertEqual(Drives.trouble(EHOSTUNREACH), .unreachable)
        XCTAssertEqual(Drives.trouble(-6600), .failed)
        XCTAssertEqual(Drives.withoutPassword(URL(string: "smb://me:secret@nas/My%20Comics")!)?.absoluteString,
                       "smb://me@nas/My%20Comics")
    }

    // MARK: a server that hangs

    /// A helper that doesn't end when asked to.
    private func stubbornHelper() throws {
        try "#!/bin/sh\ntrap '' TERM\ntouch '\(argsFile.path)'\nwhile :; do sleep 0.1; done\n"
            .write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
    }

    func testRestartWaitsForAHelperThatWontEndWithoutHoldingUpTheWindow() async throws {
        try stubbornHelper()
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        try await until("running") { FileManager.default.fileExists(atPath: self.argsFile.path) }
        let first = try XCTUnwrap(s.helperPID)
        let began = Date()
        s.restart()
        XCTAssertLessThan(Date().timeIntervalSince(began), 2)
        XCTAssertNil(s.helperPID, "two would fight over the port and the library")
        XCTAssertEqual(s.status()["state"] as? String, "starting")
        try await until("a new one", 8) { s.helperPID != nil }
        XCTAssertNotEqual(kill(first, 0), 0)
    }

    func testQuitNeverTakesMoreThanFiveSeconds() async throws {
        try stubbornHelper()
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        try await until("running") { FileManager.default.fileExists(atPath: self.argsFile.path) }
        let pid = try XCTUnwrap(s.helperPID)
        let began = Date()
        s.stop(quitting: true)
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
        XCTAssertNotEqual(kill(pid, 0), 0)
    }

    func testStoppingWhileWaitingForAnOldHelperStaysStopped() async throws {
        let s = make(FakeDrives(), oldHelper: { _ in true })
        try "4242\n".write(to: tmp.appendingPathComponent("support/helper.pid"), atomically: true, encoding: .utf8)
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertEqual(s.status()["state"] as? String, "starting")
        s.stop()
        try await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertEqual(s.status()["state"] as? String, "stopped")
    }

    /// LCS crashed and was opened again before its server had noticed.
    func testWaitsForTheHelperOfAnLCSThatCrashed() async throws {
        let port = ServerSupervisor.nextFreePort(after: 18500)
        defaults.set(port, forKey: "port")
        listener = try listen(port)
        var there = true
        let s = make(FakeDrives(), oldHelper: { $0 == 4242 && there })
        try "4242\n".write(to: tmp.appendingPathComponent("support/helper.pid"), atomically: true, encoding: .utf8)
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertNil(s.helperPID)
        XCTAssertEqual(s.status()["state"] as? String, "starting")
        XCTAssertNil(problem(s), "no other app has the port")
        close(listener)
        listener = -1
        there = false
        try await until("serves by itself") { s.helperPID != nil }
    }

    func testAnOrphanIsToldByItsParentAndName() throws {
        // Not the test host: launchd starts that one, as it would an orphan's new parent.
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        defer { child.terminate() }
        XCTAssertFalse(ServerSupervisor.isOrphan(child.processIdentifier, named: "sleep"), "its parent is there")
        XCTAssertFalse(ServerSupervisor.isOrphan(99_999_999, named: "gutter-server"))
    }

    func testAServerThatStopsAnsweringIsStartedAgain() async throws {
        let s = make()
        s.patience.poll = 0.2
        s.patience.frozenPolls = 3
        try s.addFolder(try folder("comics"))
        s.boot()
        let first = try XCTUnwrap(s.helperPID)
        try await Task.sleep(nanoseconds: 1_500_000_000)
        XCTAssertEqual(s.helperPID, first, "one that has never answered may still be busy with an update")
        listener = try listen(try XCTUnwrap(s.status()["port"] as? Int))
        answerStatus(listener)
        try await until("running") { s.status()["state"] as? String == "running" }
        XCTAssertTrue(s.status()["frozeAt"] is NSNull)
        shutdown(listener, SHUT_RDWR)
        close(listener)
        listener = -1
        try await until("noticed") { s.status()["frozeAt"] is Int }
        XCTAssertEqual(problem(s), "crash")
        try await until("started again") { s.helperPID != nil && s.helperPID != first }
        s.dismissFroze()
        XCTAssertTrue(s.status()["frozeAt"] is NSNull)
    }

    func testWakingUpAsksEverythingAtOnce() async throws {
        let fake = FakeDrives()
        fake.status = EHOSTUNREACH
        let (s, _) = try await makeWithLostShare(fake)
        s.patience.reconnect = 600
        try await until("tried") { self.folders(s).last?["why"] as? String == "unreachable" }
        try await Task.sleep(nanoseconds: 500_000_000)
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        let before = fake.connects
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        try await until("tried again") { fake.connects > before }
    }

    // MARK: matching data

    private var config: URL { tmp.appendingPathComponent("support/config.yaml") }
    private func matching(_ s: ServerSupervisor) -> String? { s.status()["matchingData"] as? String }

    func testMatchingDataReadsAHandWrittenPath() throws {
        let s = make()
        XCTAssertTrue(s.status()["matchingData"] is NSNull)
        for (line, want) in [
            ("localcv_db_path: /data/localcv.db", "/data/localcv.db"),
            ("localcv_db_path: /data/local cv.db  # mine", "/data/local cv.db"),
            ("localcv_db_path: \"/data/a \\\"b\\\".db\" # mine", "/data/a \"b\".db"),
            ("localcv_db_path: '/data/it''s.db'", "/data/it's.db"),
            ("localcv_db_path: \"\"", nil),
            ("localcv_db_path:", nil),
            ("# localcv_db_path: /data/off.db", nil),
        ] as [(String, String?)] {
            try "port: 1\n\(line)\n".write(to: config, atomically: true, encoding: .utf8)
            XCTAssertEqual(matching(s), want, line)
        }
    }

    func testSetMatchingDataChangesOnlyItsLine() throws {
        let s = make()
        let before = "# my notes\ncache_max_items: 50\nmylar_url: http://x\n"
        try before.write(to: config, atomically: true, encoding: .utf8)
        for path in ["/data/local cv.db", "/data/a \"b\" \\ it's # é.db"] {
            try s.setMatchingData(URL(fileURLWithPath: path))
            XCTAssertEqual(matching(s), path)
            XCTAssertTrue(try String(contentsOf: config, encoding: .utf8).hasPrefix(before))
        }
        try s.setMatchingData(nil)
        XCTAssertNil(matching(s))
        XCTAssertEqual(try String(contentsOf: config, encoding: .utf8), before)
    }

    func testMatchingDataSurvivesAStart() throws {
        let s = make()
        try s.setMatchingData(URL(fileURLWithPath: "/data/localcv.db"))
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertNotNil(s.helperPID)
        XCTAssertEqual(matching(s), "/data/localcv.db")
    }

    // MARK: writing details into the comics

    private func writesOff() throws -> String? {
        ServerSupervisor.configValue(try String(contentsOf: config, encoding: .utf8), key: "writeback_disabled")
    }

    func testANewSetupWritesNothingIntoComics() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        XCTAssertNotNil(s.helperPID)
        XCTAssertEqual(try writesOff(), "true")
    }

    /// LCS 1.3 turned writing off at each start, whatever its status page had saved. After
    /// the update that saved answer must not start counting; the switch's own must.
    func testAnUpdateStartsWithWritingOffAndThenKeepsTheChoice() async throws {
        let s = make()
        try "port: 1\nwriteback_disabled: false\n".write(to: config, atomically: true, encoding: .utf8)
        try s.addFolder(try folder("comics"))
        s.boot()
        let first = try XCTUnwrap(s.helperPID)
        XCTAssertEqual(try writesOff(), "true")
        // Settings turns it on: the server saves that.
        let text = try String(contentsOf: config, encoding: .utf8)
        try text.replacingOccurrences(of: "writeback_disabled: true", with: "writeback_disabled: false")
            .write(to: config, atomically: true, encoding: .utf8)
        s.restart()
        try await until("it started again") { s.helperPID != nil && s.helperPID != first }
        XCTAssertEqual(try writesOff(), "false")
    }

    func testStartingOverTurnsWritingOffAgain() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        let text = try String(contentsOf: config, encoding: .utf8)
        try text.replacingOccurrences(of: "writeback_disabled: true", with: "writeback_disabled: false")
            .write(to: config, atomically: true, encoding: .utf8)
        s.startOverNext()
        StartOver(support: tmp.appendingPathComponent("support"), defaults: defaults, domain: suite).runIfAsked()
        XCTAssertNil(defaults.string(forKey: StartOver.failedKey))
        XCTAssertFalse(FileManager.default.fileExists(atPath: config.path))

        let fresh = make()
        try fresh.addFolder(try folder("comics"))
        fresh.boot()
        XCTAssertNotNil(fresh.helperPID)
        XCTAssertEqual(try writesOff(), "true")
    }

    func testMatchingDataNeverOverwritesAnUnreadableConfig() throws {
        let s = make()
        let bytes = Data([0x61, 0x3A, 0x20, 0xFF, 0xFE, 0x0A]) // not UTF-8
        try bytes.write(to: config)
        XCTAssertThrowsError(try s.setMatchingData(URL(fileURLWithPath: "/data/localcv.db")))
        XCTAssertEqual(try Data(contentsOf: config), bytes)
    }

    func testMatchingDataPanel() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        let pid = try XCTUnwrap(s.helperPID)
        try ServerChannel.useMatchingData(nil, supervisor: s) // cancelled
        XCTAssertEqual(s.helperPID, pid, "cancel must not restart the server")
        XCTAssertNil(matching(s))

        let wrong = tmp.appendingPathComponent("notes.txt")
        try "hello".write(to: wrong, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ServerChannel.useMatchingData(wrong, supervisor: s))
        XCTAssertEqual(s.helperPID, pid)
        XCTAssertNil(matching(s))

        let db = tmp.appendingPathComponent("localcv.db")
        try Data("SQLite format 3\0rest".utf8).write(to: db)
        try ServerChannel.useMatchingData(db, supervisor: s)
        XCTAssertEqual(matching(s), db.path)
        XCTAssertNotEqual(s.helperPID, pid, "the server reads the path at start")
    }

    // MARK: diagnostics

    func testDiagnosticsHoldsNoSecrets() throws {
        let account = Keychain.comicVineAccount
        XCTAssertTrue(Keychain.setPassword("p&w secret", service: service))
        XCTAssertTrue(Keychain.setPassword("cv-key-123", service: service, account: account))
        defer { Keychain.setPassword(nil, service: service, account: account) }
        let s = make()
        try "metron_pass: metron-pw\napi_key: \"app-key\"\npush:\n  register_secret: nested-secret\n".write(to: config, atomically: true, encoding: .utf8)
        var log = (1...300).map { "line \($0)." }
        log += ["pw p&w secret", "GET /x?apiKey=p%26w%20secret", "url api_key=cv-key-123", "metron-pw app-key nested-secret",
                "arcsync: http://ryan:myl@r-pw@nas:8090/api refused",
                "GET /y?token=unknown-token&a=1"]
        try log.joined(separator: "\n").write(to: s.logURL, atomically: true, encoding: .utf8)
        try s.addFolder(try folder("comics"))

        let d = s.diagnostics()
        for secret in ["p&w secret", "p%26w%20secret", "cv-key-123", "metron-pw", "app-key", "unknown-token",
                       "nested-secret", "ryan:", "r-pw"] {
            XCTAssertFalse(d.contains(secret), secret)
        }
        XCTAssertTrue(d.contains("http://•••@nas:8090/api refused"))
        XCTAssertTrue(d.contains("State: stopped"))
        XCTAssertTrue(d.contains("Port: \(s.status()["port"] as? Int ?? 0)"))
        XCTAssertTrue(d.contains("‹folder 1› (online"))
        XCTAssertFalse(d.contains(tmp.path), "where the folder is")
        XCTAssertFalse(d.contains(NSHomeDirectory()))
        XCTAssertTrue(d.contains("Annual folders shown inside other series (not counted as series): unknown"))
        XCTAssertTrue(ServerSupervisor.tuckedAnnualsLine(3).hasSuffix("(not counted as series): 3"))
        XCTAssertTrue(d.contains("line 300."))
        XCTAssertFalse(d.contains("line 100."), "only the last 200 lines")
    }

    func testTheReportSaysWhatThisMacIs() throws {
        let s = make()
        try Data(count: 5_000_000).write(to: tmp.appendingPathComponent("support/gutter.db"))
        defaults.set(1_798_747_501_000, forKey: "flutter.mac_last_scan")
        XCTAssertFalse(s.diagnostics().contains("Errors in the window:"))
        XCTAssertTrue(s.diagnostics(window: ["a page broke"]).contains("Errors in the window:\na page broke\nLog:"))
        let lines = s.diagnostics(series: 12, issues: 340).components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("Series: 12"))
        XCTAssertTrue(lines.contains("Library size: 340 issues, library file 5 MB"))
        XCTAssertTrue(lines.contains("Last scan: \(ProblemReport.stamp(Date(timeIntervalSince1970: 1_798_747_501)))"))
        XCTAssertTrue(lines.contains("Memory: \(ProcessInfo.processInfo.physicalMemory >> 30) GB"))
        XCTAssertFalse(lines.contains("Chip: unknown"))
        XCTAssertFalse(lines.contains("Free space: unknown"))
    }

    func testTheReportGoesOnInTheOlderLog() throws {
        let s = make()
        let old = tmp.appendingPathComponent("support/helper.log.1")
        try (1...300).map { "old \($0)." }.joined(separator: "\n").write(to: old, atomically: true, encoding: .utf8)
        try "new 1.\n".write(to: s.logURL, atomically: true, encoding: .utf8)
        let log = try XCTUnwrap(s.diagnostics().components(separatedBy: "Log:\n").last).split(separator: "\n")
        XCTAssertEqual(log.count, 200)
        XCTAssertEqual(log.last, "new 1.")
        XCTAssertEqual(log.first, "old 102.")
    }

    // MARK: a key the keychain won't give, a full disk

    private func until(_ what: String, _ ok: () -> Bool) async throws {
        for _ in 0..<100 where !ok() { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(ok(), what)
    }

    func testABlockedKeyIsSaidAndCanBeSavedAgain() async throws {
        var status = errSecAuthFailed
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults, helperURL: helper,
                                 keychainService: service, readKey: { _ in (nil, status) })
        sup = s
        defer { Keychain.setPassword(nil, service: service, account: Keychain.comicVineAccount) }
        XCTAssertEqual(s.status()["keyBlocked"] as? Bool, false, "nobody has asked yet")
        var told = 0
        s.observe { told += 1 }
        XCTAssertFalse(s.hasComicVineKey())
        XCTAssertEqual(s.status()["keyBlocked"] as? Bool, true)
        try await until("told") { told > 0 }
        XCTAssertTrue(s.setComicVineKey("new-key"))
        XCTAssertEqual(s.status()["keyBlocked"] as? Bool, false)
        XCTAssertEqual(Keychain.password(service: service, account: Keychain.comicVineAccount), "new-key")
        // No key at all isn't a blocked one.
        status = errSecItemNotFound
        XCTAssertFalse(s.hasComicVineKey())
        XCTAssertEqual(s.status()["keyBlocked"] as? Bool, false)
    }

    func testAnAlmostFullDiskIsSaid() async throws {
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults, helperURL: helper,
                                 keychainService: service, freeSpace: { _ in 640_000_000 })
        sup = s
        try await until("said") { s.status()["lowSpace"] as? String == "640 MB" }
        XCTAssertNil(s.status()["problem"] as? String, "comics can still be served")
    }

    func testKeychainItemsNameLCS() {
        let account = Keychain.comicVineAccount
        defer { Keychain.setPassword(nil, service: service, account: account) }
        XCTAssertNil(Keychain.savedLabel(service: service, account: account))
        XCTAssertTrue(Keychain.setPassword("k", service: service, account: account))
        XCTAssertEqual(Keychain.savedLabel(service: service, account: account), "\(TestCopy.name ?? "LCS") ComicVine key")
        // One an earlier LCS saved, named after its service.
        let old: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: Keychain.passwordAccount, kSecValueData as String: Data("pw".utf8)]
        XCTAssertEqual(SecItemAdd(old as CFDictionary, nil), errSecSuccess)
        Keychain.nameItems(service: service)
        XCTAssertEqual(Keychain.savedLabel(service: service, account: Keychain.passwordAccount), "\(TestCopy.name ?? "LCS") server password")
        XCTAssertEqual(Keychain.password(service: service), "pw")
    }

    func testStartOverWaitsForTheNextStart() throws {
        let s = make()
        try s.addFolder(try folder("comics"))
        s.boot()
        s.startOverNext()
        XCTAssertNil(s.helperPID)
        XCTAssertEqual(s.state, .stopped, "or LCS would ask before it quits")
        XCTAssertTrue(defaults.bool(forKey: StartOver.askedKey))
        XCTAssertEqual(folders(s).count, 1, "nothing is gone yet")
    }

    // MARK: menu bar

    func testMenuBarWarnsOnlyWhenComicsCantBeServed() {
        for p in ["offline", "port", "crash", "other"] { XCTAssertTrue(StatusMenu.warns(p), p) }
        XCTAssertFalse(StatusMenu.warns(nil))
    }

    func testMenuBarDimsOnlyWhenStoppedWithoutAProblem() {
        XCTAssertTrue(StatusMenu.dims(.stopped, problem: nil))
        XCTAssertFalse(StatusMenu.dims(.stopped, problem: "port"))
        XCTAssertFalse(StatusMenu.dims(.running, problem: nil))
    }

    func testMenuBarLabelNamesTheProblem() {
        XCTAssertEqual(StatusMenu.accessibilityLabel(nil), "LCS: Local Comic Server")
        XCTAssertEqual(StatusMenu.accessibilityLabel("offline"), "LCS: a comics folder is offline")
        XCTAssertEqual(StatusMenu.accessibilityLabel("port"), "LCS: the port is in use by another app")
        XCTAssertEqual(StatusMenu.accessibilityLabel("crash"), "LCS: the server stopped unexpectedly")
        XCTAssertEqual(StatusMenu.accessibilityLabel("other"), "LCS: the server can't start")
    }

    func testMenuBarWarningSitsBesideTheMark() throws {
        let plain = try XCTUnwrap(StatusMenu.icon(warning: false))
        let warning = try XCTUnwrap(StatusMenu.icon(warning: true))
        XCTAssertTrue(plain.isTemplate && warning.isTemplate)
        XCTAssertGreaterThan(warning.size.width, plain.size.width)
        XCTAssertEqual(warning.size.height, plain.size.height)
    }

    func testQRCodeIsPNG() throws {
        let png = try XCTUnwrap(ServerChannel.qrPNG("http://192.168.1.20:18081"))
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
    }

    /// A listening socket on 127.0.0.1:port, like another app holding it.
    private func listen(_ port: Int) throws -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        // As the server has it: closed connections of an earlier test don't hold the port.
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port).bigEndian)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard ok == 0, Darwin.listen(fd, 1) == 0 else { close(fd); throw POSIXError(.EADDRINUSE) }
        return fd
    }
}
