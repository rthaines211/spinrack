import AppIntents
import AppKit
import XCTest
@testable import SpinRack

/// LCS in Finder and in Shortcuts: a comic's cover as its icon, "Add to LCS", the three actions.
@MainActor
final class FinderTests: XCTestCase {
    private var tmp: URL!

    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("finder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }

    /// The comic LCS comes with.
    nonisolated static func sample() throws -> URL {
        let u = Bundle.main.bundleURL.appendingPathComponent(
            "Contents/Frameworks/App.framework/Resources/flutter_assets/assets/sample/pepper_carrot_001.cbz")
        guard FileManager.default.fileExists(atPath: u.path) else { throw XCTSkip("no sample comic in the app") }
        return u
    }

    // MARK: covers

    private func zip(_ name: String, _ files: [(String, String)], stored: Bool = false) throws -> URL {
        let dir = tmp.appendingPathComponent(UUID().uuidString), out = tmp.appendingPathComponent(name)
        for (path, text) in files {
            let f = dir.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: f)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.currentDirectoryURL = dir
        p.arguments = ["-q", "-X", "-D"] + (stored ? ["-0"] : []) + [out.path] + files.map(\.0)
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        return out
    }

    func testTheFirstPageIsTheServersFirstPage() throws {
        let long = String(repeating: "first page ", count: 500)
        for stored in [false, true] {
            let u = try zip("\(stored).cbz", [
                ("Saga/10.jpg", "ten"), ("Saga/2.jpg", long), ("Saga/3.JPG", "three"), ("ComicInfo.xml", "<x/>"),
                ("__MACOSX/Saga/._01.jpg", "junk"), ("Saga/._1.jpg", "junk"),
            ], stored: stored)
            XCTAssertEqual(ComicCover.page(of: u), Data(long.utf8), "stored: \(stored)")
        }
    }

    /// archive/pageorder.go's own examples.
    func testPageOrder() {
        func first(_ names: String...) -> String {
            String(decoding: names.map { Array($0.utf8) }.filter(ComicCover.isPage).min(by: ComicCover.comesFirst) ?? [], as: UTF8.self)
        }
        XCTAssertEqual(first("10.jpg", "9.jpg", "a.jpg"), "9.jpg")
        XCTAssertEqual(first("1.jpg", "01.jpg"), "01.jpg")
        XCTAssertEqual(first("001.jpg", "cover.jpg"), "cover.jpg")
        XCTAssertEqual(first("Saga 001.jpg", "Saga - Cover.jpg", "Saga 000.jpg"), "Saga - Cover.jpg")
        XCTAssertEqual(first("a.jpg", "back cover.jpg"), "a.jpg")
        XCTAssertEqual(first("a.jpg", "discover.jpg"), "a.jpg")
        XCTAssertEqual(first("x/cover.jpg", "a/2.jpg"), "a/2.jpg", "only before the pages beside it")
        XCTAssertEqual(first("notes.txt", "jpg", "1.webp"), "1.webp")
    }

    func testWhatIsNoComicHasNoCover() throws {
        let text = tmp.appendingPathComponent("text.cbz"), empty = tmp.appendingPathComponent("empty.cbz")
        try Data("not a zip at all, but longer than an end record".utf8).write(to: text)
        try Data().write(to: empty)
        XCTAssertNil(ComicCover.page(of: text))
        XCTAssertNil(ComicCover.page(of: empty))
        XCTAssertNil(ComicCover.page(of: tmp.appendingPathComponent("gone.cbz")))
        XCTAssertNil(ComicCover.page(of: try zip("words.cbz", [("a.txt", "x")])))
        // Cut short, or with any one byte of its list wrong: no cover maybe, never a crash.
        let whole = try Data(contentsOf: try zip("whole.cbz", [("1.jpg", "one one one one"), ("2.jpg", "two")]))
        for n in 0..<whole.count {
            try whole.prefix(n).write(to: text)
            _ = ComicCover.page(of: text)
            var bad = whole
            bad[n] = 0xFF
            try bad.write(to: text)
            _ = ComicCover.page(of: text)
        }
    }

    func testTheSamplesCover() throws {
        let page = try XCTUnwrap(ComicCover.page(of: try Self.sample()))
        XCTAssertEqual(page.count, 279_165)
        let small = try XCTUnwrap(ComicCover.picture(page, side: 64))
        XCTAssertEqual(max(small.width, small.height), 64)
        XCTAssertEqual(ComicCover.fit(small, in: CGSize(width: 32, height: 32)).height, 32)
    }

    func testBothExtensionsAreInTheApp() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let app = try XCTUnwrap(Bundle.main.bundleIdentifier)
        for (name, point) in [("Thumbnail", "com.apple.quicklook.thumbnail"), ("Preview", "com.apple.quicklook.preview")] {
            let b = try XCTUnwrap(Bundle(url: plugins.appendingPathComponent("LCS Cover \(name).appex")), name)
            XCTAssertEqual(b.bundleIdentifier, "\(app).\(name.lowercased())", "macOS wants the app's id in front")
            let e = try XCTUnwrap(b.infoDictionary?["NSExtension"] as? [String: Any])
            XCTAssertEqual(e["NSExtensionPointIdentifier"] as? String, point)
            XCTAssertEqual(e["NSExtensionPrincipalClass"] as? String, "LCSCover\(name).Cover\(name)")
            XCTAssertEqual(b.infoDictionary?["CFBundleVersion"] as? String, Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
        }
    }

    // MARK: Add to LCS

    func testAddToLCSHandsTheFoldersOver() async throws {
        var got: [URL] = []
        let service = FolderService { got += $0 }
        let board = NSPasteboard(name: .init("lcs-tests-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects([tmp as NSURL])
        var problem: NSString = ""
        service.addToLCS(board, userData: nil, error: &problem)
        XCTAssertEqual(got, [], "only once Finder has its answer")
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(got.map(\.standardizedFileURL.path), [tmp.standardizedFileURL.path])
        XCTAssertEqual(problem, "")
        board.clearContents()
        service.addToLCS(board, userData: nil, error: &problem)
        XCTAssertNotEqual(problem, "")
    }

    func testOnlyADownloadIsInFindersMenu() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let service = try XCTUnwrap((info["NSServices"] as? [[String: Any]])?.first)
        XCTAssertTrue(FolderService.instancesRespond(to: NSSelectorFromString("\(service["NSMessage"] as? String ?? ""):userData:error:")))
        XCTAssertEqual(service["NSPortName"] as? String, info["CFBundleName"] as? String)
        XCTAssertNotNil(service["NSRequiredContext"] as? [String: Any], "without it macOS hides the item")
        let comics = (info["CFBundleDocumentTypes"] as? [[String: Any]])?.first { $0["CFBundleTypeName"] as? String == "Comic" }
        let types = service["NSSendFileTypes"] as? [String]
        switch comics?["LSHandlerRank"] as? String {
        case "Alternate": XCTAssertEqual(types, ["public.folder"])
        default: XCTAssertEqual(types, ["com.ryanhaines.spinrack.nothing"])
        }
    }

    // MARK: Shortcuts

    /// With the real server, a made-up library and a port of its own.
    func testTheThreeActions() async throws {
        let suite = "finder-tests-\(UUID().uuidString)", service = "com.ryanhaines.spinrack.server.finder-tests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(ServerSupervisor.nextFreePort(after: 18400), forKey: "port")
        let s = ServerSupervisor(support: tmp.appendingPathComponent("support"), defaults: defaults,
                                 helperURL: Bundle.main.url(forAuxiliaryExecutable: ServerSupervisor.helperName),
                                 keychainService: service)
        s.patience.poll = 0.3
        defer {
            s.stop()
            Keychain.setPassword(nil, service: service)
            defaults.removePersistentDomain(forName: suite)
        }
        let actions = ShortcutActions(server: s, patience: 40)
        func refusal(_ work: () async throws -> String) async -> String {
            do { return "did: " + (try await work()) } catch { return error.localizedDescription }
        }
        var said = await refusal(actions.start)
        XCTAssertEqual(said, "LCS has no comics folder yet. Open LCS and add one.")
        XCTAssertEqual(actions.stop(), "LCS’s server is already off.")
        said = await refusal(actions.scan)
        XCTAssertEqual(said, "LCS’s server is off. Use the Start Comic Server action first.")

        let comics = tmp.appendingPathComponent("Comics/Pepper&Carrot")
        try FileManager.default.createDirectory(at: comics, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: try Self.sample(), to: comics.appendingPathComponent("Pepper&Carrot 001.cbz"))
        try s.addFolder(comics.deletingLastPathComponent())
        said = try await actions.start()
        XCTAssertEqual(said, "LCS’s server is on.")
        said = try await actions.start()
        XCTAssertEqual(said, "LCS’s server is already on.")
        said = try await actions.scan()
        XCTAssertEqual(said, "LCS looked through your comics folders: 1 series.")
        XCTAssertEqual(actions.stop(), "LCS’s server is off. Your devices can’t read from this Mac until it’s started again.")
        XCTAssertEqual(s.state, .stopped)
    }

    /// Xcode writes what Shortcuts shows into the app as it builds; without it there is nothing.
    func testShortcutsFindsTheActions() throws {
        let u = try XCTUnwrap(Bundle.main.url(forResource: "extract", withExtension: "actionsdata", subdirectory: "Metadata.appintents"))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: u)) as? [String: Any])
        let actions = try XCTUnwrap(json["actions"] as? [String: Any])
        XCTAssertEqual(Set(actions.keys), ["StartServerIntent", "StopServerIntent", "ScanFoldersIntent"])
    }

    // MARK: how long it takes to open

    func testTheLaunchLine() {
        XCTAssertEqual(LaunchClock.line([("app", 0.204), ("usable", 1.5)]), "opened: app 0.20 s, usable 1.50 s")
        let t = LaunchClock.sinceStart()
        XCTAssertGreaterThan(t, 0)
        XCTAssertLessThan(t, 3600)
    }
}
