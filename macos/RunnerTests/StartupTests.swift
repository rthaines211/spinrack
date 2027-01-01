import AppKit
import XCTest
@testable import SpinRack

final class StartupTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("startup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: tmp) }

    // MARK: why the server stopped

    func testTheServersOwnReasonWins() {
        let log = "2026/12/31 10:00:00 failed: x\n2026/12/31 10:00:00 stopped because: The disk is full. Free up some space.\n"
        XCTAssertEqual(StopReason.text(log: log, signal: nil), "The disk is full. Free up some space.")
    }

    func testReasonsTheServerCantGive() {
        XCTAssertEqual(StopReason.text(log: "", signal: nil), StopReason.unknown)
        XCTAssertEqual(StopReason.text(log: "", signal: SIGKILL), StopReason.memory)
        XCTAssertEqual(StopReason.text(log: "a\nfatal error: runtime: out of memory\n", signal: SIGABRT), StopReason.memory)
        XCTAssertEqual(StopReason.text(log: "a\npanic: index out of range\n\ngoroutine 1:\n", signal: nil), StopReason.mistake)
        XCTAssertEqual(StopReason.text(log: "", signal: SIGSEGV), StopReason.mistake)
        // A comic with such a name is no reason.
        XCTAssertEqual(StopReason.text(log: "reading Don't panic: 001.cbz\n", signal: nil), StopReason.unknown)
    }

    func testOnlyThisStartsLinesAreRead() throws {
        let log = tmp.appendingPathComponent("helper.log")
        let old = "stopped because: Old.\n"
        try (old + "new\n").write(to: log, atomically: true, encoding: .utf8)
        XCTAssertEqual(StopReason.tail(of: log, from: UInt64(old.utf8.count)), "new\n")
        XCTAssertEqual(StopReason.tail(of: log, from: 0, limit: 4), "new\n")
        XCTAssertEqual(StopReason.tail(of: log, from: UInt64((old + "new\n").utf8.count)), "")
        // The server emptied it since.
        XCTAssertEqual(StopReason.tail(of: log, from: 5_000_000), old + "new\n")
        XCTAssertEqual(StopReason.tail(of: tmp.appendingPathComponent("none"), from: 0), "")
    }

    // MARK: moving to Applications

    private func copy(_ version: String, _ build: String, id: String = "lcs") -> ApplicationMover.Copy {
        .init(bundleID: id, version: version, build: build)
    }

    func testAnLCSThatIsThereIsNeverReplacedUnasked() {
        let own = copy("1.3.0", "19"), at = URL(fileURLWithPath: "/Applications/LCS.app")
        func plan(_ there: ApplicationMover.Copy?, exists: Bool = true, writable: Bool = true) -> ApplicationMover.Plan {
            ApplicationMover.plan(own: own, target: at, exists: exists, there: there, writable: writable)
        }
        XCTAssertEqual(plan(nil, exists: false), .move)
        XCTAssertEqual(plan(own), .openSame)
        XCTAssertEqual(plan(copy("1.2.0", "9")), .replace(copy("1.2.0", "9")))
        XCTAssertEqual(plan(copy("1.4.0", "100")), .openNewer(copy("1.4.0", "100")))
        XCTAssertEqual(plan(copy("1.2.0", "9"), writable: false), .blocked(copy("1.2.0", "9")))
        XCTAssertEqual(plan(copy("1.2.0", "9", id: "other")), .blocked(nil))
        XCTAssertEqual(plan(nil), .blocked(nil), "something there that isn't an app")
    }

    func testWhereItGoes() {
        let all = URL(fileURLWithPath: "/Applications"), mine = URL(fileURLWithPath: "/Users/me/Applications")
        func target(there: String?, writable: [URL]) -> String {
            ApplicationMover.target(name: "LCS.app", folders: [all, mine], exists: { $0.path == there },
                                    writable: { u in writable.contains { $0.path == u.path } }).path
        }
        XCTAssertEqual(target(there: nil, writable: [all, mine]), "/Applications/LCS.app")
        XCTAssertEqual(target(there: nil, writable: [mine]), "/Users/me/Applications/LCS.app")
        XCTAssertEqual(target(there: "/Users/me/Applications/LCS.app", writable: [all, mine]), "/Users/me/Applications/LCS.app")
    }

    private func app(_ folder: String, _ version: String) throws -> URL {
        let u = tmp.appendingPathComponent(folder).appendingPathComponent("LCS.app")
        try FileManager.default.createDirectory(at: u.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "lcs", "CFBundleShortVersionString": version, "CFBundleVersion": "1"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: u.appendingPathComponent("Contents/Info.plist"))
        return u
    }

    func testTheOldOneIsKeptInTheTrash() throws {
        let new = try app("image", "2"), old = try app("Applications", "1"), bin = tmp.appendingPathComponent("trash.app")
        try ApplicationMover.install(new, at: old) { try FileManager.default.moveItem(at: $0, to: bin); return bin }
        XCTAssertEqual(ApplicationMover.Copy(at: old)?.version, "2")
        XCTAssertEqual(ApplicationMover.Copy(at: bin)?.version, "1")
        XCTAssertEqual(ApplicationMover.Copy(at: new)?.version, "2")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: old.deletingLastPathComponent().path), ["LCS.app"])
    }

    func testAFailedMoveLeavesTheOldOne() throws {
        let new = try app("image", "2"), old = try app("Applications", "1")
        struct No: Error {}
        XCTAssertThrowsError(try ApplicationMover.install(new, at: old) { _ in throw No() })
        XCTAssertThrowsError(try ApplicationMover.install(tmp.appendingPathComponent("gone.app"), at: old) { _ in nil })
        XCTAssertEqual(ApplicationMover.Copy(at: old)?.version, "1")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: old.deletingLastPathComponent().path), ["LCS.app"])
    }

    // MARK: starting and closing

    func testLoginStart() {
        let open = { NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
                                            targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                            transactionID: AETransactionID(kAnyTransactionID)) }
        XCTAssertFalse(AppDelegate.isLoginStart(nil))
        XCTAssertFalse(AppDelegate.isLoginStart(open()))
        let login = open()
        login.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
        XCTAssertTrue(AppDelegate.isLoginStart(login))
    }

    @MainActor
    func testTheClosedTipShowsOnceAndOnlyWhileServing() throws {
        let suite = "spinrack.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(WindowClosedTip.isDue(.running, defaults: defaults))
        XCTAssertFalse(WindowClosedTip.isDue(.stopped, defaults: defaults))
        defaults.set(true, forKey: WindowClosedTip.shownKey)
        XCTAssertFalse(WindowClosedTip.isDue(.running, defaults: defaults))
    }

    /// Wide enough for its title and high enough for every line (they were cut off).
    @MainActor func testTipShowsAllItsWords() {
        let page = WindowClosedTip.page(ok: NSButton(title: "OK", target: nil, action: nil))
        page.setFrameSize(page.fittingSize)
        page.layoutSubtreeIfNeeded()
        XCTAssertEqual(page.frame.width, 292)
        for case let label as NSTextField in page.subviews {
            let needs = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: 260, height: 1000))
            XCTAssertGreaterThanOrEqual(label.frame.width + 1, needs.width)
            XCTAssertGreaterThanOrEqual(label.frame.height + 1, needs.height)
            XCTAssertTrue(page.bounds.contains(label.frame))
        }
    }

    /// Each folder macOS guards has LCS's reason under its question.
    func testEveryFolderQuestionHasAReason() {
        for place in ["DocumentsFolder", "DesktopFolder", "DownloadsFolder", "RemovableVolumes", "NetworkVolumes", "FileProviderDomain"] {
            let why = Bundle.main.object(forInfoDictionaryKey: "NS\(place)UsageDescription") as? String
            XCTAssertTrue(why?.contains("iPad") == true, place)
        }
    }

    /// Dropped things: folders are added, and a file, or an app that only looks like one, gets
    /// an answer instead.
    func testDroppedFoldersApartFromFiles() throws {
        let fm = FileManager.default
        let folder = tmp.appendingPathComponent("My Comics"), app = tmp.appendingPathComponent("Reader.app")
        let comic = tmp.appendingPathComponent("Saga 001.cbz")
        for d in [folder, app] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        try Data("x".utf8).write(to: comic)
        let found = FolderDrop.sort([comic, folder, app, tmp.appendingPathComponent("gone")])
        XCTAssertEqual(found.folders, [folder.path])
        XCTAssertEqual(found.files.map { ($0 as NSString).lastPathComponent }, ["Saga 001.cbz", "Reader.app", "gone"])
    }

    @MainActor
    func testDropsAreReadFromThePasteboardAndClicksPassThrough() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.writeObjects([URL(fileURLWithPath: "/tmp/A") as NSURL, URL(string: "https://example.com")! as NSURL])
        XCTAssertEqual(FolderDrop.files(board).map(\.path), ["/tmp/A"])
        let drop = FolderDrop(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertNil(drop.hitTest(NSPoint(x: 50, y: 50)))
        XCTAssertTrue(Set(drop.registeredDraggedTypes).isSuperset(of: [.fileURL, .png, .tiff]))
    }

    /// A picture goes to a cover; a comic, a folder and two pictures don't.
    @MainActor
    func testAPictureIsToldFromOtherFiles() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func holds(_ paths: String...) -> Bool {
            board.clearContents()
            board.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
            return FolderDrop.holdsPicture(board)
        }
        for name in ["a.jpg", "a.PNG", "a.webp", "a.heic", "a.tiff"] { XCTAssertTrue(holds("/tmp/\(name)"), name) }
        for name in ["Saga 001.cbz", "Saga", "a.pdf", "a.txt"] { XCTAssertFalse(holds("/tmp/\(name)"), name) }
        XCTAssertFalse(holds("/tmp/a.jpg", "/tmp/b.jpg"))
        XCTAssertTrue(holds("/tmp/a.jpg"))
        XCTAssertEqual(FolderDrop.picture(board), .file(URL(fileURLWithPath: "/tmp/a.jpg")))

        board.clearContents()
        board.setData(Data([1, 2]), forType: .png)
        XCTAssertTrue(FolderDrop.holdsPicture(board))
        XCTAssertEqual(FolderDrop.picture(board), .data(Data([1, 2])))
        board.clearContents()
        board.setString("words", forType: .string)
        XCTAssertFalse(FolderDrop.holdsPicture(board))
    }
}
