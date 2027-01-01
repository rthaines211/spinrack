import AppKit
import ImageIO
import SwiftUI

/// What the menu bar panel shows and does. While the panel is open it asks the server every
/// few seconds; closed, only now and then, so that "Last read" and the shelf are right as it
/// opens, also after the server has stopped.
@MainActor
final class MenuPanelModel: ObservableObject {
    enum Tab: CaseIterable { case shop, devices, folders }

    /// A place in the window (`MacMenus` in lib/widgets/mac_menus.dart).
    enum Place: Equatable {
        case server, settings, about, inbox, series(String)
        /// Nothing opens: the window follows a scan that was started here.
        case scan

        var name: String {
            switch self {
            case .server: return "server"
            case .settings: return "settings"
            case .about: return "about"
            case .inbox: return "inbox"
            case .series: return "series"
            case .scan: return "scan"
            }
        }
    }

    static let askEvery: TimeInterval = 4, askEveryClosed: TimeInterval = 120
    /// How long a code with the password stays up after Show Code, as in the window.
    static let showCodeFor: TimeInterval = 120

    @Published private(set) var status = PanelStatus()
    @Published private(set) var facts: NowFacts?
    @Published private(set) var scan: ScanFacts?
    @Published private(set) var covers: [String: NSImage] = [:]
    @Published private(set) var update: String?
    @Published private(set) var palette: ShopPalette
    /// Turns over with every answer, so "Up for" and "Reading" follow the clock.
    @Published private(set) var now = Date()
    @Published private(set) var codeShown = false
    /// What lets the scanning device in, for the code that shows: a key made for it.
    @Published private var access: String?
    @Published private(set) var codeFailed = false
    @Published private(set) var scanAsked = false
    /// The height of the screen it opens on.
    @Published var room: CGFloat = 800
    @Published var tab = Tab.shop { didSet { if tab != oldValue { hideCode() } } }
    /// Set by `StatusMenu`: closes the panel, and opens the window on a place.
    var close: () -> Void = {}
    var openWindow: (Place?) -> Void = { _ in }

    private let supervisor: ServerSupervisor
    private let defaults: UserDefaults
    private var timer: Timer?
    private var codeTimer: Timer?
    private var codeRound = 0
    private var open = false
    private var asking = false
    private var askedCovers: Set<String> = []
    private var known: Set<String>?

    init(supervisor: ServerSupervisor, defaults: UserDefaults = .standard) {
        self.supervisor = supervisor
        self.defaults = defaults
        palette = Self.palette(defaults)
        status = PanelStatus(supervisor.status())
        schedule()
    }

