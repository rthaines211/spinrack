import Foundation

/// LCS comes back by itself after a crash. Its helper outlives it by a moment, and opens the
/// app named in LCS_REOPEN again when it finds LCS gone without having been told to stop
/// (parent.go in the server's repo). Quitting tells it, so then nothing comes back.
enum Reopening {
    /// What the helper starts LCS with.
    static let argument = "--reopened"
    private static let timesKey = "reopenedAt", windowKey = "windowOpen"
    /// More than this many in ten minutes, and it stays closed: it crashes at once each time.
    static let most = 3, within: TimeInterval = 600

    static var isReopened: Bool { CommandLine.arguments.contains(argument) }

    /// Remembers that it happened.
    static func count(_ defaults: UserDefaults, now: Date = Date()) {
        defaults.set(recent(defaults, now: now) + [now], forKey: timesKey)
    }

    private static func recent(_ defaults: UserDefaults, now: Date) -> [Date] {
        (defaults.array(forKey: timesKey) as? [Date] ?? []).filter { abs(now.timeIntervalSince($0)) < within }
    }

    /// LCS_REOPEN for the helper; nil when LCS shouldn't come back.
    static func app(_ bundle: Bundle, _ defaults: UserDefaults, now: Date = Date()) -> String? {
        guard bundle.bundlePath.hasSuffix(".app"), recent(defaults, now: now).count < most else { return nil }
        return bundle.bundlePath
    }

    /// Whether the window comes back too. It does when it was open.
    static func windowWasOpen(_ defaults: UserDefaults) -> Bool { defaults.bool(forKey: windowKey) }
    static func windowIs(open: Bool, _ defaults: UserDefaults) { defaults.set(open, forKey: windowKey) }
}
