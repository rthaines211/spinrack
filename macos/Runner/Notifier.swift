import AppKit
import UserNotifications

/// LCS's notifications: a problem nobody sees while the window is closed, new comics, and a
/// device that connects for the first time.
/// macOS asks whether LCS may show them the first time there is something to say.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let problemsKey = "notifyProblems", newComicsKey = "notifyNewComics",
        newDevicesKey = "notifyNewDevices"
    private static let devicesKey = "knownDevices", askDevicesEvery: TimeInterval = 25
    private static let toldKey = "toldProblems", arrivalsKey = "arrivals", comicsID = "new-comics"

    /// All are on until someone turns them off.
    nonisolated static func isOn(_ key: String, _ defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    private let supervisor: ServerSupervisor
    private let defaults: UserDefaults
    private let center = UNUserNotificationCenter.current()
    private let openWindow: (MenuPanelModel.Place) -> Void
    private var problems: ProblemNotices
    private var arrivals: ArrivalNotices {
        didSet { if arrivals != oldValue { defaults.set(try? JSONEncoder().encode(arrivals), forKey: Self.arrivalsKey) } }
    }
    private var lookAgain: Timer?
    private var askLater: Timer?
    private var asking = false
    private var lastScan: String?
    private var devices: DeviceNotices
    private var askedDevices = Date.distantPast

    init(supervisor: ServerSupervisor, defaults: UserDefaults = .standard,
         openWindow: @escaping (MenuPanelModel.Place) -> Void) {
        self.supervisor = supervisor
        self.defaults = defaults
        self.openWindow = openWindow
        problems = ProblemNotices(told: Set(defaults.stringArray(forKey: Self.toldKey) ?? []))
        arrivals = defaults.data(forKey: Self.arrivalsKey)
            .flatMap { try? JSONDecoder().decode(ArrivalNotices.self, from: $0) } ?? ArrivalNotices()
        devices = DeviceNotices(known: defaults.stringArray(forKey: Self.devicesKey).map(Set.init))
        super.init()
        center.delegate = self
        supervisor.onAnswer = { [weak self] in self?.lookForDevices() }
        supervisor.observe { [weak self] in self?.changed() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.problems.woke(); self?.changed() } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.askPermission() } }
        askPermission()
        changed()
    }

    /// Whether macOS shows them, for Settings.
    private func askPermission() {
        center.getNotificationSettings { [weak self] s in
            let denied = s.authorizationStatus == .denied
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.supervisor.notificationsDenied = denied } }
        }
    }

    private func changed() {
        lookAtProblems()
        lookForComics()
    }

    // MARK: problems

    private func lookAtProblems() {
        lookAgain?.invalidate()
        lookAgain = nil
        let (tell, over, next) = problems.look(supervisor.noticeFacts, now: Date())
        defaults.set(problems.told.sorted(), forKey: Self.toldKey)
        if !over.isEmpty { center.removeDeliveredNotifications(withIdentifiers: over) }
        // One that is told while the switch is off isn't told again when it's turned on.
        if Self.isOn(Self.problemsKey, defaults) {
            for n in tell { post(n.key, title: n.title, body: n.body, place: .server) }
        }
        if let next {
            lookAgain = Timer.scheduledTimer(withTimeInterval: max(1, next.timeIntervalSinceNow), repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.lookAtProblems() }
            }
            lookAgain?.tolerance = 10
        }
    }

    // MARK: new comics

    private func lookForComics() {
        guard Self.isOn(Self.newComicsKey, defaults) else {
            // Turned on again, only what comes after that is news.
            askLater?.invalidate()
            arrivals = ArrivalNotices()
            lastScan = nil
            return
        }
        guard supervisor.state == .running, let scan = supervisor.lastScan, scan != lastScan else { return }
        lastScan = scan
        if arrivals.seen == nil { return ask() } // where to begin
        askLater?.invalidate()
        askLater = Timer.scheduledTimer(withTimeInterval: max(1, arrivals.due(now: Date()).timeIntervalSinceNow), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.ask() }
        }
        askLater?.tolerance = 10
    }

    private func ask() {
        guard !asking else { return }
        asking = true
        Task {
            defer { asking = false }
            // Read, or thrown away: what it said isn't news any more.
            if arrivals.told != nil {
                let there = await center.deliveredNotifications().contains { $0.request.identifier == Self.comicsID }
                if !there { arrivals.caughtUp() }
            }
            let query = arrivals.seen.map { "?since=\($0)" } ?? ""
            guard let request = supervisor.localRequest("library/arrived\(query)"),
                  let (data, answer) = try? await URLSession.shared.data(for: request),
                  (answer as? HTTPURLResponse)?.statusCode == 200,
                  let new = try? JSONDecoder().decode(Arrived.self, from: data) else {
                lastScan = nil // after the next look at the server
                return
            }
            // Someone who is looking at the window sees them come in.
            if arrivals.seen == nil || (NSApp.isActive && supervisor.isWatched) { return arrivals.caughtUp(to: new.latest) }
            guard arrivals.tells(new, now: Date()) else { return }
            let covers = await self.covers(of: new)
            post(Self.comicsID, title: new.title, body: new.body, place: new.series_count == 1 ? .series(new.series[0].id) : .server,
                 picture: covers.isEmpty ? nil : Self.picture(covers))
        }
    }

    private func covers(of new: Arrived) async -> [NSImage] {
        var out: [NSImage] = []
        for s in new.series.prefix(3) {
            guard let request = supervisor.localRequest(MenuPanelModel.cover(comic: s.comic_id), timeout: 20),
                  let (data, answer) = try? await URLSession.shared.data(for: request),
                  (answer as? HTTPURLResponse)?.statusCode == 200,
                  let small = MenuPanelModel.small(data, height: 480) else { continue }
            out.append(small)
        }
        return out
    }

    /// The covers side by side, whole, as one picture: a notification has room for one.
    static func picture(_ covers: [NSImage]) -> Data? {
        let height: CGFloat = 480, gap: CGFloat = 16
        let widths = covers.map { $0.size.height > 0 ? ($0.size.width / $0.size.height * height).rounded() : 0 }
        let width = widths.reduce(0, +) + gap * CGFloat(covers.count - 1)
        guard width > 0, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(width), pixelsHigh: Int(height), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        var x: CGFloat = 0
        for (cover, w) in zip(covers, widths) {
            cover.draw(in: NSRect(x: x, y: 0, width: w, height: height))
            x += w + gap
        }
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: new devices

    /// After the supervisor's own look at the server, so that nothing wakes the Mac for it.
    private func lookForDevices() {
        guard Self.isOn(Self.newDevicesKey, defaults) else {
            // Turned on again, only what comes after that is news.
            if devices.known != nil {
                devices = DeviceNotices()
                defaults.removeObject(forKey: Self.devicesKey)
            }
            return
        }
        guard Date().timeIntervalSince(askedDevices) >= Self.askDevicesEvery,
              let request = supervisor.localRequest("devices/seen") else { return }
        askedDevices = Date()
        Task {
            guard let (data, answer) = try? await URLSession.shared.data(for: request),
                  (answer as? HTTPURLResponse)?.statusCode == 200,
                  let seen = try? JSONDecoder().decode(SeenDevices.self, from: data),
                  Self.isOn(Self.newDevicesKey, defaults) else { return }
            let before = devices.known
            let new = devices.new(seen.readers(own: defaults.string(forKey: "flutter.device_id")),
                                  watched: NSApp.isActive && supervisor.isWatched)
            if devices.known != before { defaults.set((devices.known ?? []).sorted(), forKey: Self.devicesKey) }
            for d in new { post("device:\(d.id)", title: "A new device connected", body: DeviceNotices.body(d.name), place: .server) }
        }
    }

    // MARK: telling

    private func post(_ id: String, title: String, body: String, place: MenuPanelModel.Place, picture: Data? = nil) {
        let note = UNMutableNotificationContent()
        note.title = title
        note.body = body
        note.userInfo = ["place": place.name]
        if case .series(let series) = place { note.userInfo["id"] = series }
        if let picture {
            // macOS takes the file away.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("new-comics-\(UUID().uuidString).png")
            if (try? picture.write(to: file)) != nil, let a = try? UNNotificationAttachment(identifier: "covers", url: file) {
                note.attachments = [a]
            }
        }
        let request = UNNotificationRequest(identifier: id, content: note, trigger: nil)
        // Asks only the first time. No sound: none of this is urgent.
        center.requestAuthorization(options: [.alert]) { [weak self, center] allowed, _ in
            if allowed { center.add(request) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.askPermission() } }
        }
    }

    /// LCS is in front: the page says it too, so it only goes on the list.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let id = info["id"] as? String
        DispatchQueue.main.async { MainActor.assumeIsolated { self.openWindow(id.map { .series($0) } ?? .server) } }
        done()
    }
}
