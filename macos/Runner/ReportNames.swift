import Foundation

/// Takes what names a person out of a problem report, because the report is pasted on a
/// public page: who uses this Mac, what the Mac is called, and where the comics are. The
/// comics' own names stay, since most problems are about one of them.
///
/// Foundation only, so tools/check_report_names.sh can try it anywhere.
struct ReportNames {
    var home: String
    /// The account's short name, its full name, and the names this Mac goes by.
    var user: String
    var fullName: String
    var computer: [String]
    /// The comics folders, in the order of the report.
    var folders: [String]
    /// Names of the drives that are connected, as in /Volumes.
    var drives: [String] = []

    /// What the report calls a comics folder. Not in < >: GitHub would show nothing.
    func name(of folder: String) -> String {
        folders.firstIndex(of: folder).map { "‹folder \($0 + 1)›" } ?? "‹folder›"
    }

    /// Where it is, in general.
    func place(of folder: String) -> String {
        if folder.hasPrefix(home + "/Library/") { return "cloud folder" }
        if folder == home || folder.hasPrefix(home + "/") { return "in the home folder" }
        return folder.hasPrefix("/Volumes/") ? "on another drive" : "on this Mac"
    }

    /// Words that are in every report and name nobody.
    private static let plain: Set<String> = [
        "admin", "administrator", "app", "apple", "book", "books", "comic", "comics", "data", "desktop", "documents",
        "downloads", "guest", "home", "imac", "lcs", "library", "local", "localhost", "mac", "macbook", "manga", "media",
        "mini", "nas", "offline", "online", "pro", "public", "root", "server", "shared", "spinrack", "state", "storage",
        "studio", "air", "test", "the", "user", "users", "volume", "volumes",
    ]

    func hide(_ text: String) -> String {
        var out = text
        func put(_ new: String, for pattern: String) {
            out = out.replacingOccurrences(of: pattern, with: new, options: [.regularExpression, .caseInsensitive])
        }
        /// `s` as a pattern, however its accents are written.
        func exactly(_ s: String) -> String {
            let forms = [s, s.precomposedStringWithCanonicalMapping, s.decomposedStringWithCanonicalMapping]
            return "(?:" + forms.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")"
        }
        let start = #"(?<![\p{L}\p{N}])"#, end = #"(?![\p{L}\p{N}])"#

        // Where the comics are. The longest first: one folder can be inside another.
        for f in folders.filter({ $0.count > 1 }).sorted(by: { $0.count > $1.count }) {
            // macOS says /var/… and /private/var/… for the same place, one here and the other in the log.
            let short = f.hasPrefix("/private/") ? String(f.dropFirst("/private".count)) : f
            put(name(of: f), for: "(?:/private)?" + exactly(short) + end)
        }
        // Folders between that one and the comic's own.
        put("$1…/", for: #"(‹folder \d*›/)(?:[^/\n":‹]+/)+(?=[^/\n":‹]+/[^/\n":‹]+)"#)
        // Every other place outside LCS's own files.
        if home.count > 1 { put("~", for: exactly(home) + end) }
        put("~", for: #"/Users/(?!Shared\b)[^/\s":]+"#)
        put("~/‹private›", for: #"~/(?!Library/(?:Application Support|Caches|Logs|Preferences)/)[^\n":]+"#)
        for d in drives where d.count > 1 { put("/Volumes/‹drive›", for: "/Volumes/" + exactly(d) + end + "(?:/[^\\n\":]*)?") }
        put("/Volumes/‹drive›", for: #"/Volumes/(?!‹)[^\n":]+"#)
        put("$1://‹server›", for: #"\b(smb|afp|nfs|cifs|ftp|sftp|webdavs?|file)://[^\s"]+"#)

        // Who and what: an email address, this Mac's names, the person's.
        put("‹email›", for: #"[A-Z0-9._%+-]+@[A-Z0-9-]+(?:\.[A-Z0-9-]+)+"#)
        put("‹name›$1", for: #"[A-Z0-9-]+(?:\.[A-Z0-9-]+)*(\.local|\.ts\.net|\.lan|\.home)\b"#)
        // Someone else who has LCS open on this Mac (ServerSupervisor.taken).
        put("runs in ‹name›$1s account", for: #"\bruns in [^\n]+(['’])s account\b"#)
        let places = folders.map { ($0 as NSString).lastPathComponent } + drives
        for p in places.sorted(by: { $0.count > $1.count }) where p.count > 2 && !Self.plain.contains(p.lowercased()) {
            put("‹folder›", for: start + exactly(p) + end)
        }
        let words = ([fullName, user] + computer).flatMap { n in
            [n] + n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        }
        for w in Set(words).sorted(by: { ($0.count, $0) > ($1.count, $1) })
        where w.count > 2 && !Self.plain.contains(w.lowercased()) {
            put("‹name›", for: start + exactly(w) + "(?:s(?![\\p{L}\\p{N}])|" + end + ")")
        }
        return out
    }
}
