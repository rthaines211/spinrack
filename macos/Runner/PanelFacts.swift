import Foundation

// What the menu bar panel says, worked out from the server's answers and the supervisor's
// status. No views here, so every word and rule has a test (`MenuPanelTests`). The words are
// the window's (lib/screens/mac_server_screen.dart).

/// `GET /now`: everything in the library that the panel shows.
struct NowFacts: Decodable, Equatable {
    struct Read: Decodable, Equatable {
        let comic_id, title: String
        let page, total: Int
        let reading: Bool
        let at: String
    }
    struct Device: Decodable, Equatable {
        let id, name, user_agent, last_seen: String
        let read: Read?
    }
    struct Folder: Decodable, Equatable { let path: String; let series: Int }
    struct Series: Decodable, Equatable { let id, name: String }
    struct Day: Decodable, Equatable { let date: String; let pages: Int }

    let devices: [Device]
    let series: Int
    let folders: [Folder]
    let just_in: [Series]
    let pages: [Day]
    let review: Int
}

/// The last scan, from `GET /library/refresh/status`.
struct ScanFacts: Decodable, Equatable {
    struct Found: Decodable, Equatable {
        let new_series, new_issues, removed_series, removed_issues: Int
    }
    let last_scan_at: String?
    let new_count, removed_count: Int?
    /// null from a server that hasn't scanned since it started; not sent by an older one.
    let found: Found?

