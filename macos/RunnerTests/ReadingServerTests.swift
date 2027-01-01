import XCTest
@testable import SpinRack

@MainActor
final class ReadingServerTests: XCTestCase {
    // Never the real service: tests write a password here and delete it in tearDown.
    private let service = "com.ryanhaines.spinrack.server.readingtests"
    private var tmp: URL!
    private var suite: String!
    private var defaults: UserDefaults!
    private var server: ReadingServer!

    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("reading-\(UUID().uuidString)")
        suite = "spinrack.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        server = ReadingServer(defaults: defaults, keychainService: service, dir: tmp.appendingPathComponent("claude"))
    }

    override func tearDown() async throws {
        Keychain.setPassword(nil, service: service, account: Keychain.readingAccount)
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: tmp)
    }

    private var stamp: String? {
        try? String(contentsOf: server.dir.appendingPathComponent("reading-server.stamp"), encoding: .utf8)
    }

    func testSaveAndEnvironment() throws {
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        XCTAssertEqual(server.environment(), [
            "LCS_READING_URL": "http://nas:8080",
            "LCS_READING_PASSWORD": "reading-pw",
            "LCS_READING_STAMP": try XCTUnwrap(stamp),
            "LCS_CLAUDE_DIR": server.dir.path,
        ])
        let saved = try XCTUnwrap(defaults.persistentDomain(forName: suite))
        XCTAssertFalse("\(saved)".contains("reading-pw"))
    }

    func testStatus() throws {
        XCTAssertTrue(server.status().isEmpty)
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        XCTAssertEqual(server.status() as NSDictionary, ["url": "http://nas:8080", "issuesRead": 12, "passwordReadable": true])
        // As the helper writes it.
        try "2026-12-22T10:00:00Z".write(to: server.dir.appendingPathComponent("claude-last-used"),
                                         atomically: true, encoding: .utf8)
        XCTAssertEqual(server.status()["lastUsed"] as? Int, 1_797_933_600_000)
    }

    private var queuesAllowed: Bool { server.status()["queuesAllowed"] as? Bool ?? false }
    private var matchesAllowed: Bool { server.status()["matchesAllowed"] as? Bool ?? false }
    private var pagesAllowed: Bool { server.status()["pagesAllowed"] as? Bool ?? false }

    /// Each switch, with the file name the helper looks for.
    private func checkSwitch(_ file: String, set: (Bool) -> Bool, isOn: () -> Bool, other: () -> Bool) {
        XCTAssertFalse(set(true), "there is no server to change")
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        XCTAssertFalse(isOn())
        XCTAssertTrue(set(true))
        XCTAssertTrue(isOn())
        XCTAssertFalse(other(), "each switch is its own")
        XCTAssertTrue(FileManager.default.fileExists(atPath: server.dir.appendingPathComponent(file).path))
        XCTAssertTrue(set(false))
        XCTAssertFalse(isOn())
        XCTAssertTrue(set(false), "off twice")
    }

    func testQueuesSwitch() {
        checkSwitch("allow-queues", set: server.setQueuesAllowed, isOn: { queuesAllowed }, other: { matchesAllowed })
    }

    func testMatchesSwitch() {
        checkSwitch("allow-matches", set: server.setMatchesAllowed, isOn: { matchesAllowed }, other: { queuesAllowed })
    }

    func testPagesSwitch() {
        XCTAssertFalse(pagesAllowed, "off until someone turns it on")
        checkSwitch("allow-pages", set: server.setPagesAllowed, isOn: { pagesAllowed }, other: { matchesAllowed || queuesAllowed })
    }

    /// The yes was for that server only.
    func testSwitchesGoOffWithTheServer() {
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        XCTAssertTrue(server.setQueuesAllowed(true) && server.setMatchesAllowed(true) && server.setPagesAllowed(true))
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "new-pw", issuesRead: 12))
        XCTAssertTrue(queuesAllowed && matchesAllowed && pagesAllowed, "only the password changed")
        XCTAssertTrue(server.save(url: "http://other:8080", password: "new-pw", issuesRead: 12))
        XCTAssertFalse(queuesAllowed || matchesAllowed || pagesAllowed)
        XCTAssertTrue(server.setQueuesAllowed(true) && server.setMatchesAllowed(true) && server.setPagesAllowed(true))
        XCTAssertTrue(server.remove())
        XCTAssertFalse(queuesAllowed || matchesAllowed || pagesAllowed)
    }

    func testThisMacsOwnServer() throws {
        XCTAssertTrue(server.save(url: "http://127.0.0.1:8081", password: "one", issuesRead: 12, own: true))
        XCTAssertEqual(server.status()["own"] as? Bool, true)
        XCTAssertTrue(server.setQueuesAllowed(true))
        let first = try XCTUnwrap(stamp)
        server.follow(port: 8081, password: "one")
        XCTAssertEqual(stamp, first, "nothing changed, so a helper that runs goes on")
        server.follow(port: 9000, password: "two")
        XCTAssertNotEqual(stamp, first)
        XCTAssertEqual(server.environment()["LCS_READING_URL"], "http://127.0.0.1:9000")
        XCTAssertEqual(server.environment()["LCS_READING_PASSWORD"], "two")
        XCTAssertTrue(queuesAllowed, "still the same server")
        // Another server: this Mac's goes its own way, and the switches go off.
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "nas", issuesRead: 1))
        XCTAssertNil(server.status()["own"])
        XCTAssertFalse(queuesAllowed)
        server.follow(port: 9001, password: "three")
        XCTAssertEqual(server.environment()["LCS_READING_URL"], "http://nas:8080")
        XCTAssertEqual(server.environment()["LCS_READING_PASSWORD"], "nas")
    }

    /// Typed by hand, as on the iPad: it follows too, once the password shows it's this one.
    func testAnAddressOfThisMacIsItsOwnServer() {
        let here = ["http://192.168.1.20:8081", "http://mac.local:8081"]
        for url in here + ["http://127.0.0.1:8081", "http://localhost:8081"] {
            XCTAssertTrue(server.save(url: url, password: "one", issuesRead: 12))
            XCTAssertTrue(server.setMatchesAllowed(true))
            server.follow(port: 8081, password: "another", addresses: here)
            XCTAssertNil(server.status()["own"], "another password, so perhaps another server")
            server.follow(port: 8081, password: "one", addresses: here)
            XCTAssertEqual(server.status()["own"] as? Bool, true)
            server.follow(port: 9000, password: "two")
            XCTAssertEqual(server.environment()["LCS_READING_URL"], "http://127.0.0.1:9000")
            XCTAssertEqual(server.environment()["LCS_READING_PASSWORD"], "two")
            XCTAssertTrue(matchesAllowed)
        }
        XCTAssertTrue(server.save(url: "http://192.168.1.30:8081", password: "one", issuesRead: 12))
        server.follow(port: 8081, password: "one", addresses: here)
        XCTAssertNil(server.status()["own"], "another computer")
    }

    func testOldExtensionIsNoticedUntilConnectedAgain() throws {
        XCTAssertNil(server.status()["outdated"], "never connected")
        let app = tmp.appendingPathComponent("LCS.app")
        defaults.set(app.path, forKey: "claudeConnectedApp") // as an LCS before the number did
        XCTAssertEqual(server.status()["outdated"] as? Bool, true)
        server.connected(app: app)
        XCTAssertNil(server.status()["outdated"])
        defaults.set(ClaudeExtension.revision - 1, forKey: "claudeConnectedRevision")
        XCTAssertEqual(server.status()["outdated"] as? Bool, true)
    }

    func testConnectedAndMoved() throws {
        let app = tmp.appendingPathComponent("LCS.app")
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        server.connected(app: app, at: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(server.status()["connectedAt"] as? Int, 1_000_000)
        XCTAssertNil(server.status()["moved"])
        let elsewhere = tmp.appendingPathComponent("Moved.app")
        try FileManager.default.moveItem(at: app, to: elsewhere)
        XCTAssertEqual(server.status()["moved"] as? Bool, true)
        server.connected(app: elsewhere)
        XCTAssertNil(server.status()["moved"])
    }

    func testNothingSaved() {
        XCTAssertEqual(server.environment(), ["LCS_READING_STAMP": "", "LCS_CLAUDE_DIR": server.dir.path])
    }

    func testRefusedKeychain() {
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        for status in [errSecInteractionNotAllowed, errSecAuthFailed, errSecItemNotFound] {
            server.readPassword = { _, _ in (nil, status) }
            let env = server.environment()
            XCTAssertEqual(env["LCS_READING_URL"], "http://nas:8080")
            XCTAssertEqual(env["LCS_READING_ERROR"], "keychain")
            XCTAssertNil(env["LCS_READING_PASSWORD"])
        }
    }

    func testStampChangesOnSaveAndGoesOnRemove() throws {
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "one", issuesRead: 1))
        let first = try XCTUnwrap(stamp)
        XCTAssertNotNil(UUID(uuidString: first), "no trailing newline")
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "two", issuesRead: 1))
        XCTAssertNotEqual(try XCTUnwrap(stamp), first)
        XCTAssertTrue(server.remove())
        XCTAssertNil(stamp)
        XCTAssertTrue(server.remove(), "nothing left to remove")
    }

    func testRemoveDeletesThePassword() {
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        XCTAssertTrue(server.remove())
        XCTAssertEqual(Keychain.readSilently(service: service, account: Keychain.readingAccount).status,
                       errSecItemNotFound)
        XCTAssertTrue(server.status().isEmpty)
        XCTAssertNil(server.environment()["LCS_READING_URL"])
    }

    func testFailedKeychainWriteSavesNothing() {
        XCTAssertTrue(server.save(url: "http://old:8080", password: "old-pw", issuesRead: 1))
        let before = server.environment()
        XCTAssertFalse(server.save(url: "http://new:8080", password: "", issuesRead: 2))
        XCTAssertEqual(server.environment(), before)
        server.writePassword = { _, _, _ in false }
        XCTAssertFalse(server.save(url: "http://new:8080", password: "new-pw", issuesRead: 2))
        XCTAssertEqual(server.environment(), before)
        XCTAssertEqual(server.status()["issuesRead"] as? Int, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: server.dir.path), ["reading-server.stamp"])
        XCTAssertFalse(server.remove(), "the password is still there")
        XCTAssertEqual(server.environment(), before)
    }

    /// A running helper keeps its login until the stamp changes, so neither may claim success.
    func testStampThatCantChangeFailsSaveAndRemove() throws {
        XCTAssertTrue(server.save(url: "http://old:8080", password: "old-pw", issuesRead: 1))
        let before = server.environment()
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: server.dir.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: server.dir.path) }
        XCTAssertFalse(server.save(url: "http://new:8080", password: "new-pw", issuesRead: 2))
        XCTAssertEqual(server.environment(), before)
        XCTAssertFalse(server.remove())
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: server.dir.path)
        XCTAssertTrue(server.remove(), "trying again finishes it")
        XCTAssertNil(stamp)
    }

    /// An item another build made can take an update and still refuse to be read.
    func testSaveReplacesAnItemItCantReadBack() {
        var item: String? = "old-pw", foreign = true, fixable = true
        server.writePassword = { value, _, _ in
            item = value
            if value == nil && fixable { foreign = false }
            return true
        }
        server.readPassword = { _, _ in foreign ? (nil, errSecAuthFailed) : (item, errSecSuccess) }
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "new-pw", issuesRead: 1))
        XCTAssertEqual(server.environment()["LCS_READING_PASSWORD"], "new-pw")
        XCTAssertEqual(server.status()["passwordReadable"] as? Bool, true)

        foreign = true; fixable = false
        let before = stamp
        XCTAssertFalse(server.save(url: "http://other:8080", password: "pw", issuesRead: 2))
        XCTAssertEqual(server.status()["url"] as? String, "http://nas:8080")
        XCTAssertEqual(server.status()["passwordReadable"] as? Bool, false)
        XCTAssertEqual(stamp, before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: server.dir.path), ["reading-server.stamp"])
        XCTAssertNil(item, "the password it couldn't read is deleted")
    }

    /// A7: after a failed removal the server is still listed, so Remove can be pressed again.
    func testFailedRemovalLeavesTheServerListed() throws {
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: server.dir.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: server.dir.path) }
        XCTAssertFalse(server.remove())
        XCTAssertEqual(server.status()["url"] as? String, "http://nas:8080")
        XCTAssertEqual(server.status()["issuesRead"] as? Int, 12)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: server.dir.path)
        XCTAssertTrue(server.remove())
        XCTAssertTrue(server.status().isEmpty)
    }

    func testDiagnosticsLeavesOutTheReadingPassword() throws {
        let support = tmp.appendingPathComponent("support")
        let sup = ServerSupervisor(support: support, defaults: defaults, helperURL: nil, keychainService: service)
        XCTAssertTrue(server.save(url: "http://nas:8080", password: "reading-pw", issuesRead: 12))
        try "said reading-pw here\n".write(to: sup.logURL, atomically: true, encoding: .utf8)
        let d = sup.diagnostics()
        XCTAssertTrue(d.contains("said ••• here"))
        XCTAssertFalse(d.contains("nas:8080"))
    }
}
