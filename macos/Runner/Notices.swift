import Foundation

/// When a problem is worth a notification, and its words. One for each problem: it is told
/// once, also over a restart of LCS, and again only after it was over. Pure, for the tests.
struct ProblemNotices {
    struct Facts {
        /// Folders that are offline, except the ones someone ejected.
        var offline: [String] = []
        /// `ServerSupervisor.Problem`, but not `offline`: that is what the folders are for.
        var server: String?
        /// How often the server has stopped by itself since LCS opened.
        var stops = 0
    }

    struct Note: Equatable {
        let key, title, body: String
    }

    static let wait: TimeInterval = 600, stopsWithin: TimeInterval = 3600, stopsMost = 3
    static let serverKey = "server"
    static func key(folder: String) -> String { "folder:\(folder)" }

    /// The problems that were told and aren't over. Kept in the settings.
    private(set) var told: Set<String>
    private var since: [String: Date] = [:]
    private var stops: [Date] = []
    private var stopsSeen = 0

    init(told: Set<String> = []) { self.told = told }

    /// What to tell now, what to take back, and when to look again.
    mutating func look(_ f: Facts, now: Date) -> (tell: [Note], over: [String], next: Date?) {
        for _ in 0..<max(0, f.stops - stopsSeen) { stops.append(now) }
        stopsSeen = f.stops
        stops.removeAll { now.timeIntervalSince($0) >= Self.stopsWithin }
        let keepsStopping = stops.count >= Self.stopsMost

        var here: [String: Note] = [:]
        for path in f.offline {
            here[Self.key(folder: path)] = Note(
                key: Self.key(folder: path), title: "A comics folder is offline",
                body: "Your iPad and iPhone can’t open the comics in “\((path as NSString).lastPathComponent)”. "
                    + "Connect its drive, or open LCS to see what’s wrong.")
        }
        if f.server != nil || keepsStopping {
            here[Self.serverKey] = Note(key: Self.serverKey, title: "Your comics can’t be read right now",
                                        body: Self.words(keepsStopping ? "crash" : f.server))
        }
        let over = told.subtracting(here.keys).sorted()
        told.subtract(over)
        since = since.filter { here[$0.key] != nil }
        var tell: [Note] = [], next: Date?
        for (key, note) in here.sorted(by: { $0.key < $1.key }) where !told.contains(key) {
            let from = since[key] ?? now
            since[key] = from
            if now.timeIntervalSince(from) >= Self.wait || (key == Self.serverKey && keepsStopping) {
                tell.append(note)
                told.insert(key)
            } else {
                next = min(next ?? .distantFuture, from.addingTimeInterval(Self.wait))
            }
        }
        // After an hour without a stop, that problem is over too.
        if keepsStopping, told.contains(Self.serverKey), f.server == nil, let first = stops.first {
            next = min(next ?? .distantFuture, first.addingTimeInterval(Self.stopsWithin))
        }
        return (tell, over, next)
    }

    /// A sleep doesn't count: drives and shares need a moment after it.
    mutating func woke() { since = [:] }

    private static func words(_ problem: String?) -> String {
        switch problem {
        case "port": return "Another app uses LCS’s port. Open LCS to use a free one."
        case "password": return "Your Mac’s keychain won’t give LCS the server’s password. Open LCS to fix it."
        case "crash": return "The server keeps stopping. Open LCS to see why."
        case "missing": return "A part of LCS is missing. Open LCS to put it right."
        default: return "The server can’t start. Open LCS to see why."
        }
    }
}

/// New comics, as GET /library/arrived tells of them.
struct Arrived: Decodable, Equatable {
    struct Series: Decodable, Equatable {
        let id, name: String
        let comics: Int
        let comic_id, title: String
    }
    let comics: Int
    let series: [Series]
    let series_count: Int
    let latest: Int64

    var title: String { comics == 1 ? "New comic" : "\(comics) new comics" }

    /// "Saga #12", "Saga", "Saga and Batman", "Saga, Batman and 3 more series".
    var body: String {
        guard let first = series.first else { return "" }
        if comics == 1, !first.title.isEmpty { return first.title }
        let names = series.prefix(series_count > 3 ? 2 : 3).map(\.name)
        let more = series_count - names.count
        if more > 0 { return names.joined(separator: ", ") + " and \(more) more series" }
        return names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}

/// Which comics are still to be told, and when. New ones that come while the last
/// notification is unread are added to it.
struct ArrivalNotices: Codable, Equatable {
    /// Told, or seen in the window, up to here. nil: nothing is news yet.
    var seen: Int64?
    /// What the notification on screen covers up to.
    var told: Int64?
    var toldAt: Date?