    private static func palette(_ defaults: UserDefaults) -> ShopPalette {
        ShopPalette(defaults: defaults, firm: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    }

    // MARK: what it shows

    var devices: [PanelDevice] {
        PanelWords.devices(facts, own: defaults.string(forKey: "flutter.device_id"), now: now, serving: status.isUp)
    }

    var uptime: String {
        PanelWords.uptime(status.state, since: supervisor.startedAt, stopped: supervisor.stoppedAt, now: now)
    }

    var password: String { supervisor.status()["password"] as? String ?? "" }

    /// Settings → General and the scan code's choice in the window.
    var passwordInCode: Bool {
        !password.isEmpty && (defaults.object(forKey: "flutter.mac_code_has_password") as? Bool ?? true)
    }

    /// The scan code's text; nil while it is hidden or there is nothing to connect to.
    var code: String? {
        guard status.isUp, let url = status.urls.first else { return nil }
        guard passwordInCode else { return url }
        guard codeShown, let access else { return nil }
        return PanelWords.code(url: url, password: access, name: status.macName)
    }

    /// The server forgets its last scan when it restarts; the window keeps it.
    var lastScan: Date? {
        if let at = PanelWords.date(scan?.last_scan_at) { return at }
        guard let ms = defaults.object(forKey: "flutter.mac_last_scan") as? Int, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    // MARK: what it does

    func run(_ action: PanelAction) {
        switch action {
        case .start: supervisor.restart() // also clears the failure count
        case .retry: supervisor.retry()
        case .stop: stop()
        case .usePort(let p):
            supervisor.usePort(p)
            tab = .devices // the code there has the new address
        case .addFolder: addFolder()
        case .openServer: go(.server)
        case .showLogs:
            close()
            NSWorkspace.shared.open(supervisor.logURL)
        }
    }

    /// Asks first while someone reads, as the window does.
    private func stop() {
        if let question = PanelWords.stopQuestion(devices) {
            close()
            let alert = NSAlert()
            alert.messageText = "Stop the server?"
            alert.informativeText = question
            alert.addButton(withTitle: "Stop")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        supervisor.stop()
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func addFolder() {
        close()
        NSApp.activate(ignoringOtherApps: true) // else the folder panel opens behind other apps
        ServerChannel.chooseFolders { [supervisor] urls in
            ServerChannel.addAndSay(urls, to: supervisor)
        }
    }

    func scanNow() {
        guard status.state == .running, !scanAsked else { return }
        scanAsked = true
        Task {
            if await supervisor.scanNow() { openWindow(.scan) }
            scanAsked = false
            await ask()
        }
    }

    func go(_ place: Place?) {
        close()
        openWindow(place)
    }

    func checkForUpdates() {
        close()
        Updater.shared.check()
    }

    func quit() {
        close()
        // After this click: the quit question runs its own loop.
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    func showCode() {
        codeShown = true
        codeTimer?.invalidate()
        codeTimer = Timer.scheduledTimer(withTimeInterval: Self.showCodeFor, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideCode() }
        }
        access = nil
        codeFailed = false
        codeRound += 1
        let round = codeRound
        Task {
            let made = await makeAccess()
            guard codeShown, codeRound == round else { return } // hidden, or asked again
            access = made
            codeFailed = made == nil
        }
    }

    private func makeAccess() async -> String? {
        guard let req = supervisor.localRequest("devices/keys", method: "POST", timeout: 10),
              let (data, resp) = try? await URLSession.shared.data(for: req) else { return nil }
        return Self.access(data, status: (resp as? HTTPURLResponse)?.statusCode ?? 0, password: password)
    }

    /// The key in the answer of `POST /devices/keys`; the password with a server that has no
    /// keys; nil when it went wrong.
    nonisolated static func access(_ data: Data, status: Int, password: String) -> String? {
        struct Made: Decodable { let key: String }
        if status == 404 || status == 405 { return password }
        guard (200..<300).contains(status) else { return nil }
        return (try? JSONDecoder().decode(Made.self, from: data))?.key
    }

    func hideCode() {
        codeTimer?.invalidate()
        codeTimer = nil
        if codeShown { codeShown = false }
        access = nil
        codeFailed = false
    }

    // MARK: keeping up

    func opened() {
        open = true
        palette = Self.palette(defaults) // Settings may have changed it
        now = Date()
        schedule()
        Task { await ask() }
    }

    func closed() {
        open = false
        hideCode()
        tab = .shop
        schedule()
    }

    /// The supervisor or the updater changed.
    func refresh() {
        let before = status
        status = PanelStatus(supervisor.status())
        update = Updater.shared.available
        now = Date()
        if !status.isUp { hideCode() }
        // Up, or done scanning: what the server knows is new.
        if status.isUp, !before.isUp || (before.state == .scanning && status.state == .running) {
            Task { await ask() }
        }
    }

    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: open ? Self.askEvery : Self.askEveryClosed, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.ask() }
            }
        }
        timer?.tolerance = open ? 0 : Self.askEveryClosed / 5
    }

    func ask() async {
        now = Date()
        guard status.isUp, !asking,
              let library = supervisor.localRequest("now"),
              let scans = supervisor.localRequest("library/refresh/status") else { return }
        asking = true
        defer { asking = false }
        async let a: NowFacts? = Self.get(library)
        async let b: ScanFacts? = Self.get(scans)
        // What is shown stays when an answer doesn't come: the next try is seconds away.
        if let a = await a { apply(a) }
        if let b = await b, b != scan { scan = b }
        now = Date()
        await loadCovers()
    }

    private func apply(_ new: NowFacts) {
        if new != facts { facts = new }
        // The code has done its work once a device it hadn't seen is in.
        let ids = Set(devices.map(\.id))
        if let known, !ids.isSubset(of: known) { hideCode() }
        known = (known ?? []).union(ids)
    }

    nonisolated private static func get<T: Decodable>(_ req: URLRequest) async -> T? {
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: covers

    static func cover(comic id: String) -> String { "comics/\(id)/cover" }
    static func cover(series id: String) -> String { "library/\(id)/cover" }

    /// Each cover once while LCS runs. A changed one is seen at the next launch.
    private func loadCovers() async {
        var paths = (facts?.just_in ?? []).map { Self.cover(series: $0.id) }
        paths += devices.compactMap { $0.comicID.map(Self.cover(comic:)) }.prefix(4)
        for path in paths where covers[path] == nil && !askedCovers.contains(path) {
            guard let req = supervisor.localRequest(path, timeout: 20) else { return }
            askedCovers.insert(path)
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200, let small = Self.small(data) else {
                askedCovers.remove(path) // the next round tries again
                continue
            }
            covers[path] = small
        }
    }

    /// Covers come up to 1200 wide; the panel shows them 46 points wide.
    nonisolated static func small(_ data: Data, height: Int = 240) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: height,
              ] as [CFString: Any] as CFDictionary) else { return nil }
        return NSImage(cgImage: img, size: NSSize(width: img.width / 2, height: img.height / 2))
    }
}
