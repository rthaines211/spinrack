import AppKit

/// Offers to put LCS in Applications when it was opened straight from its disk image. From
/// there it can't update, start at login or work with Claude, and it goes when the image does.
enum ApplicationMover {
    /// An LCS on disk, as its Info.plist tells it.
    struct Copy: Equatable {
        let bundleID, version, build: String

        init(bundleID: String, version: String, build: String) {
            self.bundleID = bundleID
            self.version = version
            self.build = build
        }

        /// Not through `Bundle`, which keeps the first answer for a path.
        init?(at app: URL) {
            guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
                  let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                  let id = info["CFBundleIdentifier"] as? String else { return nil }
            self.init(bundleID: id, version: info["CFBundleShortVersionString"] as? String ?? "?",
                      build: info["CFBundleVersion"] as? String ?? "0")
        }

        /// The build number decides, as for updates.
        func isOlder(than other: Copy) -> Bool { build.compare(other.build, options: .numeric) == .orderedAscending }
    }

    enum Plan: Equatable {
        case move
        /// This very version is there already.
        case openSame
        case openNewer(Copy)
        /// The older one can only be replaced by asking.
        case replace(Copy)
        /// Not LCS, or one whose folder this account can't change.
        case blocked(Copy?)
    }

    static func plan(own: Copy, target: URL, exists: Bool, there: Copy?, writable: Bool) -> Plan {
        guard exists else { return writable ? .move : .blocked(nil) }
        guard let there, there.bundleID == own.bundleID else { return .blocked(nil) }
        if there.build == own.build { return .openSame }
        if own.isOlder(than: there) { return .openNewer(there) }
        return writable ? .replace(there) : .blocked(there)
    }

    /// Where LCS goes: where one is already, else the Mac's Applications folder, else the
    /// user's own when this account can't change that one.
    static func target(name: String, folders: [URL], exists: (URL) -> Bool, writable: (URL) -> Bool) -> URL {
        let apps = folders.map { $0.appendingPathComponent(name) }
        return apps.first(where: exists) ?? apps.first { writable($0.deletingLastPathComponent()) } ?? apps[apps.count - 1]
    }

    /// Copies first, so that a full disk or a lost image leaves everything as it was, and puts
    /// the old one in the Trash, not away for good.
    static func install(_ app: URL, at target: URL, trash: (URL) throws -> URL?) throws {
        let fm = FileManager.default
        let folder = target.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let fresh = folder.appendingPathComponent(".LCS-\(UUID().uuidString).app")
        defer { try? fm.removeItem(at: fresh) } // gone after the move; cleans up after a failure
        try fm.copyItem(at: app, to: fresh)
        // Else macOS opens it from a hidden read-only place again. It has checked LCS already:
        // it is running.
        unquarantine(fresh)
        let old = fm.fileExists(atPath: target.path) ? try trash(target) : nil
        do {
            try fm.moveItem(at: fresh, to: target)
        } catch {
            if let old { try? fm.moveItem(at: old, to: target) }
            throw error
        }
    }

    private static func unquarantine(_ app: URL) {
        let inside = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for u in [app] + inside { removexattr(u.path, "com.apple.quarantine", XATTR_NOFOLLOW) }
    }

    // MARK: asking

    private struct StillRunning: LocalizedError {
        var errorDescription: String? { "The LCS in your Applications folder is still running. Quit it, then open this one again." }
    }