    /// Files are copied one after the other, and each may bring a scan.
    static let settle: TimeInterval = 60
    static let apart: TimeInterval = 1800

    /// When to ask, after a scan.
    func due(now: Date) -> Date {
        let soon = now.addingTimeInterval(Self.settle)
        guard let toldAt, toldAt <= now else { return soon }
        return max(soon, toldAt.addingTimeInterval(Self.apart))
    }

    /// Someone read the notification, threw it away, or has the window open.
    mutating func caughtUp(to latest: Int64? = nil) {
        if let up = latest ?? told { seen = max(up, seen ?? up) }
        told = nil
    }

    /// Whether to tell. Only when something came since the last time.
    mutating func tells(_ a: Arrived, now: Date) -> Bool {
        guard a.comics > 0, a.latest > (told ?? seen ?? a.latest) else { return false }
        told = a.latest
        toldAt = now
        return true
    }
}

/// A device that has signed in to the server, as GET /devices/seen tells of it.
struct SeenDevices: Decodable, Equatable {
    struct Device: Decodable, Equatable { let id, name, user_agent: String }
    let devices: [Device]

    /// SpinRacks but this window (`own`), by the window's rule (`SeenDevice`). A browser or
    /// another reader app has no id of its own: it would be new after each of its updates.
    func readers(own: String?) -> [(id: String, name: String)] {
        devices.compactMap { d in
            let named = !d.name.isEmpty && d.name != d.user_agent
            guard !d.id.isEmpty, d.id != own, !d.id.hasPrefix("ua:"), d.id != "claude-lcs",
                  named || d.user_agent.hasPrefix("Dart/") else { return nil }
            return (d.id, named ? d.name : "SpinRack")
        }
    }
}

/// Which devices have connected before. Pure, for the tests.
struct DeviceNotices: Equatable {
    /// nil: not looked yet, so the ones that are here are no news.
    private(set) var known: Set<String>?

    init(known: Set<String>? = nil) { self.known = known }

    /// The ones that are here for the first time. Someone who has the window in front
    /// (`watched`) sees them there.
    mutating func new(_ here: [(id: String, name: String)], watched: Bool) -> [(id: String, name: String)] {
        let before = known
        known = (before ?? []).union(here.map(\.id))
        guard let before, !watched else { return [] }
        return here.filter { !before.contains($0.id) }
    }

    static func body(_ name: String) -> String {
        "“\(name)” can read your comics now. If you don’t know it, change the password in LCS → Settings → Server."
    }
}

/// When each comics folder was last there, and since when it isn't. Kept over a restart of
/// LCS or of the Mac.
struct FolderTimes {
    private let defaults: UserDefaults
    private(set) var seen, away: [String: Double]
    private var here: Set<String> = [] // online since LCS opened, so its last moment is known
    static let every: TimeInterval = 600

    init(defaults: UserDefaults) {
        self.defaults = defaults
        seen = defaults.dictionary(forKey: "folderSeen") as? [String: Double] ?? [:]
        away = defaults.dictionary(forKey: "folderAway") as? [String: Double] ?? [:]
    }

    /// `answered` is when a share last said something. Writes seldom: `saveSeen` is for a
    /// server that is being stopped.
    mutating func note(_ folders: [(path: String, online: Bool, answered: Date?)], at now: Date, saveSeen: Bool = false) {
        var seen = seen.filter { s in folders.contains { $0.path == s.key } }
        var away = away.filter { a in folders.contains { $0.path == a.key } }
        for f in folders {
            if f.online {
                here.insert(f.path)
                away[f.path] = nil
                if saveSeen || now.timeIntervalSince1970 - (seen[f.path] ?? 0) >= Self.every {
                    seen[f.path] = (f.answered ?? now).timeIntervalSince1970
                }
            } else {
                if away[f.path] == nil {
                    away[f.path] = now.timeIntervalSince1970
                    if here.contains(f.path) { seen[f.path] = (f.answered ?? now).timeIntervalSince1970 }
                }
                here.remove(f.path)
            }
        }
        if seen != self.seen { self.seen = seen; defaults.set(seen, forKey: "folderSeen") }
        if away != self.away { self.away = away; defaults.set(away, forKey: "folderAway") }
    }
}