    /// "4 new series, 1 removed", or what came into series that were here already.
    var line: String? {
        let new = found?.new_series ?? new_count ?? 0, gone = found?.removed_series ?? removed_count ?? 0
        var parts: [String] = []
        if new > 0 { parts.append("\(new) new series") }
        if gone > 0 { parts.append(new > 0 ? "\(gone) removed" : "\(gone) series removed") }
        if parts.isEmpty, let found {
            if found.new_issues > 0 { parts.append(PanelWords.count(found.new_issues, "new comic")) }
            if found.removed_issues > 0 { parts.append("\(found.removed_issues) \(found.new_issues > 0 ? "removed" : found.removed_issues == 1 ? "comic removed" : "comics removed")") }
            if parts.isEmpty { return "Nothing new" }
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// An iPad, an iPhone or this window, and what it read last.
struct PanelDevice: Equatable, Identifiable {
    enum Kind { case pad, phone, mac }
    let id, name: String
    let kind: Kind
    let lastSeen: Date
    let comicID, title: String?
    let page, total: Int
    let readAt: Date?
    let reading: Bool

    var percent: Int { total > 0 ? min(max(Int((Double(page) / Double(total) * 100).rounded()), 0), 100) : 0 }
    /// When it was last used to read, else when it last came by.
    var lastUsed: Date { readAt ?? lastSeen }
}

struct PanelFolder: Equatable, Identifiable {
    let path: String
    let online: Bool
    let series: Int?
    /// nil while the check is still running.
    let hasComics: Bool?
    /// LCS isn't allowed to read it.
    var denied = false
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    /// A drive or a share, as macOS mounts them.
    var onDrive: Bool { path.hasPrefix("/Volumes/") }

    var line: String {
        let place = onDrive ? "on a drive" : "on this Mac"
        if online, denied { return "LCS isn’t allowed to read it" }
        if online, hasComics == false { return "No comics in it yet, \(place)" }
        guard let series else { return onDrive ? "On a drive" : "On this Mac" }
        return "\(series) series, \(place)"
    }
}

enum PanelAction: Equatable { case start, stop, retry, usePort(Int), addFolder, showLogs, openServer }

/// The hanging sign.
struct PanelSign: Equatable {
    struct Button: Equatable { let title: String; let action: PanelAction; let filled: Bool }
    let word, line: String
    /// VoiceOver hears the plain state, as in the window.
    let spoken: String
    let open: Bool
    let progress: Double?
    let buttons: [Button]
}

/// A row above the rest while something needs doing.
struct PanelWarning: Equatable {
    let title, line: String
    let button: PanelSign.Button?
}

/// The supervisor's part of the panel.
struct PanelStatus: Equatable {
    var state = ServerState.stopped
    var problem: String?
    var detail = ""
    var gaveUp = false
    var port = 8081
    var suggestedPort: Int?
    /// Who has the port, when that is another LCS: a person's name, or "".
    var portHolder: String?
    /// The other app that has it, when macOS says which.
    var portApp: String?
    var slowStart: String?
    /// This Mac's name, for the scan code.
    var macName = ""
    var urls: [String] = []
    var folders: [Folder] = []
    var scanned = 0, total = 0
    /// What is free on the disk, in words, while it is too little.
    var lowSpace: String?
    var keyBlocked = false

    /// A folder in `status()`. `why` it is offline: silent, login, unreachable, failed, ejected.
    struct Folder: Equatable {
        let path: String
        let online: Bool
        let hasComics: Bool?
        let denied, share, connecting: Bool
        let why: String?

        init(_ f: [String: Any]) {
            path = f["path"] as? String ?? ""
            online = f["online"] as? Bool ?? false
            hasComics = f["hasComics"] as? Bool
            denied = f["denied"] is String
            share = f["share"] as? Bool ?? false
            connecting = f["connecting"] as? Bool ?? false
            why = f["why"] as? String
        }

        /// What to do about it; `offlineAdvice` in server_problem.dart, shorter.
        var advice: String {
            if connecting { return "LCS is connecting it." }
            switch why {
            case "silent": return "It’s connected but isn’t answering. LCS keeps asking."
            case "login": return "Connect it once in Finder, and let your Mac remember the password."
            case "unreachable": return "Your Mac can’t reach it. Check that it’s on."
            case "ejected": return share ? "It was ejected." : "It was ejected. Connect it when you want it back."
            default:
                if share { return "LCS tries to connect it again every few minutes." }
                return path.hasPrefix("/Volumes/") ? "Connect the drive." : "Put the folder back."
            }
        }

        var retry: PanelSign.Button? {
            online || connecting ? nil : .init(title: share ? "Reconnect" : "Retry", action: .retry, filled: false)
        }
    }

    enum ServerState: String { case stopped, starting, running, scanning, offline }

    var isUp: Bool { state == .running || state == .scanning }
    var offline: [String] { folders.filter { !$0.online }.map(\.path) }

    /// For every folder that is offline; Reconnect when a share is among them.
    var retry: PanelSign.Button? {
        let all = folders.compactMap(\.retry)
        return all.first { $0.title == "Reconnect" } ?? all.first
    }

    init() {}

    /// `ServerSupervisor.status()`.
    init(_ s: [String: Any]) {
        state = ServerState(rawValue: s["state"] as? String ?? "") ?? .stopped
        problem = s["problem"] as? String
        detail = s["detail"] as? String ?? ""
        gaveUp = s["gaveUp"] as? Bool ?? false
        port = s["port"] as? Int ?? 8081
        suggestedPort = s["suggestedPort"] as? Int
        portHolder = s["portHolder"] as? String
        portApp = s["portApp"] as? String
        slowStart = s["slowStart"] as? String
        macName = s["macName"] as? String ?? ""
        urls = s["urls"] as? [String] ?? []
        folders = (s["folders"] as? [[String: Any]] ?? []).map(Folder.init)
        scanned = s["scanned"] as? Int ?? 0
        total = s["total"] as? Int ?? 0
        lowSpace = s["lowSpace"] as? String
        keyBlocked = s["keyBlocked"] as? Bool ?? false
    }

    var sign: PanelSign {
        let stop = PanelSign.Button(title: "Stop", action: .stop, filled: false)
        func sign(_ word: String, _ line: String, open: Bool = true, progress: Double? = nil,
                  _ buttons: [PanelSign.Button]) -> PanelSign {
            PanelSign(word: word, line: line, spoken: "Server \(state.rawValue)", open: open,
                      progress: progress, buttons: buttons)
        }
        switch state {
        case .running:
            if !offline.isEmpty {
                let left = folders.count - offline.count
                return sign("Open", "Your devices can read from your other \(left == 1 ? "folder" : "folders").", [stop])
            }
            return sign("Open", "Your devices can read from this Mac.", [stop])
        case .scanning:
            guard total > 0 else { return sign("Open", "Looking through your comics folders.", [stop]) }
            return sign("Open", "\(scanned) of \(total) series scanned. You can read while it works.",
                        progress: min(Double(scanned) / Double(total), 1), [stop])
        case .starting:
            return sign("Opening", "Starting the server…", [stop])
        case .offline:
            return sign("Closed", "Stopped until a comics folder is back.", open: false,
                        [stop] + (retry.map { [.init(title: $0.title, action: .retry, filled: true)] } ?? []))
        case .stopped:
            if folders.isEmpty {
                return sign("Closed", "Add a comics folder to start the server.", open: false,
                            [.init(title: "Add Folder…", action: .addFolder, filled: true)])
            }
            if let next = suggestedPort {
                let line = switch portHolder {
                case nil: "\(portApp ?? "Another app") is using LCS’s port, \(port)."
                case "": "Another LCS is using port \(port)."
                case let name?: "LCS already runs in \(name)’s account on this Mac."
                }
                return sign("Closed", line, open: false,
                            [.init(title: "Use Port \(next)", action: .usePort(next), filled: true)])
            }
            return sign("Closed", "Your devices can’t read from this Mac right now.", open: false,
                        [.init(title: "Start", action: .start, filled: true)])
        }
    }

    /// Most urgent first. `series` is the count per folder, from the server.
    func warnings(series: [String: Int]) -> [PanelWarning] {
        var out: [PanelWarning] = []
        if state == .stopped, let next = suggestedPort {
            out.append(PanelWarning(
                title: "Your devices need the new address",
                line: "After you press Use Port \(next), scan the code in SpinRack once. Downloads and reading places stay.",
                button: nil))
        } else if gaveUp {
            // The window has the ways out: restore a backup, copy the diagnostics, try again.
            out.append(PanelWarning(title: "The server fails each time it starts",
                                    line: "LCS tried five times and has stopped trying. Your comics are safe.",
                                    button: .init(title: "Show", action: .openServer, filled: false)))
        } else if problem == "crash" {
            out.append(PanelWarning(title: "The server stopped unexpectedly",
                                    line: state == .stopped ? "LCS starts it again by itself." : "LCS is starting it again.",
                                    button: .init(title: "Show Logs", action: .showLogs, filled: false)))
        } else if state == .stopped, !folders.isEmpty, !detail.isEmpty {
            // The Server page has the way out of these; the logs don't help there.
            let onPage = problem == "password" || problem == "missing"
            out.append(PanelWarning(title: "The server can’t start", line: detail,
                                    button: .init(title: onPage ? "Show" : "Show Logs",
                                                  action: onPage ? .openServer : .showLogs, filled: false)))
        }
        if state == .starting, problem != "crash", let slowStart {
            // The window has Restart beside it.
            out.append(slowStart == "preparing"
                ? PanelWarning(title: "LCS is getting your library ready",
                               line: "After an update that can take a while. Your comics are safe.", button: nil)
                : PanelWarning(title: "The server is taking long to start", line: "It hasn’t answered yet.",
                               button: .init(title: "Show", action: .openServer, filled: false)))
        }
        let show = PanelSign.Button(title: "Show", action: .openServer, filled: false)
        if let free = lowSpace {
            out.append(PanelWarning(title: "This Mac’s disk is almost full",
                                    line: "\(free) free. Once it’s full, LCS can’t save reading places or matches.", button: show))
        }
        for f in folders where !f.online {
            let name = (f.path as NSString).lastPathComponent
            let kept = switch series[f.path] {
            case let n? where n > 0: "Its \(n) series stay listed, and your reading places are kept."
            default: "Its series stay listed, and your reading places are kept."
            }
            out.append(PanelWarning(title: "\(name) is offline",
                                    line: "\(f.advice) \(kept)", button: f.retry))
        }
        for f in folders where f.online && f.denied {
            out.append(PanelWarning(title: "LCS can’t read \((f.path as NSString).lastPathComponent)",
                                    line: "It isn’t allowed to. The Server page says what to change.",
                                    button: .init(title: "Show", action: .openServer, filled: false)))
        }
        if keyBlocked {
            out.append(PanelWarning(title: "LCS can’t use your ComicVine key",
                                    line: "Your Mac’s keychain won’t give it, so new series aren’t looked up.", button: show))
        }
        return out
    }
}

enum PanelWords {
    /// How long after its last page turn a device still counts as reading; the server's rule too.
    static let readingFor: TimeInterval = 5 * 60
    /// One that hasn't been back for longer is likely gone, as in the window.
    static let keptFor: TimeInterval = 30 * 24 * 3600

    static func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(one)s" }

    /// Go writes a fraction only when there is one, with up to nine digits.
    static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        let whole = s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        guard let d = ISO8601DateFormatter().date(from: whole), d.timeIntervalSince1970 > 0 else { return nil }
        return d
    }

    /// The SpinRacks of the last month and this window (`own`), whoever read last first. A
    /// browser, another reader app and Claude are left out, by the window's rule (`SeenDevice`).
    static func devices(_ facts: NowFacts?, own: String?, now: Date, serving: Bool) -> [PanelDevice] {
        (facts?.devices ?? []).compactMap { d -> PanelDevice? in
            guard let seen = date(d.last_seen), now.timeIntervalSince(seen) < keptFor else { return nil }
            let named = !d.name.isEmpty && d.name != d.user_agent
            let mine = d.id == own && own != nil
            guard mine || (!d.id.isEmpty && !d.id.hasPrefix("ua:") && d.id != "claude-lcs"
                && (named || d.user_agent.hasPrefix("Dart/"))) else { return nil }
            let at = date(d.read?.at)
            return PanelDevice(
                id: d.id, name: mine ? "This Mac" : named ? d.name : "SpinRack",
                kind: mine ? .mac : d.name.localizedCaseInsensitiveContains("iphone") ? .phone : .pad,
                lastSeen: seen, comicID: d.read?.comic_id, title: d.read?.title,
                page: d.read?.page ?? 0, total: d.read?.total ?? 0, readAt: at,
                reading: serving && d.read?.reading == true && at.map { now.timeIntervalSince($0) < readingFor } == true)
        }
        .sorted { ($0.reading ? 1 : 0, $0.lastUsed) > ($1.reading ? 1 : 0, $1.lastUsed) }
    }

    static func folders(_ s: PanelStatus, _ facts: NowFacts?) -> [PanelFolder] {
        let series = seriesByFolder(facts)
        return s.folders.map { PanelFolder(path: $0.path, online: $0.online, series: series[$0.path], hasComics: $0.hasComics, denied: $0.denied) }
    }

    static func seriesByFolder(_ facts: NowFacts?) -> [String: Int] {
        Dictionary((facts?.folders ?? []).map { ($0.path, $0.series) }, uniquingKeysWith: { a, _ in a })
    }

    /// "6:12 PM" today, "Dec 22" before that.
    static func when(_ at: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = locale
        if calendar.isDate(at, inSameDayAs: now) {
            f.timeStyle = .short
            f.dateStyle = .none
        } else {
            f.setLocalizedDateFormatFromTemplate("MMMd")
        }
        return f.string(from: at)
    }

    /// "Up for 3 days", "Stopped at 6:20 PM", "Stopped Dec 28", "Not running".
    static func uptime(_ state: PanelStatus.ServerState, since: Date?, stopped: Date?, now: Date,
                       calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch state {
        case .running, .scanning, .starting:
            guard let since else { return "Starting" }
            let s = max(now.timeIntervalSince(since), 0)
            if s < 60 { return "Up for less than a minute" }
            if s < 3600 { return "Up for \(count(Int(s / 60), "minute"))" }
            if s < 24 * 3600 { return "Up for \(count(Int(s / 3600), "hour"))" }
            return "Up for \(count(Int(s / (24 * 3600)), "day"))"
        case .stopped, .offline:
            guard let stopped else { return "Not running" }
            let at = when(stopped, now: now, calendar: calendar, locale: locale)
            return calendar.isDate(stopped, inSameDayAs: now) ? "Stopped at \(at)" : "Stopped \(at)"
        }
    }

    struct Bar: Equatable, Identifiable { let id: String; let letter, day: String; let pages: Int; let today: Bool }

    /// The last seven days, today last.
    static func week(_ facts: NowFacts?, locale: Locale = .current) -> [Bar] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        utc.locale = locale
        let days = facts?.pages ?? []
        return days.enumerated().compactMap { i, d in
            let p = d.date.split(separator: "-").compactMap { Int($0) }
            guard p.count == 3, let date = utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
            let w = utc.component(.weekday, from: date) - 1
            return Bar(id: d.date, letter: utc.veryShortStandaloneWeekdaySymbols[w],
                       day: utc.standaloneWeekdaySymbols[w], pages: d.pages, today: i == days.count - 1)
        }
    }

    static func review(_ n: Int) -> (title: String, line: String)? {
        switch n {
        case ..<1: return nil
        case 1: return ("1 series needs a look", "LCS isn’t sure which series it is.")
        default: return ("\(n) series need a look", "LCS isn’t sure which series they are.")
        }
    }

    /// The scan code with the password in it, as Dart's `serverCodeText` writes it.
    static func code(url: String, password: String, name: String = "") -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        let mac = String(name.prefix(40)).trimmingCharacters(in: .whitespaces)
        return "lcs://connect?url=\(enc(url))&password=\(enc(password))" + (mac.isEmpty ? "" : "&name=\(enc(mac))")
    }

    /// The question before Stop while someone reads; nil when nobody does.
    static func stopQuestion(_ devices: [PanelDevice]) -> String? {
        let reading = devices.filter { $0.reading && $0.kind != .mac }.map(\.name)
        guard let first = reading.first else { return nil }
        let who = switch reading.count {
        case 1: "Someone is reading on “\(first)”."
        case 2: "“\(first)” and “\(reading[1])” are being read on."
        default: "\(reading.count) devices are being read on."
        }
        return "\(who) Pages they haven’t loaded yet won’t open until you start the server again."
    }

    /// An address without its scheme, which nobody types.
    static func bare(_ url: String) -> String { url.replacingOccurrences(of: "http://", with: "") }
}
