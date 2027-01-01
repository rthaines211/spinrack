import Foundation

/// The parts of a problem report that need no server: the log's last lines, this Mac, and
/// the clock both writers of helper.log use.
///
/// Foundation only, so tools/check_problem_tools.sh can try it anywhere.
enum ProblemReport {
    /// The time as the server's own log lines have it (Go's `log.LstdFlags`), so that all of
    /// helper.log is on one clock and its lines sort in the order things happened.
    static func stamp(_ date: Date, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return f.string(from: date)
    }

    /// The last `count` lines of `log`, going on in `older` when it has only just begun.
    static func lastLines(_ count: Int, of log: URL, older: URL) -> [String] {
        let new = lines(of: log)
        guard new.count < count else { return Array(new.suffix(count)) }
        return Array((shortened(lines(of: older, shorten: false) + lines(of: log, shorten: false))).suffix(count))
    }

    /// Enough for a report: helper.log can be megabytes.
    private static let readLimit: UInt64 = 1_000_000

    private static func lines(of log: URL, shorten: Bool = true) -> [String] {
        guard let h = try? FileHandle(forReadingFrom: log) else { return [] }
        defer { try? h.close() }
        guard let end = try? h.seekToEnd() else { return [] }
        let start = end > readLimit ? end - readLimit : 0
        try? h.seek(toOffset: start)
        guard let data = (try? h.readToEnd()) ?? nil else { return [] }
        var all = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        if start > 0, !all.isEmpty { all.removeFirst() } // it began in the middle
        return shorten ? shortened(all) : all
    }

    /// Go lists everything it was doing when it crashes, often hundreds of lines. The first of
    /// those says where; the rest would push out what led to it.
    static func shortened(_ lines: [String]) -> [String] {
        var out: [String] = []
        var inList = false, blocks = 0, left = 0
        func end() {
            if left > 0 { out.append("(\(left) more lines of what the server was doing)") }
            inList = false; blocks = 0; left = 0
        }
        for line in lines {
            if line.hasPrefix("goroutine "), line.hasSuffix(":") {
                inList = true
                blocks += 1
            } else if inList, line.range(of: #"^\d{4}[/-]\d\d[/-]\d\d"#, options: .regularExpression) != nil {
                end()
            }
            if inList, blocks > 1 { left += 1 } else { out.append(line) }
        }
        end()
        return out
    }

    /// What this Mac is and has, for the top of the report. nil: not known.
    struct Facts {
        var chip: String?
        var memory: UInt64
        var free: Int64?
        var series, issues: Int?
        var libraryFile: Int64?
        var lastScan: Date?

        var lines: [String] {
            [
                "Chip: \(chip ?? "unknown")",
                "Memory: \(memory / (1 << 30)) GB",
                "Free space: \(free.map(DiskSpace.words) ?? "unknown")",
                "Series: \(series.map(String.init) ?? "unknown")",
                "Library size: \(issues.map { "\($0) issues" } ?? "issues unknown"), "
                    + (libraryFile.map { "library file \(DiskSpace.words($0))" } ?? "no library file"),
                "Last scan: \(lastScan.map { ProblemReport.stamp($0) } ?? "unknown")",
            ]
        }
    }

    /// The library file with what isn't in it yet (-wal).
    static func size(of library: URL) -> Int64? {
        func bytes(_ path: String) -> Int64? {
            (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value
        }
        return bytes(library.path).map { $0 + (bytes(library.path + "-wal") ?? 0) }
    }
}

/// Room for the library, on the disk it is on.
enum DiskSpace {
    /// Below this the page says so: an update and each night's copy need the library's size
    /// again, and macOS itself gets into trouble at about this much.
    static func least(library: Int64) -> Int64 { max(1_000_000_000, 2 * library) }

    /// The free space to warn about, or nil. Once warned it takes half as much again to be
    /// well, so the line doesn't come and go.
    static func warning(free: Int64?, library: Int64, warned: Bool) -> Int64? {
        guard let free else { return nil }
        let least = least(library: library)
        return free < (warned ? least + least / 2 : least) ? free : nil
    }

    /// "640 MB", "12.3 GB", counted as Finder does.
    static func words(_ bytes: Int64) -> String {
        if bytes < 1_000_000_000 { return "\(max(bytes, 0) / 1_000_000) MB" }
        let tenths = bytes / 100_000_000
        return tenths % 10 == 0 || tenths >= 1000 ? "\(tenths / 10) GB" : "\(tenths / 10).\(tenths % 10) GB"
    }
}
