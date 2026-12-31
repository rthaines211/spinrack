import Foundation

/// Why the server stopped by itself, for someone who has never seen a log: what is wrong,
/// then what to do.
enum StopReason {
    /// What the server writes before its reason, on its last line (stopreason.go in its repo).
    static let mark = "stopped because: "
    static let memory = "The server ran out of memory. Quit apps you don't use, or restart this Mac."
    static let mistake = "The server ran into a mistake in LCS. If it keeps happening, report it from About LCS."
    static let unknown = "The server stopped without saying why. If it keeps happening, report it from About LCS."

    /// Another app has the port (portReason in the server's stopreason.go).
    static func isPort(_ why: String) -> Bool { why.hasPrefix("Another app uses port ") }

    /// `log` is what was written since the server started, `signal` what ended it, if one did.
    static func text(log: String, signal: Int32?) -> String {
        let lines = log.split(whereSeparator: \.isNewline)
        for line in lines.reversed() {
            if let r = line.range(of: mark), r.upperBound < line.endIndex { return String(line[r.upperBound...]) }
        }
        // Go's own last words, at the start of a line.
        let died = lines.filter { $0.hasPrefix("panic: ") || $0.hasPrefix("fatal error: ") }
        if died.contains(where: { $0.contains("out of memory") || $0.contains("cannot allocate memory") }) { return memory }
        // macOS ends a program this way when memory runs out.
        if signal == SIGKILL { return memory }
        return died.isEmpty && signal == nil ? unknown : mistake
    }

    /// The end of the log, from `start` on. Enough for the list of everything it was doing
    /// that Go adds after a crash. A log shorter than `start` was emptied by the server
    /// meanwhile (it keeps helper.log small), so all of it is new.
    static func tail(of log: URL, from start: UInt64, limit: UInt64 = 1_000_000) -> String {
        guard let h = try? FileHandle(forReadingFrom: log) else { return "" }
        defer { try? h.close() }
        guard let end = try? h.seekToEnd() else { return "" }
        let start = end < start ? 0 : start
        try? h.seek(toOffset: end - start > limit ? end - limit : start)
        return ((try? h.readToEnd()) ?? nil).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
