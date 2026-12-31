import AppKit

/// Keeps two copies of LCS from running at once: both would want the same port and library.
/// The second one brings the first to the front and quits.
@MainActor
enum OneCopy {
    /// Set for the LCS that takes over from the one that opened it (ApplicationMover).
    static let takesOver = "LCS_TAKES_OVER"

    private static var held: Int32 = -1

    /// True when another copy goes on and this one should quit. `quietly` leaves its window
    /// where it is: this one was started by macOS at login.
    static func handOver(support: URL = ServerSupervisor.appSupport, quietly: Bool) -> Bool {
        let locked = take(support.appendingPathComponent("lcs.lock"))
        // What the one that opened this may still do for a moment is quit.
        let successor = ProcessInfo.processInfo.environment[takesOver] != nil
        if locked, successor || earlier() == nil { return false }
        // It may be about to quit: an update, or someone who quit it a moment ago.
        let limit = Date().addingTimeInterval(successor ? 10 : 3)
        while Date() < limit {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if take(support.appendingPathComponent("lcs.lock")), successor || earlier() == nil { return false }
        }
        guard let other = earlier() ?? others().first, let app = other.bundleURL else { return false }
        if quietly { return true }
        // As a click on it in the Dock: also one that has no window open shows it then.
        final class Answer: @unchecked Sendable { var came = false }
        let answer = Answer()
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
            DispatchQueue.main.async { answer.came = true }
        }
        let patience = Date().addingTimeInterval(5)
        while !answer.came, Date() < patience { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        return true
    }

    private static func others() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != .current && !$0.isTerminated }
    }

    /// One that was here first. An LCS from before this check has no lock.
    private static func earlier() -> NSRunningApplication? {
        let mine = NSRunningApplication.current.launchDate ?? Date()
        return others().first { ($0.launchDate ?? .distantFuture) < mine }
    }

    /// The lock on `file`, for as long as this process lives; macOS lets go of it after a crash
    /// too. True also when the file can't be made: then nothing is known.
    static func take(_ file: URL) -> Bool {
        if held >= 0 { return true }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // O_CLOEXEC: the server outlives a crash of LCS by two seconds, and must not keep it.
        let fd = open(file.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return true }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(fd)
            return !busy
        }
        held = fd
        return true
    }

    /// For tests.
    static func letGo() {
        if held >= 0 { close(held) }
        held = -1
    }
}
