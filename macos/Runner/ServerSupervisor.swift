import AppKit
import Darwin
import ServiceManagement
import SystemConfiguration

/// Runs the bundled gutter-server helper: comics folder bookmarks, config,
/// restarts, logs, status. Ported from gutter-server's macapp/GutterServer/Server.swift.
@MainActor
final class ServerSupervisor {
    nonisolated static let appSupport = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(TestCopy.supportFolder)
    /// What macOS calls the server, in Activity Monitor and in the firewall's question.
    nonisolated static let helperName = "LCS Server"
    /// Its name in LCS 1.3 and before: one of those can still be there after an update.
    nonisolated static let helperNames = [helperName, "gutter-server"]
    static let shared = ServerSupervisor(
        support: appSupport,
        defaults: .standard,
        helperURL: Bundle.main.url(forAuxiliaryExecutable: helperName),
        keychainService: Keychain.appService)

    enum State: String { case stopped, starting, running, scanning, offline }

    /// Why comics can't be served.
    enum Problem: String { case offline, port, crash, password, missing, other }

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
    let helperURL: URL?
    private let keychainService: String
    private static let bookmarksKey = "folderBookmarks"

    private var password: String?
    private var activePort: Int?
    private var networks: [Network] = []
    /// Addresses for other devices, the one to use first.
    private var urls: [String] { Self.useFirst(networks, picked: pickedNetwork).map(\.url) }
    private static let networkKey = "network"
    private var pickedNetwork: String? { defaults.string(forKey: Self.networkKey) }
    private var folders: [Folder] = [] // one for each bookmark, in their order
    private var scanned = 0, total = 0
    /// When the last scan ended, as the server writes it: only to tell one scan from the next.
    /// One that starts and ends between two polls shows in nothing else.
    private(set) var lastScan: String?
    private var tuckedAnnuals: Int? // nil until the server says
    private var suggestedPort: Int?
    /// Background folder checks by path; cleared when the folder list changes.
    private var checks: [String: FolderCheck] = [:]
    private var checking: Set<String> = []
    private var checkStops: [String: StopFlag] = [:]
    private var checkGeneration = 0

    private var proc: Process? {
        didSet {
            guard proc == nil else { return }
            beside?.stop()
            beside = nil
        }
    }
    /// The folder watch and what else goes with a running helper.
    private var beside: BesideServer?
    private(set) var wantRunning = false
    /// A backup is being put back: the server can't start meanwhile (LibraryBackup.swift).
    var restoring = false
    /// Stopped helpers that are still there: one waiting for a drive that doesn't answer
    /// only ends when the drive lets go of it. No new one starts before that, because
    /// they hold the port and the library.
    private var leaving: [Process] = []
    private var waitingSince: Date?
    private var willTryAgain = false
    private var failures = 0
    /// It failed five times in a row: it waits for someone to do something about it.
    private var gaveUp: Bool { failures >= 5 && proc == nil }
    private(set) var startedAt = Date()
    private var logStart: UInt64 = 0 // where this helper's lines begin in helper.log
    /// When the helper last stopped; nil until it has, since LCS opened.
    private(set) var stoppedAt: Date?
    private var scoped: [URL] = [] // security scope held while the helper runs
    private var poller: Timer?
    /// Who can see what the server does: nobody while only the menu bar icon is there. Then
    /// LCS looks less often, and the Mac's processor can rest.
    enum Viewer { case window, panel, shortcut }
    private var viewers: Set<Viewer> = [.window]
    var isWatched: Bool { !viewers.isEmpty }
    /// How often the server has stopped by itself, since LCS opened.
    private var stops = 0
    /// macOS doesn't show LCS's notifications (Notifier).
    var notificationsDenied = false { didSet { if notificationsDenied != oldValue { changed() } } }
    private var observers: [() -> Void] = []
    private var polling = false
    private var unanswered = 0
    private var hasAnswered = false // this helper, so far
    /// It has been starting for a minute: "silent" without a word from it, "preparing" when it
    /// says itself that it isn't ready (a large library after an update).
    private var slowStart: String?
    /// Runs each time the server has answered, for what wants to ask it more (Notifier).
    var onAnswer: () -> Void = {}
    private var macName = ""
    private lazy var times = FolderTimes(defaults: defaults)
    /// When a server that had stopped answering was last started again; nil once the user said OK.
    private var frozeAt: Date?

    private let readPassword: (String) -> (password: String?, status: OSStatus)
    private let readKey: (String) -> (password: String?, status: OSStatus)
    private let freeSpace: (URL) -> Int64?
    /// The keychain has a ComicVine key and won't give it, so nothing is looked up.
    private var keyBlocked = false
    /// The free space, while it is too little.
    private var lowSpace: Int64?
    private let writePassword: (_ password: String, _ service: String) -> Bool
    private let replaceStored: (_ password: String, _ service: String) -> Bool
    private let drives: Drives
    private let isOldHelper: (pid_t) -> Bool

    /// A comics folder, as it was found the last time.
    private struct Folder {
        let bookmark: Data
        var found: FoundFolder
        var online: Bool
        var path: String { found.path }
    }

    // MARK: drives, what is known of them

    /// How long things may take. Tests shorten them.
    struct Patience {
        var look = 0.25          // the main thread waits this long for the folders, so that a start is one step
        var slowDrive = 12.0     // a sleeping disk needs a while; then the others are served without it
        var silent = 25.0        // a share that hasn't answered for this long is offline
        var error = 15.0         // and one that gives errors for this long; after a sleep the first ones do
        var askEvery = 20.0
        var mind = 10.0
        var reconnect = 180.0
        var eject = 15.0         // an eject that hasn't happened by then isn't going to
        var poll = 5.0
        var pollHidden = 30.0    // while nobody sees it
        var mindHidden = 30.0
        var frozenPolls = 8      // unanswered in a row
        var retry = 1.0          // times `backoff`
        var slowStart = 60.0     // a server that starts and says nothing for this long needs a word
        var portRefused = 60.0   // before a port is tried again that looks free and isn't
        var tell = 15.0          // the server has this long to take other folders
        var restore = 30.0       // a stopped helper that is still there then holds up a restore
    }
    var patience = Patience()

    private var finding: [Data: Asking<FoundFolder>] = [:] // not answered yet, so asked once
    private var probes: [String: (since: Date, asking: Asking<Bool>)] = [:] // by folder path, the same
    private var lastAnswer: [String: Date] = [:]
    private var silent: Set<String> = []     // connected, but doesn't answer
    private var ejecting: Set<String> = []   // drives, from the request until it's done
    private var ejected: Set<String> = []    // folders someone put away: not reconnected unasked
    private var connecting: Set<String> = []
    private var badSince: [String: Date] = [:]    // answers, but with an error
    private var reconnectAfter: [String: Date] = [:]
    private var trouble: [String: Drives.Trouble] = [:]
    private var nextReconnect = Date.distantPast
    private var lookID = 0
    private var startAfterLook = false
    /// The folders the running helper was given, or the last start was tried with.
    private var served: [Served] = []
    private struct Served: Equatable {
        let path: String
        let online: Bool
        /// An offline one is only a name to the helper.
        static func == (a: Served, b: Served) -> Bool { a.online == b.online && (!a.online || a.path == b.path) }
    }
    /// Folders that are somewhere else than where the helper knows them.
    private var moved: [String: String] = [:]
    /// The helper that is being told of other folders.
    private var telling: Process?
    /// Lets only this app tell it: with the password alone a device could have any folder shared.
    private let appKey = UUID().uuidString
    private var seeking: Set<String> = [] // folders asked whether they are still there
    /// The helper itself couldn't have the port, though it looked free: not tried again before this.
    private var portAgain = Date.distantPast
    private var portHolder: Ports.Holder?
    private var minder: Timer?
    private var asleep = false
    private var ejectWatch: EjectWatch?

