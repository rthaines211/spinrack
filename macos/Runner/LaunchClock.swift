import Foundation

/// How long LCS took from the click to a window that can be used. It goes to helper.log once
/// for each start, so a slow one shows in a report, and measuring needs no tools
/// (tools/measure_launch.sh).
enum LaunchClock {
    private static var marks: [(name: String, at: TimeInterval)] = []
    private static var done = false

    static func mark(_ name: String) {
        if !done { marks.append((name, sinceStart())) }
    }

    /// The window wasn't opened with LCS: a later one says nothing about the start.
    static func skip() { done = true }

    /// The line for the log, the first time only.
    static func finish() -> String? {
        guard !done else { return nil }
        mark("usable")
        done = true
        return line(marks)
    }

    static func line(_ marks: [(name: String, at: TimeInterval)]) -> String {
        "opened: " + marks.map { String(format: "%@ %.2f s", $0.name, $0.at) }.joined(separator: ", ")
    }

    /// Since the kernel made this process, so before any of its code ran.
    static func sinceStart() -> TimeInterval {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return 0 }
        let t = info.kp_proc.p_starttime
        return Date().timeIntervalSince1970 - Double(t.tv_sec) - Double(t.tv_usec) / 1e6
    }
}
