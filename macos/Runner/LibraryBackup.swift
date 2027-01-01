import AppKit

/// Back Up Now and Restore (Settings → Advanced). The bundled server does the work, in a run
/// of its own that ends with one line for the user: `gutter-server -backup` and `-restore`.
extension ServerSupervisor {
    struct Failed: LocalizedError {
        let said: String
        var errorDescription: String? { said }
    }

    /// Copies LCS made by itself, and the libraries a restore replaced.
    var copiesURL: URL { support.appendingPathComponent("db-backups") }

    nonisolated static func backupName(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "LCS Backup \(f.string(from: date)).db"
    }

    /// Works while the server runs. Throws with the reason in words.
    func backUp(to file: URL) async throws -> String {
        try await runOnce(["-backup", file.path])
    }

    /// Stops the server, puts the backup in place, and starts it again. The helper keeps the
    /// library it replaces and changes nothing when the backup is no good.
    func restore(from file: URL, keepPlaces: Bool) async throws -> String {
        guard !restoring else { throw Failed(said: "LCS is already restoring a backup.") }
        let served = helperPID != nil || problem != nil
        stop()
        restoring = true
        defer {
            restoring = false
            if served || wantRunning { restart() } // or Start was pressed meanwhile
        }
        // Stopping doesn't wait for a helper that a silent drive holds, and it has the library open.
        let limit = Date().addingTimeInterval(patience.restore)
        while oldHelperLeft() {
            guard Date() < limit else {
                throw Failed(said: "The server hasn't stopped yet: a drive that isn't answering holds it up. Nothing was changed. Try again in a minute.")
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        return try await runOnce(["-restore", file.path] + (keepPlaces ? [] : ["-backup-places"]))
    }

    private func runOnce(_ arguments: [String]) async throws -> String {
        guard let helperURL, FileManager.default.fileExists(atPath: helperURL.path) else { throw Failed(said: Self.partMissing) }
        let p = Process()
        p.executableURL = helperURL
        p.arguments = ["-config", configURL.path] + arguments
        p.currentDirectoryURL = support
        p.environment = helperEnvironment()
        let out = Pipe()
        p.standardOutput = out
        p.standardError = try openLog()
        note("running \(arguments[0]) \(arguments[1])")
        // Its one line fits the pipe, so reading it after the end can't hang.
        let status: Int32 = try await withCheckedThrowingContinuation { done in
            p.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch {
                p.terminationHandler = nil
                done.resume(throwing: error)
            }
        }
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        note("\(arguments[0]): \(status), \(said)")
        guard status == 0 else {
            throw Failed(said: said.isEmpty ? "That didn't work. The server log says why." : said)
        }
        return said
    }

    /// Asks where, then backs up. nil on Cancel.
    func backUpWithPanel() async throws -> String? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Self.backupName(Date())
        panel.prompt = "Back Up"
        panel.message = "Another disk is best: a backup beside the library breaks with it."
        guard await FilePanel.show(panel), let url = panel.url else { return nil }
        return try await backUp(to: url)
    }

    /// Asks which, then restores. nil on Cancel. Opens on LCS's own copies.
    func restoreWithPanel(keepPlaces: Bool) async throws -> String? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.prompt = "Restore"
        panel.message = "Choose a backup, or one of the copies LCS makes every night."
        if FileManager.default.fileExists(atPath: copiesURL.path) { panel.directoryURL = copiesURL }
        guard await FilePanel.show(panel), let url = panel.url else { return nil }
        return try await restore(from: url, keepPlaces: keepPlaces)
    }
}
