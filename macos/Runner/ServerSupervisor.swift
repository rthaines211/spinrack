import AppKit
import Darwin
import ServiceManagement
import SystemConfiguration

/// Runs the bundled gutter-server helper: comics folder bookmarks, config,
/// restarts, logs, status. Ported from gutter-server's macapp/GutterServer/Server.swift.
@MainActor
final class ServerSupervisor {
    nonisolated static let appSupport = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SpinRack")
    static let shared = ServerSupervisor(
        support: appSupport,
        defaults: .standard,
        helperURL: Bundle.main.url(forAuxiliaryExecutable: "gutter-server"),
        keychainService: Keychain.appService)

    enum State: String { case stopped, starting, running, scanning, offline }

    /// Why comics can't be served.
    enum Problem: String { case offline, port, crash, password, other }

    private(set) var state = State.stopped
    /// nil when all is well, when the user stopped the server or has no folders yet.
    /// A crash stays until the restarted helper answers, so a crash loop doesn't
    /// switch the warning on and off.
    private(set) var problem: Problem?
    private(set) var detail = ""
    let support: URL
    var logURL: URL { support.appendingPathComponent("helper.log") }
    /// The helper this supervisor spawned, if running. Nothing else is ever signalled.
    var helperPID: pid_t? { proc?.processIdentifier }

    private let defaults: UserDefaults
    private let helperURL: URL?
    private let keychainService: String
    private static let bookmarksKey = "folderBookmarks"

    private var password: String?
    private var activePort: Int?
    private var networks: [Network] = []
    /// Addresses for other devices, the one to use first.
    private var urls: [String] { Self.useFirst(networks, picked: pickedNetwork).map(\.url) }
    private static let networkKey = "network"
    private var pickedNetwork: String? { defaults.string(forKey: Self.networkKey) }
    private var folders: [(path: String, online: Bool)] = []
    private var scanned = 0, total = 0
    private var tuckedAnnuals: Int? // nil until the server says
    private var suggestedPort: Int?
    /// Background folder checks by path; cleared when the folder list changes.
    private var checks: [String: FolderCheck] = [:]
    private var checking: Set<String> = []
    private var checkGeneration = 0

    private var proc: Process?
    private var wantRunning = false
    private var failures = 0
    private var startedAt = Date()
    private var logStart: UInt64 = 0 // where this helper's lines begin in helper.log
    private var scoped: [URL] = [] // security scope held while the helper runs
    private var poller: Timer?
    private var observers: [() -> Void] = []

    private let readPassword: (String) -> (password: String?, status: OSStatus)
    private let writePassword: (_ password: String, _ service: String) -> Bool
    private let replaceStored: (_ password: String, _ service: String) -> Bool