    init(support: URL, defaults: UserDefaults, helperURL: URL?, keychainService: String = Keychain.service,
         drives: Drives = Drives(), isOldHelper: ((pid_t) -> Bool)? = nil,
         readPassword: @escaping (String) -> (password: String?, status: OSStatus) = { Keychain.read(service: $0) },
         readKey: @escaping (String) -> (password: String?, status: OSStatus) = { Keychain.read(service: $0, account: Keychain.comicVineAccount) },
         freeSpace: @escaping (URL) -> Int64? = { ServerSupervisor.freeSpace(at: $0) },
         writePassword: @escaping (_ password: String, _ service: String) -> Bool = { Keychain.setPassword($0, service: $1) },
         replaceStored: @escaping (_ password: String, _ service: String) -> Bool = { Keychain.replacePassword($0, service: $1) }) {
        self.drives = drives
        self.isOldHelper = isOldHelper ?? { pid in
            (Self.helperNames + [helperURL?.lastPathComponent ?? ""]).contains { Self.isOrphan(pid, named: $0) }
        }
        self.support = support
        self.defaults = defaults
        self.helperURL = helperURL
        self.keychainService = keychainService
        self.readPassword = readPassword
        self.readKey = readKey
        self.freeSpace = freeSpace
        self.writePassword = writePassword
        self.replaceStored = replaceStored
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        password = readPassword(keychainService).password
        look()
        checkSpace()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.checkSpace() }
        }
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ f: @escaping @MainActor (ServerSupervisor, String?) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let vol = (n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.path
                MainActor.assumeIsolated { if let self { f(self, vol) } }
            }
        }
        on(NSWorkspace.willUnmountNotification) { s, vol in if let vol { s.volumeLeaving(vol) } }
        on(NSWorkspace.didUnmountNotification) { s, vol in if let vol { s.volumeUnmounted(vol) } }
        on(NSWorkspace.didMountNotification) { s, _ in s.volumeMounted() }
        on(NSWorkspace.didRenameVolumeNotification) { s, _ in s.look() }
        on(NSWorkspace.willSleepNotification) { s, _ in s.asleep = true }
        on(NSWorkspace.didWakeNotification) { s, _ in s.woke() }
        // willUnmount alone isn't promised to come in time; this is asked, and waited for.
        ejectWatch = EjectWatch { [weak self] vol in MainActor.assumeIsolated { self?.volumeLeaving(vol) } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.cameBack() } }
    }

    /// Back from System Settings, maybe: what was refused there may be allowed now.
    private func cameBack() {
        for (path, c) in checks where c.denied != nil { check(path) }
        changed() // the login item is asked for in status()
    }

    /// The port saved in settings; takes effect on the next start.
    private var port: Int { let p = defaults.integer(forKey: "port"); return Self.validPort(p) ? p : TestCopy.defaultPort }
    nonisolated static func validPort(_ p: Int) -> Bool { (1...65535).contains(p) }
    private var bookmarks: [Data] {
        get { defaults.array(forKey: Self.bookmarksKey) as? [Data] ?? [] }
        set { defaults.set(newValue, forKey: Self.bookmarksKey) }
    }

    // MARK: observing

    func observe(_ f: @escaping () -> Void) { observers.append(f) }
    private func changed() { observers.forEach { $0() } }

    // MARK: only the menu bar icon

    /// The window or the panel can be seen, or can't any more. Coming back, everything is
    /// asked at once.
    func sees(_ viewer: Viewer, _ on: Bool) {
        let was = isWatched
        if on { viewers.insert(viewer) } else { viewers.remove(viewer) }
        guard isWatched != was else { return }
        pacePolls()
        if minder?.isValid == true { startMinding() }
        if isWatched, proc != nil {
            Task { await poll() }
            mind()
        }
    }

    /// Fast also until it has answered, and when it doesn't: a crash or a hang is noticed as
    /// soon as before.
    private var pollEvery: TimeInterval {
        isWatched || !hasAnswered || unanswered > 0 ? patience.poll : patience.pollHidden
    }
    private var mindEvery: TimeInterval { isWatched ? patience.mind : patience.mindHidden }

    /// macOS wakes up once for several timers when they may be late.
    private func every(_ seconds: TimeInterval, _ f: @escaping @MainActor (ServerSupervisor) -> Void) -> Timer {
        let t = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { f(self) } }
        }
        if !isWatched { t.tolerance = seconds / 5 }
        return t
    }

    private func pacePolls() {
        guard let poller, poller.isValid, poller.timeInterval != pollEvery else { return }
        poller.invalidate()
        self.poller = every(pollEvery) { s in Task { await s.poll() } }
    }

    // MARK: settings of the Mac's side

    func setNotify(_ key: String, _ on: Bool) {
        defaults.set(on, forKey: key)
        changed()
    }

    nonisolated static let dockKey = "keepDockIcon"
    func setKeepDockIcon(_ on: Bool) {
        defaults.set(on, forKey: Self.dockKey)
        changed()
    }

    /// What a notification can be about.
    var noticeFacts: ProblemNotices.Facts {
        .init(offline: wantRunning ? folders.filter { !$0.online && !ejected.contains($0.path) }.map(\.path) : [],
              server: problem == .offline ? nil : problem?.rawValue, stops: stops)
    }

    func status() -> [String: Any] {
        [
            "state": state.rawValue,
            "detail": detail,
            "port": port,
            // What the running server has, else the one it will have.
            "activePort": proc == nil ? port : activePort ?? port,
            "password": password ?? "",
            "guestPassword": guestPassword ?? "",
            "urls": urls,
            "networks": networks.map { n -> [String: Any] in
                ["id": n.id, "name": n.name, "url": n.url, "vpn": n.vpn, "used": n.url == urls.first,
                 "lasting": n.id == Self.lastingID]
            },
            "folders": folders.map { f -> [String: Any] in
                let c = checks[f.path]
                return ["path": f.path, "online": f.online,
                        // Only of a folder that is offline.
                        "share": f.found.share != nil,
                        "connecting": connecting.contains(f.path),
                        "why": f.online ? NSNull() : why(f).map { $0 as Any } ?? NSNull(),
                        "offlineSince": f.online ? NSNull() : times.away[f.path].map { Int($0 * 1000) as Any } ?? NSNull(),
                        "lastSeen": f.online ? NSNull() : times.seen[f.path].map { Int($0 * 1000) as Any } ?? NSNull(),
                        // Unknown until the background check is done: never stat a share here.
                        "writable": c?.writable ?? true,
                        "hasComics": c.map { $0.hasComics as Any } ?? NSNull(),
                        "loose": c?.loose ?? false,
                        "denied": c?.denied.map { $0 as Any } ?? NSNull()]
            },
            "macName": macName,
            "slowStart": slowStart.map { $0 as Any } ?? NSNull(),
            "announced": announced,
            "keepAwake": keepAwake,
            "keepDockIcon": defaults.bool(forKey: Self.dockKey),
            "notifyProblems": Notifier.isOn(Notifier.problemsKey, defaults),
            "notifyNewComics": Notifier.isOn(Notifier.newComicsKey, defaults),
            "notifyNewDevices": Notifier.isOn(Notifier.newDevicesKey, defaults),
            "notificationsDenied": notificationsDenied,
            "lastScan": lastScan.map { $0 as Any } ?? NSNull(),
            "scanned": scanned,
            "total": total,
            "launchAtLogin": SMAppService.mainApp.status == .enabled,
            "loginNeedsApproval": loginNeedsApproval,
            "settingsAside": defaults.string(forKey: Self.settingsAsideKey).map { $0 as Any } ?? NSNull(),
            "suggestedPort": suggestedPort.map { $0 as Any } ?? NSNull(),
            "portHolder": suggestedPort == nil ? NSNull() : portHolder.map {
                switch $0 { case .account(let name): name as Any; case .lcs: "" as Any; case .app: NSNull() as Any }
            } ?? NSNull(),
            "portApp": suggestedPort == nil ? NSNull() : portHolder.map {
                if case .app(let name) = $0 { name as Any } else { NSNull() as Any }
            } ?? NSNull(),
            "problem": problem.map { $0.rawValue as Any } ?? NSNull(),
            "gaveUp": problem == .crash && gaveUp,
            "matchingData": matchingData.map { $0 as Any } ?? NSNull(),
            "keyBlocked": keyBlocked,
            "lowSpace": lowSpace.map { DiskSpace.words($0) as Any } ?? NSNull(),
            "startedOver": startedOver,
            "frozeAt": frozeAt.map { Int($0.timeIntervalSince1970 * 1000) as Any } ?? NSNull(),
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

    /// `quitting`: LCS is about to be gone, so this waits longer for the helper, though never
    /// past five seconds. One that is still there then has been told to end and does so when
    /// its drive lets go; the next LCS waits for it.
    func stop(quitting: Bool = false) {
        let wantedBefore = wantRunning
        wantRunning = false
        if proc != nil { stoppedAt = Date() }
        if wantedBefore { noteTimes(now: true) }
        startAfterLook = false
        waitingSince = nil
        slowStart = nil
        minder?.invalidate()
        killHelper(quitting: quitting)
        state = .stopped
        detail = ""
        problem = nil
        changed()
    }

    enum Added: Equatable { case added, listed(path: String, online: Bool) }

    /// What became of each folder that was picked.
    struct Picked: Equatable {
        struct Listed: Equatable { let path: String; let online: Bool }
        struct Refused: Equatable { let name, why: String }
        var added: [String] = []
        /// Here already.
        var listed: [Listed] = []
        var refused: [Refused] = []
    }

    /// Adds what can be added, and has the server take them all at once. One that is refused
    /// doesn't keep the others out.
    @discardableResult
    func addFolders(_ urls: [URL]) -> Picked {
        var out = Picked(), changes = false, keys: Set<String> = []
        for url in urls where keys.insert(url.resolvingSymlinksInPath().path).inserted {
            do {
                let (what, changed) = try take(url)
                changes = changes || changed
                switch what {
                case .added: out.added.append(url.path)
                case .listed(let path, let online): out.listed.append(.init(path: path, online: online))
                }
            } catch {
                note("could not add \(url.path): \(error.localizedDescription)")
                out.refused.append(.init(name: url.lastPathComponent, why: error.localizedDescription))
            }
        }
        if changes { folderListChanged() }
        return out
    }

    @discardableResult
    func addFolder(_ url: URL) throws -> Added {
        let (what, changed) = try take(url)
        if changed { folderListChanged() }
        return what
    }

    /// `listed`: it was here already. One that was offline is taken up again when what was
    /// picked is the folder itself, not the empty one a lost drive leaves in its place.
    private func take(_ url: URL) throws -> (what: Added, changed: Bool) {
        let key = url.resolvingSymlinksInPath().path
        if let i = folders.firstIndex(where: { $0.path == url.path || $0.path == key || $0.found.key == key }) {
            let f = folders[i]
            guard !f.online else { return (.listed(path: f.path, online: true), false) }
            let recorded = URL.resourceValues(forKeys: [.volumeURLKey], fromBookmarkData: f.bookmark)?.volume
            let current = try? url.resourceValues(forKeys: [.volumeURLKey]).volume
            guard FileManager.default.fileExists(atPath: url.path), !silent.contains(f.path),
                  !Drives.leftoverMountPoint(recorded: recorded, current: current, path: url)
            else { return (.listed(path: f.path, online: false), false) }
            var bms = bookmarks
            bms[i] = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            bookmarks = bms
            remember(bms[i], at: url.path)
            note("comics folder is back: \(url.path)")
            return (.listed(path: url.path, online: true), true)
        }
        let bm = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        bookmarks.append(bm)
        remember(bm, at: url.path)
        note("comics folder added: \(url.path)")
        return (.added, true)
    }

    /// Where each folder was the last time, beside its bookmark: one whose bookmark can't be
    /// read any more still has its name, so the server can keep its series.
    private var paths: [String: Data] {
        get { defaults.dictionary(forKey: "folderPaths") as? [String: Data] ?? [:] }
        set { defaults.set(newValue, forKey: "folderPaths") }
    }

    private func remember(_ bookmark: Data, at path: String) {
        var now = paths.filter { $0.value != bookmark && bookmarks.contains($0.value) }
        now[path] = bookmark
        if now != paths { paths = now }
    }

    private func lastPath(_ bookmark: Data) -> String? { paths.first { $0.value == bookmark }?.key }

    private func away(_ bookmark: Data) -> FoundFolder {
        guard let path = lastPath(bookmark) else { return Drives.away(bookmark) }
        return FoundFolder(path: path, key: path)
    }

    func removeFolder(path: String) {
        guard let i = folders.firstIndex(where: { $0.path == path }) else { return }
        var bms = bookmarks
        bms.remove(at: i)
        bookmarks = bms
        shares[path] = nil
        silent.remove(path); ejected.remove(path); trouble[path] = nil
        note("comics folder removed: \(path)")
        folderListChanged()
    }

    /// Serves the folder that `path` is in instead of `path`.
    func useFolderAbove(path: String) throws {
        guard let i = folders.firstIndex(where: { $0.path == path }) else { return }
        let above = URL(fileURLWithPath: path).deletingLastPathComponent()
        let key = above.resolvingSymlinksInPath().path
        var bms = bookmarks
        if folders.contains(where: { $0.found.key == key }) {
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

    /// Whether devices can find this Mac by its name on the network. Off until switched on.
    private var announced: Bool { defaults.bool(forKey: "announced") }

    func setAnnounced(_ on: Bool) {
        defaults.set(on, forKey: "announced")
        beside?.announce(on)
        changed()
    }

    /// Whether this Mac stays awake while it serves and is plugged in. Off until switched on.
    private var keepAwake: Bool { defaults.bool(forKey: "keepAwake") }

    func setKeepAwake(_ on: Bool) {
        defaults.set(on, forKey: "keepAwake")
        stayAwake()
        changed()
    }

    /// Asked with every poll: a Mac that is unplugged goes back to saving its battery.
    private func stayAwake() { beside?.keepMacAwake(keepAwake && BesideServer.onPower()) }

    /// Joining or leaving a network changes the address without a restart.
    private func checkNetworks() {
        let now = proc == nil ? networks : Self.lanNetworks(port: activePort ?? port)
        guard now != networks else { return }
        networks = now
        note("addresses: \(urls.joined(separator: " "))")
        nextReconnect = .distantPast // another network, or the first one after a sleep
        changed()
    }

    func setPort(_ p: Int) {
        guard Self.validPort(p) else { return }
        defaults.set(p, forKey: "port")
        if proc == nil, !networks.isEmpty { networks = Self.lanNetworks(port: p) }
        settingChanged()
    }

    struct PortTaken: LocalizedError {
        let port, free: Int
        var errorDescription: String? { "Another app on this Mac uses port \(port). Port \(free) is free." }
    }

    /// `setPort` for a port someone typed: one that another app has is refused, and the server
    /// goes on where it is.
    func choosePort(_ p: Int) throws {
        guard Self.validPort(p), proc == nil || p != activePort else { return }
        guard Ports.free(p) else { throw PortTaken(port: p, free: Ports.next(after: p)) }
        setPort(p)
    }

    /// Saves the free port LCS suggests and starts on it, also when the user had stopped it.
    func usePort(_ p: Int) {
        setPort(p)
        boot()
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
        if TestCopy.isOne { return note("a test copy doesn't start at login") }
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
        // One the keychain won't give can't be changed either, only taken away.
        let save: (String, String, String) -> Bool = keyBlocked
            ? { Keychain.replacePassword($0, service: $1, account: $2) } : { Keychain.setPassword($0, service: $1, account: $2) }
        guard save(k, keychainService, Keychain.comicVineAccount) else {
            note("could not \(k.isEmpty ? "remove the ComicVine key from" : "save the ComicVine key to") the keychain")
            return false
        }
        keyBlocked = false
        settingChanged()
        return true
    }

    /// What guests sign in with: it reads and changes nothing. nil when there are none.
    private(set) lazy var guestPassword: String? =
        Keychain.password(service: keychainService, account: Keychain.guestAccount).flatMap { $0.isEmpty ? nil : $0 }

    /// Empty turns it off. False if the keychain refused; nothing changes then.
    @discardableResult
    func setGuestPassword(_ s: String) -> Bool {
        guard s.isEmpty || s != password else { return false } // guests could change everything
        guard Keychain.setPassword(s, service: keychainService, account: Keychain.guestAccount) else {
            note("could not save the guest password to the keychain")
            return false
        }
        guestPassword = s.isEmpty ? nil : s
        settingChanged()
        return true
    }

    func hasComicVineKey() -> Bool { comicVineKey() != nil }

    private func comicVineKey() -> String? {
        let r = readKey(keychainService)
        let blocked = r.status != errSecSuccess && r.status != errSecItemNotFound
        if blocked != keyBlocked {
            keyBlocked = blocked
            note(blocked ? "the keychain won't give the ComicVine key (\(r.status))" : "the keychain gives the ComicVine key again")
            DispatchQueue.main.async { [weak self] in self?.changed() } // not in the middle of a start
        }
        return r.password.flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: room on the disk

    /// What can be written to the disk `url` is on. macOS makes room by itself for what
    /// matters, which counts too; not every disk says how much that is.
    nonisolated static func freeSpace(at url: URL) -> Int64? {
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        guard let now = v?.volumeAvailableCapacity.map(Int64.init) else { return v?.volumeAvailableCapacityForImportantUsage }
        return max(now, v?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    private var libraryURL: URL { support.appendingPathComponent("gutter.db") }

    /// Not on the main thread: macOS adds up what it could clear, which can take a moment.
    private func checkSpace() {
        let ask = freeSpace, dir = support, library = libraryURL
        Asking { (ask(dir), ProblemReport.size(of: library) ?? 0) }.then { [weak self] free, size in
            MainActor.assumeIsolated {
                guard let self else { return }
                let low = DiskSpace.warning(free: free, library: size, warned: self.lowSpace != nil)
                let before = self.lowSpace
                self.lowSpace = low
                guard before.map(DiskSpace.words) != low.map(DiskSpace.words) else { return }
                if (before == nil) != (low == nil) {
                    self.note(low.map { "the disk is almost full: \(DiskSpace.words($0)) free" } ?? "the disk has room again")
                }
                self.changed()
            }
        }
    }

    // MARK: starting over

    private lazy var startedOver = StartOver.hasCopies(support)

    /// Ends the server and leaves the rest to the next start of LCS (StartOver).
    func startOverNext() {
        note("starting over")
        stop(quitting: true)
        defaults.set(true, forKey: StartOver.askedKey)
    }

    // MARK: matching data

    var configURL: URL { support.appendingPathComponent("config.yaml") }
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
    /// Set once writing details into comics was turned off at the first start of an LCS that
    /// has the switch: from then on the file says what the person chose.
    private static let savingAskedKey = "savingIsTheirs"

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

    /// A report to paste into a bug report, on a page anyone can read. Secrets the app or
    /// config.yaml holds, and anything that looks like one in a URL, are blanked out; so are
    /// the person's name and where their folders are (ReportNames).
    ///
    /// `series` and `issues` come from the window, which knows them with the server down too.
    func diagnostics(series: Int? = nil, issues: Int? = nil, window: [String] = []) -> String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let facts = ProblemReport.Facts(
            chip: Self.chip, memory: ProcessInfo.processInfo.physicalMemory, free: freeSpace(support),
            series: series, issues: issues, libraryFile: ProblemReport.size(of: libraryURL), lastScan: lastScanDate)
        var lines = [
            "LCS \(version) (\(build))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
        ] + facts.lines + [
            "Copied: \(ProblemReport.stamp(Date()))",
            "State: \(state.rawValue)",
            "Problem: \(problem?.rawValue ?? "none")",
            "Detail: \(detail)",
            "Port: \(proc == nil ? port : activePort ?? port)",
            "Comics folders:",
        ]
        let names = reportNames()
        for f in folders {
            var flags = [f.online ? "online" : "offline", names.place(of: f.path)]
            if f.found.network || f.found.share != nil { flags.append("network share") }
            if !f.online, let why = why(f) { flags.append(why) }
            if let c = checks[f.path] {
                flags.append(c.writable ? "writable" : "read-only")
                flags.append(c.denied.map { "can't be read: \($0)" } ?? (c.hasComics ? "has comics" : "no comics"))
            }
            lines.append("  \(f.path) (\(flags.joined(separator: ", ")))")
        }
        lines.append(Self.tuckedAnnualsLine(tuckedAnnuals))
        if !window.isEmpty {
            lines.append("Errors in the window:")
            lines += window
        }
        lines.append("Log:")
        lines += ProblemReport.lastLines(200, of: logURL, older: oldLogURL)
        let config = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        let reading = Keychain.readSilently(service: keychainService, account: Keychain.readingAccount).password
        let secrets = [password, guestPassword, comicVineKey(), reading].compactMap { $0 } + Self.configSecrets(config)
        return names.hide(Self.redact(lines.joined(separator: "\n"), secrets: secrets))
    }

    /// "Apple M4".
    private static var chip: String? {
        var size = 0
        guard sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var name = [CChar](repeating: 0, count: size)
        return sysctlbyname("machdep.cpu.brand_string", &name, &size, nil, 0) == 0 ? String(cString: name) : nil
    }

    /// The server forgets its last scan when it restarts; the window keeps it.
    private var lastScanDate: Date? {
        if let at = PanelWords.date(lastScan) { return at }
        guard let ms = defaults.object(forKey: "flutter.mac_last_scan") as? Int, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    /// Asks no drive and no network, so a drive that hangs can't hold the report up.
    private func reportNames() -> ReportNames {
        var mounts: UnsafeMutablePointer<statfs>?
        let n = getmntinfo_r_np(&mounts, MNT_NOWAIT)
        defer { free(mounts) }
        let drives = (0..<max(0, Int(n))).compactMap { i -> String? in
            let path = withUnsafeBytes(of: mounts![i].f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return path.hasPrefix("/Volumes/") ? (path as NSString).lastPathComponent : nil
        }
        return ReportNames(
            home: NSHomeDirectory(), user: NSUserName(), fullName: NSFullUserName(),
            computer: [SCDynamicStoreCopyComputerName(nil, nil), SCDynamicStoreCopyLocalHostName(nil)].compactMap { $0 as String? },
            folders: folders.map(\.path), drives: drives)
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
        guard wantRunning else { look(); return changed() }
        // A server that answers takes them as it is, once it's known where they are.
        if proc != nil, hasAnswered { look(); changed() } else { restart() }
    }

    /// Starts a background check for every online folder not checked yet.
    private func checkFolders() {
        for f in folders where f.online && checks[f.path] == nil { check(f.path) }
    }

    private func check(_ path: String) {
        guard !checking.contains(path) else { return }
        checking.insert(path)
        let gen = checkGeneration
        let stop = StopFlag()
        checkStops[path] = stop
        // Its own thread: one that waits for a drive would hold up everybody else's work.
        Asking { ServerSupervisor.checkFolder(URL(fileURLWithPath: path), stop: stop) }
            .then { [weak self] r in MainActor.assumeIsolated { self?.checked(path, r, gen) } }
    }

    private func checked(_ path: String, _ r: FolderCheck, _ gen: Int) {
        guard gen == checkGeneration else { return }
        checking.remove(path)
        guard checkStops.removeValue(forKey: path)?.on == false else { return } // cut short: it says nothing
        checks[path] = r
        changed()
    }

    /// Set from the main thread, read by a check on another.
    final class StopFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var on: Bool { lock.lock(); defer { lock.unlock() }; return value }
        func set() { lock.lock(); value = true; lock.unlock() }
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

    nonisolated static func checkFolder(_ url: URL, stop: StopFlag = StopFlag()) -> FolderCheck {
        if let denied = refusal(url.path) {
            return FolderCheck(writable: true, hasComics: false, loose: false, denied: denied)
        }
        let readOnly = (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        return FolderCheck(writable: FileManager.default.isWritableFile(atPath: url.path) && !readOnly,
                           hasComics: folderHasComics(url, stop: stop), loose: folderIsLoose(url))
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
    nonisolated static func folderHasComics(_ url: URL, stop: StopFlag = StopFlag()) -> Bool {
        guard let e = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return false }
        for case let f as URL in e {
            if stop.on { return false }
            if comicExtensions.contains(f.pathExtension.lowercased()),
               (try? f.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { return true }
        }
        return false
    }

    /// Without its server's program LCS can't start one, make a backup or restore one.
    nonisolated static let partMissing = "A part of LCS is missing. Quit LCS and open it again. If that "
        + "doesn’t help, download LCS again: your library, settings and comics stay."

    private func settingChanged() {
        if wantRunning { restart() } else { changed() }
    }

    private func launch() {
        guard proc == nil, wantRunning else { return }
        startAfterLook = true
        silent.forEach(probe)
        look()
        guard startAfterLook else { return } // it is done
        state = .starting
        detail = "Checking your comics folders…"
        changed()
    }

    /// The rest of `launch`, once the folders have been looked at.
    private func launchLooked() {
        defer { changed() }
        guard proc == nil, wantRunning, !restoring else { return }
        suggestedPort = nil
        if problem != .crash { problem = nil }
        served = nowServed
        portHolder = nil
        startMinding()
        guard !folders.isEmpty else {
            state = .stopped; detail = "Add a comics folder to start the server."; problem = nil; return
        }
        // The helper keeps an offline folder's series only if it is told the folder's path;
        // one it isn't told about counts as removed and its series are deleted. So a folder
        // whose path isn't known holds the start, as does having nothing to serve.
        let offline = folders.filter { !$0.online }.map(\.path)
        let unknown = offline.filter { !$0.hasPrefix("/") }
        let folderURLs = folders.compactMap { $0.online ? $0.found.url : nil }
        guard unknown.isEmpty, !folderURLs.isEmpty else {
            let waiting = (unknown.isEmpty ? offline : unknown).joined(separator: ", ")
            state = .offline
            problem = .offline
            detail = "Waiting for \(waiting). Connect it, then retry."
            note("not starting: offline \(waiting)")
            return
        }
        guard oldHelpersGone() else { return }
        let p = port
        guard Ports.free(p) else { return portTaken(p) }
        guard let exe = helperURL, FileManager.default.fileExists(atPath: exe.path) else {
            state = .stopped; detail = Self.partMissing; problem = .missing
            note("not starting: \(Self.helperName) isn't in the app")
            return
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
            let files = try bookmarkFiles(folderURLs)
            // Only the keys the app owns are set; anything the status page saved stays, and so
            // does whether details are written into the comics (off without `writeback_disabled:
            // false`, which Settings has the server save). LCS up to 1.3 turned that off at every
            // start, so what the file says before the first start here was never asked about.
            let firstOff: [(String, String)] = defaults.bool(forKey: Self.savingAskedKey) ? [] : [("writeback_disabled", "true")]
            let cfg = configURL
            try Self.mergeConfig(try settingsFile(), setting: [
                ("port", "\(p)"),
                ("db_path", "\"\(support.appendingPathComponent("gutter.db").path)\""),
            ] + firstOff).write(to: cfg, options: .atomic)
            defaults.set(true, forKey: Self.savingAskedKey)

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
            moved = [:]
            try? "\(pr.processIdentifier)\n".write(to: pidURL, atomically: true, encoding: .utf8)
            unanswered = 0; hasAnswered = false; slowStart = nil
            macName = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? ""
            activePort = p
            startedAt = Date()
            networks = Self.lanNetworks(port: p)
            ReadingServer(defaults: defaults, keychainService: keychainService,
                          dir: support.appendingPathComponent("claude"))
                .follow(port: p, password: password ?? "", addresses: urls)
            scanned = 0; total = 0; tuckedAnnuals = nil
            note("helper pid \(pr.processIdentifier) on port \(p); addresses: \(urls.joined(separator: " "))")
            if !offline.isEmpty { note("serving without offline \(offline.joined(separator: ", "))") }
            state = .starting
            if problem == nil { problem = folderProblem } // a crash stays until it answers
            detail = ""
            beside?.stop()
            beside = BesideServer(port: p, password: password ?? "", folders: folderURLs.map(\.path), announce: announced)
            stayAwake()
            startPolling()
        } catch {
            releaseScope()
            detail = "Could not start: \(error.localizedDescription)"
            state = .stopped
            problem = .other
        }
    }

    /// The helper can't use our app-scoped bookmarks; plain bookmarks made while we hold
    /// access carry the grant.
    private func bookmarkFiles(_ urls: [URL]) throws -> [URL] {
        for u in urls where !scoped.contains(u) { if u.startAccessingSecurityScopedResource() { scoped.append(u) } }
        return try urls.enumerated().map { i, u in
            let f = support.appendingPathComponent("folder-\(i).bookmark")
            try u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil).write(to: f)
            return f
        }
    }

    // MARK: a port that is taken

    /// Waits for the port: `mind` starts the server once it's free.
    private func portTaken(_ p: Int) {
        state = .stopped
        problem = .port
        suggestedPort = Ports.next(after: p)
        detail = "Port \(p) is in use by another app."
        note("not starting: port \(p) in use")
        Asking { Ports.holder(of: p) }.then { [weak self] holder in
            MainActor.assumeIsolated {
                guard let self, let holder, self.problem == .port, self.proc == nil, self.port == p else { return }
                self.portHolder = holder
                self.detail = Self.taken(p, by: holder)
                self.note(self.detail)
                self.changed()
            }
        }
    }

    nonisolated static func taken(_ port: Int, by holder: Ports.Holder) -> String {
        switch holder {
        case .account(let name): "LCS already runs in \(name)’s account on this Mac, on port \(port)."
        case .lcs: "Another LCS on this Mac uses port \(port)."
        case .app(let name): "\(name) uses port \(port)."
        }
    }

    // MARK: other folders for a running server

    private var nowServed: [Served] { folders.map { Served(path: $0.path, online: $0.online) } }

    /// Has the server serve the folders as they are now. It takes a changed list as it is, so
    /// nobody's page or download is cut off. When it can't, it is started again, once for all
    /// of the changes.
    private func serveChanges() {
        let now = nowServed
        // A drive that went away: the helper may be stuck on it, and whoever reads from it too.
        let lost = served.contains { s in s.online && now.contains { !$0.online && $0.path == s.path } }
        guard !lost, let helper = proc, hasAnswered, now.contains(where: \.online),
              now.allSatisfy({ $0.path.hasPrefix("/") }) else { return restart() }
        guard telling !== helper else { return } // looks again when that is done
        var body: [String: Any] = ["offline": now.filter { !$0.online }.map(\.path)]
        do {
            body["bookmarks"] = try bookmarkFiles(folders.compactMap { $0.online ? $0.found.url : nil }).map(\.path)
        } catch { return restart() }
        let moves = moved.filter { m in now.contains { $0.online && $0.path == m.value } }
        body["moved"] = moves.map { ["from": $0.key, "to": $0.value] }
        guard var request = localRequest("library/folders", method: "PUT", timeout: patience.tell) else { return restart() }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(appKey, forHTTPHeaderField: "X-LCS-App-Key")
        telling = helper
        Task { @MainActor [weak self] in
            let answer = try? await URLSession.shared.data(for: request)
            guard let self, self.telling === helper else { return }
            self.telling = nil
            guard self.proc === helper else { return }
            let code = (answer?.1 as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 204 else {
                self.note("the server didn't take the changed folders (\(code)); starting it again")
                return self.restart()
            }
            self.served = now
            moves.keys.forEach { self.moved[$0] = nil }
            self.note("serving \(now.filter(\.online).map(\.path).joined(separator: ", "))")
            self.beside?.watch(now.filter(\.online).map(\.path))
            if self.problem != .crash { self.problem = self.folderProblem }
            self.changed()
            if self.nowServed != now { self.serveChanges() }
        }
    }

    /// What stays wrong while the server is up.
    private var folderProblem: Problem? { folders.contains { !$0.online } ? .offline : nil }

    /// No inherited GUTTER_* (auth, writeback) or LCS_*: only the app's settings apply.
    func helperEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GUTTER_") && !$0.key.hasPrefix("LCS_") }
        env["GUTTER_PASSWORD"] = password ?? ""
        if let k = comicVineKey() { env["GUTTER_COMICVINE_KEY"] = k }
        if let g = guestPassword { env["GUTTER_GUEST_PASSWORD"] = g }
        env["LCS_APP_KEY"] = appKey
        // For a start: later it is told (serveChanges).
        if !moved.isEmpty, let moves = try? JSONSerialization.data(withJSONObject: moved) {
            env["LCS_MOVED"] = String(decoding: moves, as: UTF8.self)
        }
        if !AppDelegate.underTest, let app = Reopening.app(.main, defaults) { env["LCS_REOPEN"] = app }
        env["LCS_APP"] = "1" // no settings site in the browser: this app has all of it
        return env
    }

    private func exited(_ p: Process) {
        guard p === proc else { return } // killHelper already handled it
        proc = nil
        poller?.invalidate()
        releaseScope()
        stoppedAt = Date()
        note("helper exited with status \(p.terminationStatus)")
        let why = StopReason.text(log: StopReason.tail(of: logURL, from: logStart),
                                  signal: p.terminationReason == .uncaughtSignal ? p.terminationStatus : nil)
        note("why: \(why)")
        if wantRunning, let p = activePort, StopReason.isPort(why) {
            // Someone has it whom the check can't see. Trying again and again wouldn't help.
            portAgain = Date().addingTimeInterval(patience.portRefused)
            portTaken(p)
            return changed()
        }
        failed(why)
    }

    /// The helper ended by itself, or had to be ended: starts it again, later each time.
    private func failed(_ why: String) {
        state = .stopped
        defer { changed() }
        guard wantRunning else { return }
        if Date().timeIntervalSince(startedAt) > 60 { failures = 0 }
        failures += 1
        stops += 1
        problem = .crash
        guard !gaveUp else {
            detail = "\(why) LCS tried five times and has stopped trying."
            note("not trying again: five failures in a row")
            return
        }
        let delay = Self.backoff(failures: failures) * patience.retry
        detail = "\(why) LCS tries again in \(Int(delay)) seconds."
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.launch() }
    }

    /// SIGTERM, then SIGKILL. Waits for the helper to be gone, but only for so long: one that
    /// waits for a drive can't end before the drive answers, SIGKILL or not.
    private func killHelper(quitting: Bool = false) {
        poller?.invalidate()
        defer { releaseScope() }
        if let p = proc {
            proc = nil
            p.terminationHandler = nil
            p.terminate()
            // A healthy one is gone at once.
            if Self.gone(p, within: quitting ? 3 : 1) { note("helper stopped") } else { leaving.append(p) }
        }
        leaving.removeAll { !$0.isRunning }
        guard !leaving.isEmpty else { return }
        // isRunning is still true, so Foundation hasn't reaped them and the pids should still be ours.
        if quitting {
            leaving.forEach { kill($0.processIdentifier, SIGKILL) }
            leaving.removeAll { Self.gone($0, within: 1) }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.leaving.filter(\.isRunning).forEach { kill($0.processIdentifier, SIGKILL) }
            }
        }
        if !leaving.isEmpty { note("helper is still waiting for a drive") }
    }

    /// Not waitUntilExit: it spins the run loop and channel calls could re-enter here.
    private static func gone(_ p: Process, within seconds: TimeInterval) -> Bool {
        let limit = Date().addingTimeInterval(seconds)
        while p.isRunning && Date() < limit { usleep(20_000) }
        return !p.isRunning
    }

    private var pidURL: URL { support.appendingPathComponent("helper.pid") }

    /// Whether every earlier helper has ended: the ones stopped here, and the one an LCS that
    /// crashed left behind, which ends within two seconds of it. When not, this tries again
    /// until they have.
    private func oldHelpersGone() -> Bool {
        guard oldHelperLeft() else {
            waitingSince = nil
            return true
        }
        if waitingSince == nil {
            waitingSince = Date()
            note("not starting yet: the last helper is still there")
        }
        state = .starting
        detail = Date().timeIntervalSince(waitingSince ?? Date()) < 5 ? "Waiting for the last server to finish…"
            : "Waiting for the last server to finish. A drive that isn't answering holds it up."
        if !willTryAgain {
            willTryAgain = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.willTryAgain = false
                if self?.waitingSince != nil { self?.launch() } // else it was stopped meanwhile
            }
        }
        return false
    }

    func oldHelperLeft() -> Bool {
        leaving.removeAll { !$0.isRunning }
        let old = (try? String(contentsOf: pidURL, encoding: .utf8))
            .flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return !leaving.isEmpty || old.map(isOldHelper) == true
    }

    /// A process of this name whose parent is gone.
    nonisolated static func isOrphan(_ pid: pid_t, named name: String) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_ppid == 1 else { return false }
        let comm = withUnsafeBytes(of: info.pbi_comm) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        return !comm.isEmpty && name.hasPrefix(comm) // macOS keeps the first 15 letters
    }

    private func releaseScope() {
        scoped.forEach { $0.stopAccessingSecurityScopedResource() }
        scoped = []
    }

    // MARK: drives

    /// Looks where every comics folder is. A short look is done when this returns; a drive
    /// that takes longer doesn't hold up the window, and `looked` runs when it has answered,
    /// or without it after `patience.slowDrive`.
    private func look() {
        lookID += 1
        let id = lookID
        let bms = bookmarks
        let known = Dictionary(folders.map { ($0.bookmark, $0) }, uniquingKeysWith: { a, _ in a })
        // Shown until it's known better. Whether it's there isn't said before that.
        folders = bms.map { known[$0] ?? Folder(bookmark: $0, found: away($0), online: true) }
        // One that is known not to answer, or is being ejected, is left alone.
        let asked = folders.filter { !keptAway($0.path) }.map(\.bookmark)
        for bm in asked where finding[bm] == nil || finding[bm]?.answer != nil { // an old answer may be out of date
            let find = drives.find, repair = drives.repair, last = lastPath(bm)
            finding[bm] = Asking {
                let found = find(bm)
                return found.url == nil ? last.flatMap { repair(bm, $0) } ?? found : found
            }
        }
        let waiting = asked.compactMap { finding[$0] }
        let soon = Date().addingTimeInterval(patience.look)
        if waiting.allSatisfy({ $0.wait(until: soon) != nil }) { return looked() }
        let limit = Date().addingTimeInterval(patience.slowDrive)
        Asking { waiting.forEach { $0.wait(until: limit) } }.then { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.lookID == id else { return } // a newer look has taken over
                self.looked()
            }
        }
    }

    private func keptAway(_ path: String) -> Bool {
        silent.contains(path) || ejecting.contains { Drives.inside(path, $0) }
    }

    private func looked() {
        var bms = bookmarks
        for i in folders.indices {
            let was = folders[i]
            guard !keptAway(was.path) else { folders[i].online = false; continue }
            guard let asking = finding[was.bookmark] else { continue }
            guard var found = asking.answer else {
                // The drive is there, but doesn't say anything. Asked again below.
                folders[i].online = false
                goneSilent(was.path)
                asking.then { [weak self] _ in MainActor.assumeIsolated { self?.probe(was.path) } }
                continue
            }
            finding[was.bookmark] = nil
            if found.url == nil { found = away(was.bookmark) }
            folders[i] = Folder(bookmark: found.fresh ?? was.bookmark, found: found, online: found.url != nil)
            if let fresh = found.fresh, bms.indices.contains(i), bms[i] == was.bookmark {
                bms[i] = fresh
                note("refreshed bookmark for \(found.path)")
            }
            if found.url != nil {
                ejected.remove(found.path)
                trouble[found.path] = nil
                noteMove(from: was.path, to: found.path)
                if let share = found.share?.absoluteString, shares[found.path] != share { shares[found.path] = share }
            } else {
                folders[i].found.share = shares[found.path].flatMap(URL.init(string:))
            }
        }
        if bms != bookmarks { bookmarks = bms }
        for f in folders where f.online && f.found.url != nil { remember(f.bookmark, at: f.path) }
        noteTimes()
        checkFolders()
        if startAfterLook {
            startAfterLook = false
            launchLooked()
        } else if wantRunning, nowServed != served {
            note("the comics folders changed")
            serveChanges()
            changed()
        } else {
            changed()
        }
    }

    /// Someone renamed or moved it in Finder, or renamed its drive.
    private func noteMove(from: String, to: String) {
        guard from != to, from.hasPrefix("/") else { return }
        note("comics folder \(from) is \(to) now")
        if shares[from] != nil { shares[from] = nil }
        silent.remove(from); badSince[from] = nil; lastAnswer[from] = nil
        // Moved twice before the server was told.
        moved[moved.first { $0.value == from }?.key ?? from] = to
    }

    /// The addresses of the network shares the folders are on, by folder.
    private var shares: [String: String] {
        get { defaults.dictionary(forKey: "folderShares") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "folderShares") }
    }

    /// Why a folder is offline, for the page to explain. nil: its drive isn't connected.
    private func why(_ f: Folder) -> String? {
        if silent.contains(f.path) { return "silent" }
        if let t = trouble[f.path] { return t.rawValue }
        return ejected.contains(f.path) ? "ejected" : nil
    }

    private func startMinding() {
        minder?.invalidate()
        minder = every(mindEvery) { $0.mind() }
    }

    /// When each folder was last there, for "Offline since".
    private func noteTimes(now: Bool = false) {
        times.note(folders.map { ($0.path, $0.online, $0.found.network ? lastAnswer[$0.path] : nil) },
                   at: Date(), saveSeen: now)
    }

    /// Now and then: do the shares still answer, and is a lost one back?
    private func mind() {
        guard wantRunning, !asleep else { return }
        let now = Date()
        noteTimes()
        for f in folders where silent.contains(f.path) || (f.online && f.found.network) {
            if let bad = badSince[f.path], now.timeIntervalSince(bad) >= patience.error { lost(f.path) }
            if let p = probes[f.path] {
                if now.timeIntervalSince(p.since) >= patience.silent { lost(f.path) }
            } else if silent.contains(f.path) || badSince[f.path] != nil
                        || now.timeIntervalSince(lastAnswer[f.path] ?? .distantPast) >= patience.askEvery {
                probe(f.path)
            }
        }
        for f in folders where f.online && !f.found.network && !keptAway(f.path) { seek(f.path) }
        if problem == .port, proc == nil, waitingSince == nil, !startAfterLook, now >= portAgain, Ports.free(port) {
            note("port \(port) is free")
            launch()
        }
        guard now >= nextReconnect else { return }
        nextReconnect = now.addingTimeInterval(patience.reconnect)
        for f in folders where !f.online && f.found.share != nil && !keptAway(f.path)
            && !ejected.contains(f.path) && trouble[f.path] != .login
            && now >= reconnectAfter[f.path] ?? .distantPast {
            connectShare(f.path)
        }
        // Mostly macOS says that a drive is back; this is for when it didn't.
        if folders.contains(where: { !$0.online && !connecting.contains($0.path) }) { look() }
    }

    /// Looks again when a folder isn't where it was: its bookmark says where it went.
    private func seek(_ path: String) {
        guard seeking.insert(path).inserted else { return }
        let there = drives.there
        Asking { there(path) }.then { [weak self] yes in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.seeking.remove(path)
                if !yes, self.folders.contains(where: { $0.path == path && $0.online }), !self.keptAway(path) { self.look() }
            }
        }
    }

    private func probe(_ path: String) {
        guard probes[path] == nil else { return }
        let answers = drives.answers
        let asking = Asking { answers(path) }
        probes[path] = (Date(), asking)
        asking.then { [weak self] ok in
            MainActor.assumeIsolated {
                guard let self, self.probes[path]?.asking === asking else { return }
                self.probes[path] = nil
                guard ok else {
                    if self.badSince[path] == nil { self.badSince[path] = Date() }
                    return
                }
                self.badSince[path] = nil
                self.lastAnswer[path] = Date()
                if self.silent.remove(path) != nil {
                    self.note("\(path) answers again")
                    self.look()
                } else {
                    self.seek(path)
                }
            }
        }
    }

    /// Goes on without a share that no longer answers. It stays connected: letting go of it
    /// is for the user, and it may well come back.
    private func lost(_ path: String) {
        guard !silent.contains(path), folders.contains(where: { $0.path == path && $0.online }) else { return }
        goneSilent(path)
        look()
    }

    private func goneSilent(_ path: String) {
        guard silent.insert(path).inserted else { return }
        checkStops[path]?.set()
        note("\(path) isn't answering")
    }

    /// Connects the folder's share again, because the user asked.
    func reconnect(path: String) {
        guard let f = folders.first(where: { $0.path == path }), !f.online else { return }
        ejected.remove(path)
        trouble[path] = nil
        note("reconnecting \(path)")
        if silent.contains(path) { probe(path) } else { connectShare(path) }
        changed()
    }

    /// Every folder that is offline: connects what can be connected, and looks again.
    func retry() {
        // Also one whose address isn't known: its bookmark may lead to a share.
        for f in folders where !f.online { reconnect(path: f.path) }
        if proc == nil { restart() } else { look() }
    }

    /// One at a time for each share, with the login macOS has saved.
    private func connectShare(_ path: String) {
        guard let f = folders.first(where: { $0.path == path }), !connecting.contains(path) else { return }
        let share = f.found.share
        let paths = folders.filter { !$0.online && ($0.path == path || (share != nil && $0.found.share == share)) }.map(\.path)
        connecting.formUnion(paths)
        let connect = drives.connect
        Asking { connect(share, f.bookmark) }.then { [weak self] status in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.connecting.subtract(paths)
                let trouble = Drives.trouble(status)
                for p in paths where self.trouble[p] != trouble || trouble == nil {
                    self.note(trouble == nil ? "connected \(p)" : "can't connect \(p): \(status)")
                }
                for p in paths {
                    // Without an address it may as well be a disk that isn't plugged in.
                    self.trouble[p] = share == nil ? nil : trouble
                    // Nobody knows what this one does with a computer that keeps trying.
                    self.reconnectAfter[p] = trouble == .failed ? Date().addingTimeInterval(self.patience.reconnect * 5) : nil
                }
                // Not only when it worked: someone may have connected it meanwhile.
                self.look()
            }
        }
        changed()
    }

    /// The share's address, for Finder to connect it and ask for the login itself.
    func shareURL(path: String) -> URL? { folders.first { $0.path == path }?.found.share }

    /// macOS is about to take the drive away: lets go of it before this returns, because one
    /// open comic is enough for macOS to refuse.
    private func volumeLeaving(_ vol: String) {
        guard vol != "/", !ejecting.contains(vol) else { return }
        let on = folders.filter { Drives.inside($0.path, vol) }.map(\.path)
        // Other things the helper can have open there.
        let more = matchingData.map { Drives.inside($0, vol) } == true || folders.contains { $0.online && Drives.inside(vol, $0.path) }
        for (path, stop) in checkStops where Drives.inside(path, vol) || Drives.inside(vol, path) { stop.set() }
        guard more || !on.isEmpty else { return }
        ejecting.insert(vol)
        DispatchQueue.main.asyncAfter(deadline: .now() + patience.eject) { [weak self] in self?.ejectOver(vol, gone: false) }
        guard wantRunning, more || folders.contains(where: { $0.online && on.contains($0.path) }) else { return }
        note("letting go of \(vol): it is being ejected")
        killHelper()
        if more {
            // A new helper would open it again.
            state = .starting
            detail = "Waiting for \((vol as NSString).lastPathComponent) to be ejected…"
            changed()
        } else {
            launch()
        }
    }

    /// The drive is gone, or something else kept macOS from ejecting it.
    private func ejectOver(_ vol: String, gone: Bool) {
        guard ejecting.remove(vol) != nil else { return }
        if gone { ejected.formUnion(folders.map(\.path).filter { Drives.inside($0, vol) }) }
        guard wantRunning else { return look() }
        if proc == nil, waitingSince == nil, !startAfterLook { launch() } else { look() }
    }

    private func volumeUnmounted(_ vol: String) {
        let on = folders.map(\.path).filter { Drives.inside($0, vol) }
        // A share that was fine until now was taken away by someone; a lost one is silent first.
        for path in on where Date().timeIntervalSince(lastAnswer[path] ?? .distantPast) < patience.askEvery + mindEvery * 1.2 + 2 {
            ejected.insert(path)
        }
        on.forEach { silent.remove($0); probes[$0] = nil; lastAnswer[$0] = nil; badSince[$0] = nil }
        if ejecting.contains(vol) { return ejectOver(vol, gone: true) }
        guard !on.isEmpty else { return }
        note("volume unmounted: \(vol)")
        look()
    }

    /// The volume's own path isn't compared, since a share can come back under another
    /// name (Comics-1).
    private func volumeMounted() {
        guard folders.contains(where: { !$0.online }) else { return }
        look()
    }

    /// The network needs a few seconds after a sleep, so everything is asked more than once.
    private func woke() {
        asleep = false
        unanswered = 0
        lastAnswer = [:]
        probes = probes.mapValues { (Date(), $0.asking) } // the sleep doesn't count
        badSince = [:]
        guard wantRunning else { return }
        note("the Mac woke up")
        for delay in [0.0, 5, 15, 40] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, !self.asleep, self.wantRunning else { return }
                self.lastAnswer = [:]
                self.nextReconnect = .distantPast
                self.mind()
                Task { await self.poll() }
            }
        }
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

    static func backoff(failures: Int) -> TimeInterval { min(pow(2, Double(failures)), 60) }

    static func helperArguments(config: URL, bookmarkFiles: [URL], offline: [String]) -> [String] {
        ["-config", config.path] + bookmarkFiles.flatMap { ["-bookmark", $0.path] }
            + offline.flatMap { ["-offline", $0] }
    }

    static func nextFreePort(after: Int) -> Int { Ports.next(after: after) }

    // MARK: status

    private struct ScanStatus: Decodable {
        let is_scanning: Bool
        let scanned: Int
        let total: Int
        let tucked_annuals: Int?
        let last_scan_at: String?
    }

    private func startPolling() {
        poller?.invalidate()
        poller = every(pollEvery) { s in Task { await s.poll() } }
        Task { await poll() }
    }

    private func poll() async {
        guard let mine = proc, let p = activePort, !polling, !asleep else { return }
        polling = true
        defer { polling = false }
        checkNetworks()
        stayAwake()
        guard let req = localRequest("library/refresh/status", port: p, timeout: 4) else { return }
        let answer = try? await URLSession.shared.data(for: req)
        guard proc === mine, !asleep else { return }
        guard let (data, resp) = answer else { return unansweredPoll() }
        unanswered = 0
        hasAnswered = true
        pacePolls()
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let s = try? JSONDecoder().decode(ScanStatus.self, from: data) else {
            return stillStarting((resp as? HTTPURLResponse)?.statusCode == 503 ? "preparing" : "silent")
        }
        slowStart = nil
        defer { onAnswer() }
        tuckedAnnuals = s.tucked_annuals
        let next: State = s.is_scanning ? .scanning : .running
        let recovered = problem != folderProblem
        problem = folderProblem // it answers
        guard recovered || next != state || s.scanned != scanned || s.total != total
            || s.last_scan_at != lastScan else { return }
        lastScan = s.last_scan_at
        state = next
        scanned = s.scanned
        total = s.total
        detail = s.is_scanning && s.total > 0 ? "\(s.scanned) of \(s.total) series" : ""
        changed()
    }

    /// A request to this server; nil while the helper doesn't run. Another app can take the
    /// port then, and must not be sent the password.
    func localRequest(_ path: String, method: String = "GET", timeout: TimeInterval = 5) -> URLRequest? {
        guard proc != nil, let p = activePort else { return nil }
        return localRequest(path, port: p, method: method, timeout: timeout)
    }

    private func localRequest(_ path: String, port: Int, method: String = "GET", timeout: TimeInterval) -> URLRequest? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/\(path)") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("Basic " + Data("spinrack:\(password ?? "")".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        return req
    }

    /// Looks through the folders now. False when the server didn't take it: it is off, or is
    /// already looking.
    func scanNow() async -> Bool {
        guard let req = localRequest("library/refresh", method: "POST"),
              let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
        await poll()
        return (resp as? HTTPURLResponse)?.statusCode == 202
    }

    /// A server that runs but no longer answers is as good as closed. Not one that hasn't
    /// answered yet: an update of a large library takes its time before that.
    private func unansweredPoll() {
        unanswered += 1
        if !hasAnswered { stillStarting("silent") }
        guard hasAnswered, unanswered >= patience.frozenPolls else { return pacePolls() }
        note("the server stopped answering; starting it again")
        frozeAt = Date()
        stoppedAt = Date()
        killHelper()
        failed("The server stopped answering.")
    }

    /// "Opening" for a minute: from then on the page says why, and what helps.
    private func stillStarting(_ why: String) {
        guard state == .starting, slowStart != why, Date().timeIntervalSince(startedAt) >= patience.slowStart else { return }
        slowStart = why
        note("still starting after \(Int(Date().timeIntervalSince(startedAt))) seconds (\(why))")
        changed()
    }

    /// The user has seen that the server was started again.
    func dismissFroze() {
        frozeAt = nil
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
            let vpn = flags & IFF_POINTOPOINT != 0 || carrierRange(ip)
            out.append(Network(id: id, name: vpn ? "VPN" : names[id] ?? "Other network",
                               url: "http://\(ip):\(port)", vpn: vpn))
        }
        let main = (SCDynamicStoreCopyValue(nil, "State:/Network/Global/IPv4" as CFString) as? [String: Any])?["PrimaryInterface"] as? String
        return withLastingName(usualOrder(out, known: Set(names.keys), main: main),
                               name: SCDynamicStoreCopyLocalHostName(nil) as String?, port: port)
    }

    /// 100.64.0.0/10, which Tailscale gives out. No home network has these numbers.
    nonisolated static func carrierRange(_ ip: String) -> Bool {
        let n = ip.split(separator: ".").compactMap { Int($0) }
        return n.count == 4 && n[0] == 100 && (64...127).contains(n[1])
    }

    /// Wi-Fi and Ethernet, first the one this Mac goes online with (`main`), then the networks
    /// of virtual machines and the like, then VPNs.
    nonisolated static func usualOrder(_ all: [Network], known: Set<String>, main: String? = nil) -> [Network] {
        let home = all.filter { !$0.vpn && known.contains($0.id) }
        return home.filter { $0.id == main } + home.filter { $0.id != main }
            + all.filter { !$0.vpn && !known.contains($0.id) } + all.filter(\.vpn)
    }

    /// The address by the Mac's name on the home network ("Mac-mini.local"), which stays when
    /// the router gives the Mac another number. Always last, so it is used only once someone
    /// picks it: a network can keep names from getting through, and for a SpinRack before 1.3
    /// any other address than the one it has is another server, whose downloads it removes.
    nonisolated static let lastingID = "name"
    nonisolated static func withLastingName(_ all: [Network], name: String?, port: Int) -> [Network] {
        guard let name, !name.isEmpty, all.contains(where: { !$0.vpn }) else { return all }
        return all + [Network(id: lastingID, name: "Name", url: "http://\(name).local:\(port)", vpn: false)]
    }

    /// The picked network first; the others stay in order.
    nonisolated static func useFirst(_ all: [Network], picked: String?) -> [Network] {
        all.filter { $0.id == picked } + all.filter { $0.id != picked }
    }

    /// What macOS says about its firewall and this app, as its tool prints it. Dart reads it.
    /// Empty when it says nothing.
    nonisolated static func firewallReport(_ apps: [String]) -> String {
        ([["--getglobalstate"]] + apps.map { ["--getappblocked", $0] })
            .map { says("/usr/libexec/ApplicationFirewall/socketfilterfw", $0) }.joined(separator: "\n")
    }

    /// When this Mac goes to sleep, on power and on battery. Only asks. Dart reads it.
    nonisolated static func sleepReport() -> String { says("/usr/bin/pmset", ["-g", "custom"]) }

    /// What one of macOS's own tools prints; empty when it doesn't run.
    private nonisolated static func says(_ tool: String, _ arguments: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return text
    }

    /// The programs a firewall rule can be about: the server and LCS itself.
    var firewallApps: [String] { [helperURL?.path, Bundle.main.bundlePath].compactMap { $0 } }

    // MARK: log

    /// helper.log at 5 MB becomes helper.log.1. Only called in launch() before spawning,
    /// never while a helper holds the file open.
    private func rotateLog() {
        let fm = FileManager.default
        guard let size = try? fm.attributesOfItem(atPath: logURL.path)[.size] as? Int, size > 5_000_000 else { return }
        try? fm.removeItem(at: oldLogURL)
        try? fm.moveItem(at: logURL, to: oldLogURL)
    }
    /// The server's own trimming keeps it under this name too.
    private var oldLogURL: URL { support.appendingPathComponent("helper.log.1") }

    /// helper.log gets the helper's stdout/stderr plus "[app]" lifecycle lines.
    func openLog() throws -> FileHandle {
        // O_APPEND: the helper and the app both write here; plain offsets would clobber each other.
        let fd = open(logURL.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func note(_ s: String) {
        guard let h = try? openLog() else { return }
        h.write(Data("\(ProblemReport.stamp(Date())) [app] \(s)\n".utf8))
        try? h.close()
    }
}