    /// True when the LCS in Applications has taken over and this one should quit. Before the
    /// server starts: two would want the same port.
    @MainActor
    static func offer(app: URL = Bundle.main.bundleURL) -> Bool {
        guard ClaudeExtension.mustMove(app), let own = Copy(at: app) else { return false }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        // One that isn't there yet can be made.
        let writable = { (u: URL) in u.path == home.path || fm.isWritableFile(atPath: u.path) }
        let to = target(name: app.lastPathComponent, folders: [URL(fileURLWithPath: "/Applications"), home],
                        exists: { fm.fileExists(atPath: $0.path) }, writable: writable)
        let what = plan(own: own, target: to, exists: fm.fileExists(atPath: to.path), there: Copy(at: to),
                        writable: writable(to.deletingLastPathComponent()))
        let isRunning = running(at: to) != nil
        switch what {
        case .move:
            guard ask("Move LCS to your Applications folder?",
                      "It is running from its disk image. From Applications it can update itself, start when you log in and work with Claude.",
                      ["Move to Applications", "Not Now"]) == 0 else { return false }
            return move(app, to)
        case .openSame:
            guard ask("LCS \(own.version) is already in your Applications folder",
                      "Open that one. Then you can eject the disk image.", ["Open It", "Not Now"]) == 0 else { return false }
            return reopen(to)
        case .openNewer(let there):
            guard ask("A newer LCS is in your Applications folder",
                      "It is \(name(there, beside: own)), and this one is \(name(own, beside: there)).",
                      ["Open the Newer One", "Not Now"]) == 0 else { return false }
            return reopen(to)
        case .replace(let there):
            let answer = ask("Replace \(name(there, beside: own)) with \(name(own, beside: there))?",
                             "The older one is in your Applications folder. It goes to the Trash. Your library and settings stay."
                                 + (isRunning ? " It is running now, and quits first." : ""),
                             ["Replace", "Open the Older One", "Not Now"])
            if answer == 0 { return move(app, to) }
            return answer == 1 && reopen(to)
        case .blocked(let there):
            _ = ask("LCS can't move itself to your Applications folder",
                    there.map { "LCS \($0.version) is there, and your account can't change it. Ask someone who manages this Mac to drag the new LCS there." }
                        ?? "Another app with the name LCS is there. Drag LCS to another folder on this Mac, and open it from there.",
                    ["OK"])
            return false
        }
    }

    /// The build number too when the versions are the same.
    static func name(_ c: Copy, beside other: Copy) -> String {
        c.version == other.version ? "LCS \(c.version) (\(c.build))" : "LCS \(c.version)"
    }

    @MainActor
    private static func ask(_ title: String, _ text: String, _ buttons: [String]) -> Int {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    @MainActor
    private static func move(_ app: URL, _ to: URL) -> Bool {
        do {
            if let old = running(at: to) {
                old.terminate()
                wait(10) { old.isTerminated }
                guard old.isTerminated else { throw StillRunning() }
            }
            try install(app, at: to) { url in
                var trashed: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                return trashed as URL?
            }
        } catch {
            _ = ask("LCS wasn't moved", "\(error.localizedDescription)\n\nYou can also drag LCS to Applications yourself.", ["OK"])
            return false
        }
        return reopen(to)
    }

    private static func running(at app: URL) -> NSRunningApplication? {
        let path = app.resolvingSymlinksInPath().path
        return NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first { $0 != .current && $0.bundleURL?.resolvingSymlinksInPath().path == path }
    }

    /// Opens the LCS in Applications. False, and this one goes on, when macOS doesn't.
    @MainActor
    private static func reopen(_ app: URL) -> Bool {
        if let there = running(at: app) {
            there.activate(options: [.activateIgnoringOtherApps])
            return true
        }
        let how = NSWorkspace.OpenConfiguration()
        how.createsNewApplicationInstance = true // else macOS brings this one forward
        how.environment = [OneCopy.takesOver: "1"] // this one is still here for a moment
        let answer = Answer()
        NSWorkspace.shared.openApplication(at: app, configuration: how) { _, error in
            DispatchQueue.main.async { answer.failed = error != nil; answer.came = true }
        }
        wait(20) { answer.came }
        guard !answer.failed else {
            _ = ask("LCS is in your Applications folder now", "macOS didn't open it by itself. Quit this one, and open LCS from there.", ["OK"])
            return false
        }
        return true
    }

    private final class Answer: @unchecked Sendable { var came = false, failed = false }

    @MainActor
    private static func wait(_ seconds: TimeInterval, for done: () -> Bool) {
        let limit = Date().addingTimeInterval(seconds)
        while !done(), Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
    }
}