    init(support: URL, defaults: UserDefaults, helperURL: URL?, keychainService: String = Keychain.service,
         readPassword: @escaping (String) -> (password: String?, status: OSStatus) = { Keychain.read(service: $0) },
         writePassword: @escaping (_ password: String, _ service: String) -> Bool = { Keychain.setPassword($0, service: $1) },
         replaceStored: @escaping (_ password: String, _ service: String) -> Bool = { Keychain.replacePassword($0, service: $1) }) {
        self.support = support
        self.defaults = defaults
        self.helperURL = helperURL
        self.keychainService = keychainService
        self.readPassword = readPassword
        self.writePassword = writePassword
        self.replaceStored = replaceStored
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        password = readPassword(keychainService).password
        _ = resolveFolders()
        // A share unmounting under a running helper: restart, which passes it as offline.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main
        ) { [weak self] n in
            let vol = (n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.resolvingSymlinksInPath().path
            MainActor.assumeIsolated { self?.volumeUnmounted(vol) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.volumeMounted() } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.cameBack() } }
    }

    private func volumeUnmounted(_ vol: String?) {
        guard let vol, wantRunning,
              folders.contains(where: { $0.online && ($0.path == vol || $0.path.hasPrefix(vol.hasSuffix("/") ? vol : vol + "/")) })
        else { return }
        note("volume unmounted: \(vol)")
        restart()
    }

    /// Restarts only if a folder came back: the helper keeps an `-offline` folder offline
    /// until it restarts. The volume's own path isn't compared, since a share can come
    /// back under another name (Comics-1).
    private func volumeMounted() {
        guard wantRunning, folders.contains(where: { !$0.online }) else { return }
        let before = folders
        _ = resolveFolders()
        guard !folders.elementsEqual(before, by: ==) else { return }
        note("a comics folder is back")
        restart()
    }

    /// Back from System Settings, maybe: what was refused there may be allowed now.
    private func cameBack() {
        for (path, c) in checks where c.denied != nil { check(path) }
        changed() // the login item is asked for in status()
    }

    /// The port saved in settings; takes effect on the next start.
    private var port: Int { let p = defaults.integer(forKey: "port"); return Self.validPort(p) ? p : 8081 }
    nonisolated static func validPort(_ p: Int) -> Bool { (1...65535).contains(p) }
    private var bookmarks: [Data] {
        get { defaults.array(forKey: Self.bookmarksKey) as? [Data] ?? [] }
        set { defaults.set(newValue, forKey: Self.bookmarksKey) }
    }

    // MARK: observing

    func observe(_ f: @escaping () -> Void) { observers.append(f) }
    private func changed() { observers.forEach { $0() } }

    func status() -> [String: Any] {
        [
            "state": state.rawValue,
            "detail": detail,
            "port": port,
            "activePort": activePort ?? port,
            "password": password ?? "",
            "urls": urls,
            "networks": networks.map { n -> [String: Any] in
                ["id": n.id, "name": n.name, "url": n.url, "vpn": n.vpn, "used": n.url == urls.first]
            },
            "folders": folders.map { f -> [String: Any] in
                let c = checks[f.path]
                return ["path": f.path, "online": f.online,
                        // Unknown until the background check is done: never stat a share here.
                        "writable": c?.writable ?? true,
                        "hasComics": c.map { $0.hasComics as Any } ?? NSNull(),
                        "loose": c?.loose ?? false,
                        "denied": c?.denied.map { $0 as Any } ?? NSNull()]
            },
            "scanned": scanned,
            "total": total,
            "launchAtLogin": SMAppService.mainApp.status == .enabled,
            "loginNeedsApproval": loginNeedsApproval,
            "settingsAside": defaults.string(forKey: Self.settingsAsideKey).map { $0 as Any } ?? NSNull(),
            "suggestedPort": suggestedPort.map { $0 as Any } ?? NSNull(),
            "problem": problem.map { $0.rawValue as Any } ?? NSNull(),
            "matchingData": matchingData.map { $0 as Any } ?? NSNull(),
        ]
    }

    // MARK: lifecycle

    /// Starts unless the helper is already running (so a stray start never interrupts a scan).
    func boot() { if proc == nil { restart() } }

    func restart() {
        killHelper()
        wantRunning = true
        failures = 0
        problem = nil
        launch()
    }

    func stop() {
        wantRunning = false
        killHelper()
        state = .stopped
        detail = ""
        problem = nil
        changed()
    }

    func addFolder(_ url: URL) throws {
        let key = url.resolvingSymlinksInPath().path
        guard !folders.contains(where: { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path == key }) else { return }
        let bm = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        bookmarks.append(bm)
        note("comics folder added: \(url.path)")
        folderListChanged()
    }

    func removeFolder(path: String) {
        guard let i = folders.firstIndex(where: { $0.path == path }) else { return }
        var bms = bookmarks
        bms.remove(at: i)
        bookmarks = bms
        note("comics folder removed: \(path)")
        folderListChanged()
    }

    /// Serves the folder that `path` is in instead of `path`.
    func useFolderAbove(path: String) throws {
        guard let i = folders.firstIndex(where: { $0.path == path }) else { return }
        let above = URL(fileURLWithPath: path).deletingLastPathComponent()
        let key = above.resolvingSymlinksInPath().path
        var bms = bookmarks
        if folders.contains(where: { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path == key }) {
            bms.remove(at: i)
        } else {
            bms[i] = try above.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        bookmarks = bms
        note("comics folder \(path) changed to the one above it")
        folderListChanged()
    }

    /// Which of the Mac's networks the scan code and Copy Address use. Kept, also while
    /// that network is away.
    func useNetwork(_ id: String) {
        defaults.set(id, forKey: Self.networkKey)
        changed()
    }

    /// Joining or leaving a network changes the address without a restart.
    private func checkNetworks() {
        let now = proc == nil ? networks : Self.lanNetworks(port: activePort ?? port)
        guard now != networks else { return }
        networks = now
        note("addresses: \(urls.joined(separator: " "))")
        changed()
    }

    func setPort(_ p: Int) {
        guard Self.validPort(p) else { return }
        defaults.set(p, forKey: "port")
        settingChanged()
    }

    /// False if the keychain refused the write; nothing changes then. A password that is
    /// only in memory would lock every device out at the next launch.
    @discardableResult
    func setPassword(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        guard writePassword(s, keychainService) else {
            note("could not save the new server password to the keychain")
            return false
        }
        password = s
        settingChanged()
        return true
    }

    func setLaunchAtLogin(_ on: Bool) throws {
        defer { changed() }
        loginRefused = false
        do {
            try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        } catch {
            if on {
                // Turned off in System Settings before: only the user can turn it on again, there.
                loginRefused = SMAppService.mainApp.status == .requiresApproval
                    || (error as NSError).code == Int(kSMErrorLaunchDeniedByUser)
                if loginRefused { return note("starting at login waits for approval in System Settings") }
            } else if SMAppService.mainApp.status != .enabled {
                return // it wasn't on
            }
            throw error
        }
    }

    /// Asked for, and macOS waits for the user to allow it in System Settings.
    private var loginNeedsApproval: Bool {
        let s = SMAppService.mainApp.status
        return s == .requiresApproval || (loginRefused && s != .enabled)
    }
    private var loginRefused = false

    /// The first password. The helper gets it this session also when the save fails; that is
    /// logged, so a password that changes on the next launch can be traced.
    private func saveFirstPassword(_ s: String) {
        password = s
        if !writePassword(s, keychainService) {
            note("could not save the server password to the keychain")
        }
    }

    /// A new password in place of one the keychain won't give. Only then: it locks out every
    /// device. False if the keychain didn't take it.
    func replacePassword() -> Bool {
        guard problem == .password else { return false }
        let new = Keychain.newPassword()
        guard replaceStored(new, keychainService) else {
            note("could not replace the server password in the keychain")
            return false
        }
        note("a new server password replaced the one the keychain wouldn't give")
        password = new
        restart()
        return true
    }

    /// False if the keychain refused the write; the helper isn't restarted then.
    @discardableResult
    func setComicVineKey(_ key: String) -> Bool {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Keychain.setPassword(k, service: keychainService, account: Keychain.comicVineAccount) else {
            note("could not save the ComicVine key to the keychain")
            return false
        }
        settingChanged()
        return true
    }

    func hasComicVineKey() -> Bool { comicVineKey() != nil }

    private func comicVineKey() -> String? {
        Keychain.password(service: keychainService, account: Keychain.comicVineAccount).flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: matching data

    private var configURL: URL { support.appendingPathComponent("config.yaml") }
    private static let matchingKey = "localcv_db_path"

    /// The server's own setting in config.yaml, so a path added by hand counts too.
    var matchingData: String? {
        (try? String(contentsOf: configURL, encoding: .utf8)).flatMap { Self.configValue($0, key: Self.matchingKey) }
    }

    /// nil turns matching off. Throws, changing nothing, if config.yaml can't be read.
    func setMatchingData(_ url: URL?) throws {
        let existing = FileManager.default.fileExists(atPath: configURL.path)
            ? try String(contentsOf: configURL, encoding: .utf8) : ""
        let text: String
        if let url {
            text = Self.mergeConfig(existing, setting: [(Self.matchingKey, try Self.yamlQuoted(url.path))])
        } else {
            text = existing.components(separatedBy: "\n")
                .filter { !$0.hasPrefix("\(Self.matchingKey):") }.joined(separator: "\n")
        }
        try text.write(to: configURL, atomically: true, encoding: .utf8)
        note(url.map { "matching data: \($0.path)" } ?? "matching data removed")
        settingChanged()
    }

    private static let settingsAsideKey = "settingsAside"

    /// config.yaml as it is. One that is there and can't be read is put aside, not written
    /// over: the matching data and the scan times in it can't be had any other way.
    private func settingsFile() throws -> Data {
        let fm = FileManager.default
        guard fm.fileExists(atPath: configURL.path) else { return Data() }
        if let data = try? Data(contentsOf: configURL) { return data }
        let aside = Self.asideName(at: Date())
        try fm.moveItem(at: configURL, to: support.appendingPathComponent(aside))
        defaults.set(aside, forKey: Self.settingsAsideKey)
        note("config.yaml can't be read: kept as \(aside), starting with new settings")
        return Data()
    }

    nonisolated static func asideName(at date: Date) -> String {
        "config-unreadable-\(date.ISO8601Format().replacingOccurrences(of: ":", with: "-")).yaml"
    }

    /// The person has seen that the settings file was put aside. The file stays.
    func forgetSettingsAside() {
        defaults.removeObject(forKey: Self.settingsAsideKey)
        changed()
    }

    // MARK: diagnostics

    /// A report to paste into a bug report. Secrets the app or config.yaml holds,
    /// and anything that looks like one in a URL, are blanked out.
    func diagnostics() -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let log = (try? Data(contentsOf: logURL)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        var lines = [
            "LCS \(version) (\(build))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "State: \(state.rawValue)",
            "Problem: \(problem?.rawValue ?? "none")",
            "Detail: \(detail)",
            "Port: \(activePort ?? port)",
            "Comics folders:",
        ]
        for f in folders {
            var flags = [f.online ? "online" : "offline"]
            if let c = checks[f.path] {
                flags.append(c.writable ? "writable" : "read-only")
                flags.append(c.denied.map { "can't be read: \($0)" } ?? (c.hasComics ? "has comics" : "no comics"))
            }
            lines.append("  \(f.path) (\(flags.joined(separator: ", ")))")
        }
        lines.append(Self.tuckedAnnualsLine(tuckedAnnuals))
        lines.append("Log:")
        lines += log.split(separator: "\n").suffix(200).map(String.init)
        let config = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        let reading = Keychain.readSilently(service: keychainService, account: Keychain.readingAccount).password
        let secrets = [password, comicVineKey(), reading].compactMap { $0 } + Self.configSecrets(config)
        return Self.redact(lines.joined(separator: "\n"), secrets: secrets)
    }

    /// Why the library has fewer series than folders. nil: the server hasn't said.
    nonisolated static func tuckedAnnualsLine(_ n: Int?) -> String {
        "Annual folders shown inside other series (not counted as series): " + (n.map { "\($0)" } ?? "unknown")
    }

    /// Values of every key that names a secret (metron_pass, push.register_secret, …), at any depth.
    nonisolated static func configSecrets(_ yaml: String) -> [String] {
        yaml.components(separatedBy: .newlines).compactMap { line in
            let l = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t-"))
            guard let colon = l.firstIndex(of: ":") else { return nil }
            let key = String(l[..<colon])
            guard key.range(of: "(?i)(pass|password|secret|key|token)$", options: .regularExpression) != nil else { return nil }
            return configValue(l, key: key)
        }
    }

    nonisolated static func redact(_ text: String, secrets: [String]) -> String {
        var out = text
        let encoded = secrets.compactMap { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) }
        // Longest first: one secret can contain another.
        for s in (secrets + encoded).filter({ !$0.isEmpty }).sorted(by: { $0.count > $1.count }) {
            out = out.replacingOccurrences(of: s, with: "•••")
        }
        // A login inside a URL: http://user:pass@host
        out = out.replacingOccurrences(
            of: #"([A-Za-z][A-Za-z0-9+.-]*://)[^/\s"]*@"#, with: "$1•••@", options: .regularExpression)
        return out.replacingOccurrences(
            of: #"(?i)((?:api_?key|token|password|secret)=)[^&\s"]+"#, with: "$1•••", options: .regularExpression)
    }

    private func folderListChanged() {
        checks = [:]
        checking = []
        checkGeneration += 1
        if wantRunning { restart() } else { _ = resolveFolders(); changed() }
    }

    /// Starts a background check for every online folder not checked yet.
    private func checkFolders() {
        for f in folders where f.online && checks[f.path] == nil { check(f.path) }
    }

    private func check(_ path: String) {
        guard !checking.contains(path) else { return }
        checking.insert(path)
        let gen = checkGeneration
        Task.detached(priority: .utility) { [weak self] in
            let r = ServerSupervisor.checkFolder(URL(fileURLWithPath: path))
            await self?.checked(path, r, gen)
        }
    }

    private func checked(_ path: String, _ r: FolderCheck, _ gen: Int) {
        guard gen == checkGeneration else { return }
        checking.remove(path)
        checks[path] = r
        changed()
    }

    struct FolderCheck {
        let writable, hasComics: Bool
        /// Comics lie in it and it has no folders: maybe one series, not a library.
        let loose: Bool
        /// Who doesn't let LCS read it: see `refusal`.
        var denied: String?
    }

    /// Why a folder that is there can't be read: "privacy" is macOS asking the user first
    /// (Files & Folders in System Settings), "permissions" the folder's own. nil: it can be,
    /// or something else is wrong. Waits while macOS shows its question.
    nonisolated static func refusal(_ path: String) -> String? {
        func why(_ code: Int32) -> String? { code == EPERM ? "privacy" : code == EACCES ? "permissions" : nil }
        guard let d = opendir(path) else { return why(errno) }
        defer { closedir(d) }
        errno = 0
        return readdir(d) == nil ? why(errno) : nil
    }

    nonisolated static func checkFolder(_ url: URL) -> FolderCheck {
        if let denied = refusal(url.path) {
            return FolderCheck(writable: true, hasComics: false, loose: false, denied: denied)
        }
        let readOnly = (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        return FolderCheck(writable: FileManager.default.isWritableFile(atPath: url.path) && !readOnly,
                           hasComics: folderHasComics(url), loose: folderIsLoose(url))
    }

    private nonisolated static let comicExtensions: Set<String> = ["cbz", "cbr", "cb7", "cbt", "pdf", "epub"]

    nonisolated static func folderIsLoose(_ url: URL) -> Bool {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return false }
        var comics = false
        for f in items {
            if (try? f.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return false }
            comics = comics || comicExtensions.contains(f.pathExtension.lowercased())
        }
        return comics
    }

    /// True at the first comic file at any depth; hidden files and packages are skipped.
    nonisolated static func folderHasComics(_ url: URL) -> Bool {
        guard let e = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return false }
        for case let f as URL in e where comicExtensions.contains(f.pathExtension.lowercased())
            && (try? f.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { return true }
        return false
    }

    private func settingChanged() {
        if wantRunning { restart() } else { changed() }
    }

    private func launch() {
        defer { changed() }
        guard proc == nil, wantRunning else { return }
        suggestedPort = nil
        if problem != .crash { problem = nil }
        let resolved = resolveFolders()
        guard !resolved.isEmpty else {
            state = .stopped; detail = "Add a comics folder to start the server."; problem = nil; return
        }
        // The helper keeps an offline folder's series only if it is told the folder's path;
        // one it isn't told about counts as removed and its series are deleted. So a folder
        // whose path isn't known holds the start, as does having nothing to serve.
        let offline = folders.filter { !$0.online }.map(\.path)
        let unknown = offline.filter { !$0.hasPrefix("/") }
        let folderURLs = resolved.compactMap { $0 }
        guard unknown.isEmpty, !folderURLs.isEmpty else {
            let waiting = (unknown.isEmpty ? offline : unknown).joined(separator: ", ")
            state = .offline
            problem = .offline
            detail = "Waiting for \(waiting). Connect it, then retry."
            note("not starting: offline \(waiting)")
            return
        }
        let p = port
        if Self.portInUse(p) {
            state = .stopped
            problem = .port
            suggestedPort = Self.nextFreePort(after: p)
            detail = "Port \(p) is in use by another app."
            note("not starting: port \(p) in use")
            return
        }
        guard let exe = helperURL else {
            state = .stopped; detail = "A part of LCS is missing. Download LCS again."; problem = .other; return
        }
        if password == nil {
            // Only a missing item gets a new password: replacing one we merely couldn't
            // read (denied, locked, ACL) would lock every paired device out.
            let r = readPassword(keychainService)
            if r.status == errSecItemNotFound {
                saveFirstPassword(Keychain.newPassword())
            } else if r.status == errSecSuccess, let p = r.password {
                password = p
            } else {
                state = .stopped; detail = "Your Mac's keychain won't give LCS the server's password."
                problem = .password
                note("not starting: keychain read failed (\(r.status))")
                return
            }
        }
        do {
            for u in folderURLs { if u.startAccessingSecurityScopedResource() { scoped.append(u) } }
            // The helper can't use our app-scoped bookmarks; plain bookmarks made
            // while we hold access carry the grant.
            var files: [URL] = []
            for (i, u) in folderURLs.enumerated() {
                let f = support.appendingPathComponent("folder-\(i).bookmark")
                try u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil).write(to: f)
                files.append(f)
            }
            // Only the keys the app owns are set; anything the status page saved stays.
            let cfg = configURL
            try Self.mergeConfig(try settingsFile(), setting: [
                ("port", "\(p)"),
                ("db_path", "\"\(support.appendingPathComponent("gutter.db").path)\""),
                ("writeback_disabled", "true"),
            ]).write(to: cfg, options: .atomic)

            let pr = Process()
            pr.executableURL = exe
            pr.arguments = Self.helperArguments(config: cfg, bookmarkFiles: files, offline: offline)
            pr.currentDirectoryURL = support
            pr.environment = helperEnvironment()
            rotateLog()
            let log = try openLog()
            logStart = (try? log.seekToEnd()) ?? 0
            pr.standardOutput = log
            pr.standardError = log
            pr.terminationHandler = { [weak self] done in Task { @MainActor in self?.exited(done) } }
            try pr.run()
            proc = pr
            activePort = p
            startedAt = Date()
            networks = Self.lanNetworks(port: p)
            scanned = 0; total = 0; tuckedAnnuals = nil
            note("helper pid \(pr.processIdentifier) on port \(p); addresses: \(urls.joined(separator: " "))")
            if !offline.isEmpty { note("serving without offline \(offline.joined(separator: ", "))") }
            state = .starting
            if problem == nil { problem = folderProblem } // a crash stays until it answers
            detail = ""
            startPolling()
        } catch {
            releaseScope()
            detail = "Could not start: \(error.localizedDescription)"
            state = .stopped
            problem = .other
        }
    }

    /// What stays wrong while the server is up.
    private var folderProblem: Problem? { folders.contains { !$0.online } ? .offline : nil }

    /// No inherited GUTTER_* (auth, writeback): only the app's settings apply.
    func helperEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GUTTER_") }
        env["GUTTER_PASSWORD"] = password ?? ""
        if let k = comicVineKey() { env["GUTTER_COMICVINE_KEY"] = k }
        return env
    }

    private func exited(_ p: Process) {
        guard p === proc else { return } // killHelper already handled it
        proc = nil
        poller?.invalidate()
        releaseScope()
        note("helper exited with status \(p.terminationStatus)")
        state = .stopped
        defer { changed() }
        guard wantRunning else { return }
        if Date().timeIntervalSince(startedAt) > 60 { failures = 0 }
        failures += 1
        problem = .crash
        let delay = Self.backoff(failures: failures)
        let why = StopReason.text(log: StopReason.tail(of: logURL, from: logStart),
                                  signal: p.terminationReason == .uncaughtSignal ? p.terminationStatus : nil)
        note("why: \(why)")
        detail = "\(why) LCS tries again in \(Int(delay)) seconds."
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.launch() }
    }

    /// SIGTERM, then SIGKILL after 3s. Synchronous so quit never leaves an orphan.
    private func killHelper() {
        poller?.invalidate()
        defer { releaseScope() }
        guard let p = proc else { return }
        proc = nil
        p.terminationHandler = nil
        p.terminate()
        let deadline = Date().addingTimeInterval(3)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning {
            // isRunning is still true, so Foundation hasn't reaped it and the pid should still be ours.
            kill(p.processIdentifier, SIGKILL)
            // Not waitUntilExit: it spins the run loop and channel calls could re-enter here.
            while p.isRunning { usleep(10_000) }
        }
        note("helper stopped")
    }

    private func releaseScope() {
        scoped.forEach { $0.stopAccessingSecurityScopedResource() }
        scoped = []
    }

    /// Resolves every bookmark without UI or mounting; nil = offline. Refreshes stale ones.
    private func resolveFolders() -> [URL?] {
        var bms = bookmarks
        var out: [URL?] = []
        var list: [(path: String, online: Bool)] = []
        for (i, bm) in bms.enumerated() {
            var stale = false
            if let u = try? URL(resolvingBookmarkData: bm, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                bookmarkDataIsStale: &stale),
               FileManager.default.fileExists(atPath: u.path) {
                let recorded = URL.resourceValues(forKeys: [.volumeURLKey], fromBookmarkData: bm)?.volume
                let current = try? u.resourceValues(forKeys: [.volumeURLKey]).volume
                // An unmounted share can leave its empty mount point behind: same path, other volume.
                if Self.leftoverMountPoint(recorded: recorded, current: current, path: u) {
                    out.append(nil)
                    list.append((u.path, false))
                    continue
                }
                // A share that remounted elsewhere (Comics-1) gets a fresh bookmark, so the
                // recorded volume follows it.
                let moved = recorded != nil && current != nil
                    && recorded?.resolvingSymlinksInPath().path != current?.resolvingSymlinksInPath().path
                if stale || moved, let fresh = try? u.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                    bms[i] = fresh
                    note("refreshed bookmark for \(u.path)")
                }
                out.append(u)
                list.append((u.path, true))
            } else {
                let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bm)?.path ?? "a comics folder"
                out.append(nil)
                list.append((path, false))
            }
        }
        if bms != bookmarks { bookmarks = bms }
        folders = list
        checkFolders()
        return out
    }

    // MARK: pure helpers

    /// Sets top-level `key: value` lines in a flat YAML file, replacing a key's
    /// line if present and appending it otherwise. Every other line is kept.
    nonisolated static func mergeConfig(_ existing: String?, setting pairs: [(String, String)]) -> String {
        var lines = (existing ?? "").components(separatedBy: "\n")
        while lines.last == "" { lines.removeLast() }
        for (key, value) in pairs {
            let line = "\(key): \(value)"
            if let i = lines.firstIndex(where: { $0.hasPrefix("\(key):") }) {
                lines[i] = line
            } else {
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The same on the file's bytes. One that isn't text any more (a disk error)
    /// keeps its damage, so the helper sees it, puts a copy aside, starts with what
    /// it can still read and says so. Latin-1 gives each byte its own character.
    nonisolated static func mergeConfig(_ existing: Data, setting pairs: [(String, String)]) -> Data {
        if let text = String(data: existing, encoding: .utf8) {
            return Data(mergeConfig(text, setting: pairs).utf8)
        }
        func bytes(_ d: Data) -> String { String(String.UnicodeScalarView(d.map { Unicode.Scalar($0) })) }
        let merged = mergeConfig(bytes(existing), setting: pairs.map { ($0.0, bytes(Data($0.1.utf8))) })
        return Data(merged.unicodeScalars.map { UInt8($0.value) })
    }

    /// A top-level scalar from a flat YAML file: plain, 'single' or "double" quoted,
    /// with or without a trailing comment. nil when missing or empty.
    nonisolated static func configValue(_ yaml: String, key: String) -> String? {
        guard let line = yaml.components(separatedBy: .newlines).first(where: { $0.hasPrefix("\(key):") }) else { return nil }
        let raw = line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
        var value = raw
        if let r = raw.range(of: #"^"(?:[^"\\]|\\.)*""#, options: .regularExpression) {
            // A JSON string is also a YAML double-quoted one.
            value = (try? JSONDecoder().decode(String.self, from: Data(raw[r].utf8))) ?? String(raw[r].dropFirst().dropLast())
        } else if let r = raw.range(of: #"^'(?:[^']|'')*'"#, options: .regularExpression) {
            value = raw[r].dropFirst().dropLast().replacingOccurrences(of: "''", with: "'")
        } else if let r = raw.range(of: #"(^|\s)#.*$"#, options: .regularExpression) {
            value = raw[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
        }
        return value.isEmpty ? nil : value
    }

    nonisolated static func yamlQuoted(_ s: String) throws -> String {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return String(decoding: try e.encode(s), as: UTF8.self)
    }

    /// True when `path` sits inside the bookmark's recorded mount point but that path is
    /// now on another volume: the share is gone and only its empty directory is left.
    /// No recorded volume, or the boot volume (it can't unmount), is never a leftover.
    nonisolated static func leftoverMountPoint(recorded: URL?, current: URL?, path: URL) -> Bool {
        guard let r = recorded?.resolvingSymlinksInPath().path, r != "/",
              r != current?.resolvingSymlinksInPath().path else { return false }
        let p = path.resolvingSymlinksInPath().path
        return p == r || p.hasPrefix(r + "/")
    }

    static func backoff(failures: Int) -> TimeInterval { min(pow(2, Double(failures)), 60) }

    static func helperArguments(config: URL, bookmarkFiles: [URL], offline: [String]) -> [String] {
        ["-config", config.path] + bookmarkFiles.flatMap { ["-bookmark", $0.path] }
            + offline.flatMap { ["-offline", $0] }
    }

    /// The first port above `after` that binds on 127.0.0.1.
    static func nextFreePort(after: Int) -> Int {
        var p = after + 1
        while p < 65535 && !canBind(p) { p += 1 }
        return p
    }

    /// In use = can't bind and something answers. A bind that fails only because of
    /// TIME_WAIT sockets left by our own last helper doesn't count.
    private static func portInUse(_ p: Int) -> Bool { !canBind(p) && accepts(p) }

    private static func loopback(_ port: Int) -> sockaddr_in {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = in_port_t(UInt16(port).bigEndian)
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        return a
    }

    private static func withSocket(_ port: Int, _ op: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var a = loopback(port)
        return withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { op(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        } == 0
    }

    private static func canBind(_ p: Int) -> Bool { withSocket(p) { bind($0, $1, $2) } }
    private static func accepts(_ p: Int) -> Bool { withSocket(p) { connect($0, $1, $2) } }

    // MARK: status

    private struct ScanStatus: Decodable {
        let is_scanning: Bool
        let scanned: Int
        let total: Int
        let tucked_annuals: Int?
    }

    private func startPolling() {
        poller?.invalidate()
        poller = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkNetworks()
                await self?.poll()
            }
        }
        Task { await poll() }
    }

    private func poll() async {
        guard proc != nil, let p = activePort else { return }
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(p)/library/refresh/status")!, timeoutInterval: 2)
        req.setValue("Basic " + Data("spinrack:\(password ?? "")".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let s = try? JSONDecoder().decode(ScanStatus.self, from: data), proc != nil else { return }
        tuckedAnnuals = s.tucked_annuals
        let next: State = s.is_scanning ? .scanning : .running
        let recovered = problem != folderProblem
        problem = folderProblem // it answers
        guard recovered || next != state || s.scanned != scanned || s.total != total else { return }
        state = next
        scanned = s.scanned
        total = s.total
        detail = s.is_scanning && s.total > 0 ? "\(s.scanned) of \(s.total) files" : ""
        changed()
    }

    /// One of the Mac's networks, with this server's address on it.
    struct Network: Equatable {
        let id: String // en0
        let name: String // Wi-Fi
        let url: String
        let vpn: Bool
    }

    /// The networks phones and iPads can reach this Mac on, a VPN last: a device at home
    /// is on it only if it runs the same VPN.
    private static func lanNetworks(port: Int) -> [Network] {
        var out: [Network] = []
        var ifa: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifa) == 0 else { return [] }
        defer { freeifaddrs(ifa) }
        var names: [String: String] = [:]
        for i in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            if let id = SCNetworkInterfaceGetBSDName(i) as String?,
               let name = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? { names[id] = name }
        }
        var cur = ifa
        while let i = cur?.pointee {
            defer { cur = i.ifa_next }
            let flags = Int32(i.ifa_flags)
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host), id = String(cString: i.ifa_name)
            guard !ip.hasPrefix("169.254."), !out.contains(where: { $0.id == id }) else { continue }
            let vpn = flags & IFF_POINTOPOINT != 0
            out.append(Network(id: id, name: vpn ? "VPN" : names[id] ?? "Other network",
                               url: "http://\(ip):\(port)", vpn: vpn))
        }
        return usualOrder(out, known: Set(names.keys))
    }

    /// Wi-Fi and Ethernet, then the networks of virtual machines and the like, then VPNs.
    nonisolated static func usualOrder(_ all: [Network], known: Set<String>) -> [Network] {
        all.filter { !$0.vpn && known.contains($0.id) } + all.filter { !$0.vpn && !known.contains($0.id) }
            + all.filter(\.vpn)
    }

    /// The picked network first; the others stay in order.
    nonisolated static func useFirst(_ all: [Network], picked: String?) -> [Network] {
        all.filter { $0.id == picked } + all.filter { $0.id != picked }
    }

    /// What macOS says about its firewall and this app, as its tool prints it. Dart reads it.
    /// Empty when it says nothing.
    nonisolated static func firewallReport(_ apps: [String]) -> String {
        ([["--getglobalstate"]] + apps.map { ["--getappblocked", $0] }).map { arguments in
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/libexec/ApplicationFirewall/socketfilterfw")
            p.arguments = arguments
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return "" }
            let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return text
        }.joined(separator: "\n")
    }

    /// The programs a firewall rule can be about: the server and LCS itself.
    var firewallApps: [String] { [helperURL?.path, Bundle.main.bundlePath].compactMap { $0 } }

    // MARK: log

    /// helper.log at 5 MB becomes helper.log.1. Only called in launch() before spawning,
    /// never while a helper holds the file open.
    private func rotateLog() {
        let fm = FileManager.default
        guard let size = try? fm.attributesOfItem(atPath: logURL.path)[.size] as? Int, size > 5_000_000 else { return }
        let old = support.appendingPathComponent("helper.log.1")
        try? fm.removeItem(at: old)
        try? fm.moveItem(at: logURL, to: old)
    }

    /// helper.log gets the helper's stdout/stderr plus "[app]" lifecycle lines.
    private func openLog() throws -> FileHandle {
        // O_APPEND: the helper and the app both write here; plain offsets would clobber each other.
        let fd = open(logURL.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private func note(_ s: String) {
        guard let h = try? openLog() else { return }
        h.write(Data("\(Date().ISO8601Format()) [app] \(s)\n".utf8))
        try? h.close()
    }
}
