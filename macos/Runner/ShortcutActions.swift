import AppIntents
import AppKit

/// What LCS's three actions in the Shortcuts app do and say. macOS starts LCS for them when it
/// isn't open. Nothing is asked: a shortcut can run with nobody there.
@MainActor
struct ShortcutActions {
    let server: ServerSupervisor
    /// Shortcuts gives an action about half a minute.
    var patience: TimeInterval = 20
    var step: TimeInterval = 0.25

    struct Failure: LocalizedError, CustomLocalizedStringResourceConvertible, Equatable {
        let text: String
        init(_ text: String) { self.text = text }
        var errorDescription: String? { text }
        var localizedStringResource: LocalizedStringResource { "\(text)" }
    }

    func start() async throws -> String {
        if isUp { return "LCS’s server is already on." }
        guard hasFolders else { throw Failure("LCS has no comics folder yet. Open LCS and add one.") }
        if server.state != .starting { server.restart() }
        try await untilUp()
        return isUp ? "LCS’s server is on." : "LCS’s server is starting. That takes longer than usual."
    }

    func stop() -> String {
        if server.state == .stopped, !server.wantRunning { return "LCS’s server is already off." }
        server.stop()
        return "LCS’s server is off. Your devices can’t read from this Mac until it’s started again."
    }

    func scan() async throws -> String {
        if server.state == .starting { try await untilUp() }
        guard isUp else { throw Failure("LCS’s server is off. Use the Start Comic Server action first.") }
        let before = server.lastScan
        if server.state != .scanning {
            guard await server.scanNow() else { throw Failure("LCS couldn’t start looking for comics. Try again in a moment.") }
        }
        await wait { server.state == .running && server.lastScan != before || !isUp }
        guard isUp else { throw Failure("LCS’s server stopped while it was looking for comics.") }
        guard server.state == .running else { return "LCS is looking through your comics folders, and goes on by itself." }
        let n = server.status()["total"] as? Int ?? 0
        return n == 1 ? "LCS looked through your comics folders: 1 series." : "LCS looked through your comics folders: \(n) series."
    }

    private var isUp: Bool { server.state == .running || server.state == .scanning }
    private var hasFolders: Bool { !(server.status()["folders"] as? [Any] ?? []).isEmpty }

    private func untilUp() async throws {
        await wait { isUp || server.state != .starting && server.problem != .crash }
        if !isUp, server.state != .starting {
            throw Failure(server.detail.isEmpty ? "LCS’s server couldn’t start. Open LCS to see why." : server.detail)
        }
    }

    /// Looks at the server as often as with the window open, so the answer comes soon.
    private func wait(_ done: () -> Bool) async {
        server.sees(.shortcut, true)
        defer { server.sees(.shortcut, false) }
        let until = Date().addingTimeInterval(patience)
        while !done(), Date() < until { try? await Task.sleep(nanoseconds: UInt64(step * 1e9)) }
    }

    /// The app's own, once it has started.
    static func ready() async throws -> ShortcutActions {
        let until = Date().addingTimeInterval(20)
        while !AppDelegate.isReady, Date() < until { try await Task.sleep(nanoseconds: 100_000_000) }
        // LCS asks something first, such as whether to move to Applications.
        guard AppDelegate.isReady else { throw Failure("LCS is still opening. Open it to see what it asks.") }
        return ShortcutActions(server: .shared)
    }
}

struct StartServerIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Comic Server"
    static var description = IntentDescription("Starts LCS’s server, so your iPad and iPhone can read from this Mac.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let said = try await ShortcutActions.ready().start()
        return .result(value: said, dialog: "\(said)")
    }
}

struct StopServerIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Comic Server"
    static var description = IntentDescription("Stops LCS’s server. Your iPad and iPhone can’t read from this Mac until it’s started again.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let said = try await ShortcutActions.ready().stop()
        return .result(value: said, dialog: "\(said)")
    }
}

struct ScanFoldersIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan Comics Folders"
    static var description = IntentDescription("Has LCS look through your comics folders for new and changed comics.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let said = try await ShortcutActions.ready().scan()
        return .result(value: said, dialog: "\(said)")
    }
}
