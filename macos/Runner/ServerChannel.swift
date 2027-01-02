import AppKit
import UniformTypeIdentifiers
import CoreImage
import FlutterMacOS
import ServiceManagement

/// The `app.spinrack/server` channel: Dart calls into `ServerSupervisor`,
/// every supervisor change is pushed back as `status`, and the menu bar panel's
/// buttons as `open`.
@MainActor
final class ServerChannel {
    private let channel: FlutterMethodChannel
    private let supervisor: ServerSupervisor
    /// Dart has asked once. Before that nobody listens: Flutter doesn't run until the window
    /// has been shown, so a place asked for from the menu bar waits in `held`.
    private var listening = false
    private var held: [String: String]?
    private let unpacker = ComicUnpacker()

    init(messenger: FlutterBinaryMessenger, supervisor: ServerSupervisor) {
        channel = FlutterMethodChannel(name: "app.spinrack/server", binaryMessenger: messenger)
        self.supervisor = supervisor
        let push = { [weak self] in
            guard let self, self.listening else { return }
            self.channel.invokeMethod("status", arguments: self.status())
        }
        supervisor.observe(push)
        Updater.shared.observe(push)
        channel.setMethodCallHandler { [weak self] call, result in
            // Flutter delivers platform-channel calls on the main thread.
            MainActor.assumeIsolated { self?.handle(call, result) }
        }
    }

    private func status() -> [String: Any] {
        supervisor.status().merging(["update": Updater.shared.available.map { $0 as Any } ?? NSNull()]) { a, _ in a }
    }

    /// Opens a place in the window, for the menu bar panel.
    func open(_ place: MenuPanelModel.Place) {
        var args = ["place": place.name]
        if case .series(let id) = place { args["id"] = id }
        ask(args)
    }

    /// Opens a comic file in the reader. Dart asks for its pages with `unpackComic`.
    func openComic(_ path: String) { ask(["place": "comic", "id": path]) }

    private func ask(_ args: [String: String]) {
        guard listening else { return held = args }
        channel.invokeMethod("open", arguments: args)
    }

    private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "status":
            listening = true
            result(status())
            if let args = held {
                held = nil
                channel.invokeMethod("open", arguments: args)
            }
        case "start": supervisor.boot(); result(nil)
        case "stop": supervisor.stop(); result(nil)
        case "restart": supervisor.restart(); result(nil)
        case "retry": supervisor.retry(); result(nil)
        case "reconnect":
            if let path = args["path"] as? String { supervisor.reconnect(path: path) }
            result(nil)
        case "connectInFinder":
            if let path = args["path"] as? String { Self.connectInFinder(path, supervisor: supervisor) }
            result(nil)
        case "dismissFroze": supervisor.dismissFroze(); result(nil)
        case "addFolder": Self.chooseFolders { [weak self] in self?.add($0, result) }
        case "addFolders":
            add((args["paths"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }, result)
        case "takeDrops": takesDrops = args["on"] as? Bool ?? false; result(nil)
        case "takePictures": takesPictures = args["on"] as? Bool ?? false; result(nil)
        case "chooseFile": Self.pickFile(args["for"] as? String ?? "", result)
        case "showNetwork": Self.showNetwork(result)
        case "removeFolder":
            if let path = args["path"] as? String { supervisor.removeFolder(path: path) }
            result(nil)
        case "setPort":
            do {
                if let port = args["port"] as? Int { try supervisor.choosePort(port) }
                result(nil)
            } catch {
                result(FlutterError(code: "port", message: error.localizedDescription, details: nil))
            }
        case "setPassword":
            result(supervisor.setPassword(args["password"] as? String ?? "")
                ? nil
                : FlutterError(code: "keychain", message: "could not save the password", details: nil))
        case "suggestPassword": result(Keychain.newPassword())
        case "useNetwork":
            if let id = args["id"] as? String { supervisor.useNetwork(id) }
            result(nil)
        case "setAnnounced":
            supervisor.setAnnounced(args["on"] as? Bool ?? false)
            result(nil)
        case "setGuestPassword":
            result(supervisor.setGuestPassword(args["password"] as? String ?? "")
                ? nil
                : FlutterError(code: "keychain", message: "could not save the guest password", details: nil))
        case "backUp": answer(result, "backUp") { try await $0.backUpWithPanel() }
        case "restoreBackup":
            let keep = args["keepPlaces"] as? Bool ?? true
            answer(result, "restoreBackup") { try await $0.restoreWithPanel(keepPlaces: keep) }
        case "useFolderAbove":
            do {
                try supervisor.useFolderAbove(path: args["path"] as? String ?? "")
                result(nil)
            } catch {
                result(FlutterError(code: "addFolder", message: error.localizedDescription, details: nil))
            }
        case "firewall":
            let apps = supervisor.firewallApps
            Task.detached {
                let report = ServerSupervisor.firewallReport(apps)
                await MainActor.run { result(report) }
            }
        case "sleepSettings":
            Task.detached {
                let report = ServerSupervisor.sleepReport()
                await MainActor.run { result(report) }
            }
        case "replacePassword":
            result(supervisor.replacePassword()
                ? nil
                : FlutterError(code: "keychain", message: "could not replace the password", details: nil))
        case "forgetSettingsAside": supervisor.forgetSettingsAside(); result(nil)
        case "openSettings":
            Self.openSettings(args["pane"] as? String ?? "")
            result(nil)
        case "setLaunchAtLogin":
            do {
                try supervisor.setLaunchAtLogin(args["on"] as? Bool ?? false)
                result(nil)
            } catch {
                result(FlutterError(code: "setLaunchAtLogin", message: error.localizedDescription, details: nil))
            }
        case "chooseMatchingData": pickMatchingData(result)
        case "chooseComic": pickComic(result)
        case "chooseCopiesFolder": pickCopiesFolder(result)
        case "unpackComic":
            unpacker.unpack(supervisor.helperURL, path: args["path"] as? String ?? "", into: args["dir"] as? String ?? "") {
                [channel] in channel.invokeMethod("unpacked", arguments: ["done": $0, "total": $1])
            } done: {
                switch $0 {
                case .success(let details): result(details)
                case .failure(let e): result(FlutterError(code: "unpackComic", message: e.errorDescription, details: nil))
                }
            }
        case "stopUnpacking": unpacker.stop(); result(nil)
        case "setKeepAwake": supervisor.setKeepAwake(args["on"] as? Bool ?? false); result(nil)
        case "setKeepDockIcon": supervisor.setKeepDockIcon(args["on"] as? Bool ?? false); result(nil)
        case "setNotify":
            let key = switch args["about"] as? String {
            case "newComics": Notifier.newComicsKey
            case "newDevices": Notifier.newDevicesKey
            default: Notifier.problemsKey
            }
            supervisor.setNotify(key, args["on"] as? Bool ?? true)
            result(nil)
        case "clearMatchingData":
            do { try supervisor.setMatchingData(nil); result(nil) } catch { result(Self.matchingError(error)) }
        case "copyDiagnostics":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(
                supervisor.diagnostics(series: args["series"] as? Int, issues: args["issues"] as? Int,
                                       window: args["window"] as? [String] ?? []),
                forType: .string)
            result(nil)
        case "showLogs": NSWorkspace.shared.open(supervisor.logURL); result(nil)
        case "qrCode":
            guard let png = Self.qrPNG(args["text"] as? String ?? "") else {
                return result(FlutterError(code: "qrCode", message: "Could not make a QR code", details: nil))
            }
            result(FlutterStandardTypedData(bytes: png))
        case "revealInFinder":
            Self.reveal(args["paths"] as? [String] ?? [])
            result(nil)
        case "setComicVineKey":
            // A FlutterError makes first run show "Couldn't save the key".
            result(supervisor.setComicVineKey(args["key"] as? String ?? "")
                ? nil
                : FlutterError(code: "keychain", message: "could not save the ComicVine key", details: nil))
        case "hasComicVineKey": result(supervisor.hasComicVineKey())
        case "readingServer": result(ReadingServer.standard.status())
        case "setReadingServer":
            let ok = ReadingServer.standard.save(url: args["url"] as? String ?? "",
                                                 password: args["password"] as? String ?? "",
                                                 issuesRead: args["issuesRead"] as? Int ?? 0,
                                                 own: args["own"] as? Bool ?? false)
            result(ok ? nil : FlutterError(code: "keychain", message: "could not save the comic server", details: nil))
        case "removeReadingServer":
            result(ReadingServer.standard.remove()
                ? nil
                : FlutterError(code: "keychain", message: "could not remove the comic server", details: nil))
        case "setQueuesAllowed":
            result(ReadingServer.standard.setQueuesAllowed(args["on"] as? Bool ?? false)
                ? nil
                : FlutterError(code: "switch", message: "could not change the queues switch", details: nil))
        case "setMatchesAllowed":
            result(ReadingServer.standard.setMatchesAllowed(args["on"] as? Bool ?? false)
                ? nil
                : FlutterError(code: "switch", message: "could not change the matches switch", details: nil))
        case "setPagesAllowed":
            result(ReadingServer.standard.setPagesAllowed(args["on"] as? Bool ?? false)
                ? nil
                : FlutterError(code: "switch", message: "could not change the pages switch", details: nil))
        case "connectClaude": connectClaude(result)
        case "tryClaude":
            guard let lcs = Bundle.main.executableURL else { return result(nil) }
            DispatchQueue.global(qos: .userInitiated).async {
                let got = ClaudeTry.ask(lcs)
                DispatchQueue.main.async { result(got.map { ["ok": $0.ok, "text": $0.text] as [String: Any] }) }
            }
        case "checkForUpdates": Updater.shared.check(); result(nil)
        case "cancelFilePanel": FilePanel.cancel(); result(nil)
        case "startOver":
            supervisor.startOverNext()
            result(nil)
            DispatchQueue.main.async { Self.reopen() }
        case "showStartOverCopies":
            NSWorkspace.shared.open(supervisor.support.appendingPathComponent(StartOver.copies))
            result(nil)
        case "updates": result(Updater.shared.settings)
        case "setUpdatesAutomatic": Updater.shared.setAutomatic(args["on"] as? Bool ?? true); result(nil)
        case "share":
            share(args["url"] as? String ?? "", from: args["rect"] as? [Double] ?? [])
            result(nil)
        case "airDrop": result(Self.airDrop(args["link"] as? String ?? ""))
        case "showWindow": (NSApp.delegate as? AppDelegate)?.showMainWindow(); result(nil)
        case "closeWindow": NSApp.mainWindow?.performClose(nil); result(nil)
        case "quit":
            result(nil)
            // After the answer: the quit question runs its own loop.
            DispatchQueue.main.async { NSApp.terminate(nil) }
        case "openUrl":
            if let s = args["url"] as? String, let u = URL(string: s), ["https", "mailto"].contains(u.scheme) {
                NSWorkspace.shared.open(u)
            }
            result(nil)
        default: result(FlutterMethodNotImplemented)
        }
    }

    /// Runs `work` and answers with what it says, or with a FlutterError that says why not.
    private func answer(_ result: @escaping FlutterResult, _ code: String,
                        _ work: @escaping @MainActor (ServerSupervisor) async throws -> String?) {
        Task { @MainActor [supervisor] in
            do { result(try await work(supervisor)) } catch {
                result(FlutterError(code: code, message: error.localizedDescription, details: nil))
            }
        }
    }

    /// Writes the extension file and has Claude open it (its install window). The answer
    /// comes from the open's completion. A FlutterError carries the reason.
    private func connectClaude(_ result: @escaping FlutterResult) {
        func fail(_ code: String, _ message: String) { result(FlutterError(code: code, message: message, details: nil)) }
        // Claude keeps one extension of this name: a test copy's would replace the real one.
        if TestCopy.isOne { return fail("extension", TestCopy.Refused().localizedDescription) }
        guard ClaudeExtension.claudeApp != nil else { return fail("noClaude", "Claude isn't installed.") }
        let app = Bundle.main.bundleURL
        guard !ClaudeExtension.mustMove(app) else { return fail("moveLCS", "Move LCS to your Applications folder first.") }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        do {
            let file = try ClaudeExtension.write(app: app, version: version, to: ReadingServer.standard.dir)
            try ClaudeExtension.open(file) { error in
                if let error { return fail("extension", error.localizedDescription) }
                ReadingServer.standard.connected(app: app)
                result(nil)
            }
        } catch ClaudeExtension.Failure.noClaude {
            fail("noClaude", "Claude isn't installed.")
        } catch {
            fail("extension", "Couldn't make the Claude extension file.")
        }
    }

    /// One of macOS's own settings pages. An address macOS doesn't know opens the page above
    /// it, or System Settings.
    private static func openSettings(_ pane: String) {
        switch pane {
        case "login": SMAppService.openSystemSettingsLoginItems()
        case "folders": open("com.apple.preference.security?Privacy_FilesAndFolders")
        case "storage": open("com.apple.settings.Storage")
        case "firewall": open("com.apple.Network-Settings.extension?Firewall")
        case "notifications":
            open("com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")
        // One page with two names: Energy on a Mac without a battery.
        default: break
        }
        func open(_ page: String) {
            if let u = URL(string: "x-apple.systempreferences:\(page)") { NSWorkspace.shared.open(u) }
        }
    }

    /// Quits, and opens LCS again once it is gone: the next one mustn't meet this one's
    /// files and settings.
    private static func reopen() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open "$2""#,
                       "sh", "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath]
        try? p.run() // or the user opens it: what was asked for waits
        NSApp.terminate(nil)
    }

    /// Error correction M, scaled ×10 with nearest sampling so the modules stay sharp.
    static func qrPNG(_ text: String) -> Data? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        f.setValue("M", forKey: "inputCorrectionLevel")
        guard let img = f.outputImage?.samplingNearest()
            .transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        return NSBitmapImageRep(ciImage: img).representation(using: .png, properties: [:])
    }

    /// Selects the files in Finder, all of them at once. Asks for them off the main thread:
    /// on a drive that is gone that waits.
    static func reveal(_ paths: [String]) {
        // Finder can't point at a hidden folder (.lcs-originals), but it can open it.
        if let first = paths.first, first.hasSuffix("/.lcs-originals") {
            NSWorkspace.shared.open(URL(fileURLWithPath: first))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let targets = finderTargets(paths) { FileManager.default.fileExists(atPath: $0) }
            guard !targets.isEmpty else { return }
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting(targets) }
        }
    }

    /// The ones that are there; when none is, the folder the first was in.
    nonisolated static func finderTargets(_ paths: [String], exists: (String) -> Bool) -> [URL] {
        let there = paths.filter(exists).map { URL(fileURLWithPath: $0) }
        if !there.isEmpty { return there }
        return paths.prefix(1).map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
    }

    /// Finder connects the share and asks for the login; it can keep it for the next time.
    static func connectInFinder(_ path: String, supervisor: ServerSupervisor) {
        if let share = supervisor.shareURL(path: path) { NSWorkspace.shared.open(share) }
    }

    /// Adds folders from outside the window: the menu bar, Finder. Says so, once for all of
    /// them, when one was here already or couldn't be added, or nothing would seem to happen.
    static func addAndSay(_ urls: [URL], to supervisor: ServerSupervisor) {
        guard !urls.isEmpty else { return }
        BroadFolder.ask(urls) { urls in
            let picked = supervisor.addFolders(urls)
            guard let (title, text) = say(picked) else { return }
            let offline = picked.listed.filter { !$0.online }.map(\.path)
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            if !offline.isEmpty { alert.addButton(withTitle: "Reconnect") }
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn { offline.forEach(supervisor.reconnect) }
        }
    }

    /// What isn't as someone who picked folders expects. The window has the same words
    /// (addComicsFolder in mac_actions.dart).
    static func say(_ p: ServerSupervisor.Picked) -> (title: String, text: String)? {
        let offline = p.listed.filter { !$0.online }.map(\.path)
        var parts: [String] = []
        if !p.refused.isEmpty { parts.append(p.refused.map { "\($0.name): \($0.why)" }.joined(separator: "\n")) }
        if !p.refused.isEmpty, !p.added.isEmpty {
            parts.append(p.added.count == 1 ? "The other folder was added." : "The other \(p.added.count) folders were added.")
        }
        if !p.listed.isEmpty {
            parts.append((p.refused.isEmpty ? "" : "Already in LCS:\n") + p.listed.map(\.path).joined(separator: "\n"))
        }
        if !offline.isEmpty { parts.append(offline.count == 1 ? "Its drive is offline." : "\(offline.count) of them are offline.") }
        let title: String
        switch (p.refused.count, p.listed.count) {
        case (0, 0): return nil
        case (0, 1): title = "This folder is already in LCS"
        case (0, _): title = "These folders are already in LCS"
        case (1, _): title = "One folder couldn’t be added"
        default: title = "\(p.refused.count) folders couldn’t be added"
        }
        return (title, parts.joined(separator: "\n\n"))
    }

    /// Adds `urls`, picked or dropped. Null when there are none, else the new status, with the
    /// folders that were here already as `listed`, and in `refused` what to say when some
    /// couldn't be added.
    private func add(_ urls: [URL], _ result: @escaping FlutterResult) {
        BroadFolder.ask(urls) { [weak self] urls in
            guard let self, !urls.isEmpty else { return result(nil) }
            let picked = self.supervisor.addFolders(urls)
            result(self.status().merging([
                "added": picked.added.count,
                "listed": picked.listed.map { ["path": $0.path, "online": $0.online] as [String: Any] },
                "refused": picked.refused.isEmpty ? NSNull()
                    : Self.say(picked).map { ["title": $0.title, "text": $0.text] as Any } ?? NSNull(),
            ]) { a, _ in a })
        }
    }

    /// Whether the page in front takes folders from Finder, and pictures for its covers.
    private var takesDrops = false, takesPictures = false

    /// The view that catches folders dropped on `view`; Dart's `FolderDrop` hears of them.
    func catchDrops(over view: NSView) {
        page = view
        let drop = FolderDrop(frame: view.bounds)
        drop.takes = { [weak self] in self?.takesDrops ?? false }
        drop.dragging = { [weak self] in self?.channel.invokeMethod("dragging", arguments: $0) }
        drop.dropped = { [weak self] urls in
            Asking { FolderDrop.sort(urls) }.then { found in
                MainActor.assumeIsolated {
                    self?.channel.invokeMethod("dropped", arguments: ["folders": found.folders, "files": found.files])
                }
            }
        }
        drop.takesPicture = { [weak self] in self?.takesPictures ?? false }
        drop.pictureOver = { [weak self] at, answer in
            self?.channel.invokeMethod("pictureOver", arguments: at.map { ["x": Double($0.x), "y": Double($0.y)] }) { said in
                MainActor.assumeIsolated { answer(said as? Bool ?? false) }
            }
        }
        drop.pictureDropped = { [weak self] at, picture in
            var args: [String: Any] = ["x": Double(at.x), "y": Double(at.y)]
            switch picture {
            case .file(let url): args["path"] = url.path
            case .data(let data): args["bytes"] = FlutterStandardTypedData(bytes: data)
            }
            self?.channel.invokeMethod("pictureDropped", arguments: args)
        }
        view.addSubview(drop)
    }

    /// Flutter's view.
    private weak var page: NSView?

    /// The Mac's share menu with a web address in it, under the button that `rect` (left,
    /// top, width, height, from the page's top left) is the place of.
    private func share(_ address: String, from rect: [Double]) {
        guard let page, let url = URL(string: address), url.scheme == "https" else { return }
        NSSharingServicePicker(items: [url])
            .show(relativeTo: Self.place(rect, in: page.bounds, flipped: page.isFlipped), of: page,
                  preferredEdge: page.isFlipped ? .maxY : .minY)
    }

    /// AirDrop's own window with LCS's link in it. The link carries a key: it goes nowhere
    /// else, so not into the share menu, where Mail and Notes would keep it.
    private static func airDrop(_ link: String) -> Bool {
        guard let url = connectLink(link), let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: [url]) else { return false }
        service.perform(withItems: [url])
        return true
    }

    /// Only the link that connects a device (`serverCodeText` in lib/config/server_url.dart).
    nonisolated static func connectLink(_ link: String) -> URL? {
        guard let url = URL(string: link), url.scheme == "lcs", url.host == "connect" else { return nil }
        return url
    }

    /// Dart counts from the top, a view that isn't flipped from the bottom.
    nonisolated static func place(_ r: [Double], in bounds: NSRect, flipped: Bool) -> NSRect {
        guard r.count == 4 else { return NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1) }
        return NSRect(x: r[0], y: flipped ? r[1] : bounds.height - r[1] - r[3], width: r[2], height: r[3])
    }

    /// Finder's Network window, which lists NASes and other computers. It is an app of its own
    /// inside Finder. Answers false when this macOS has none: then Finder comes to the front.
    private static func showNetwork(_ result: @escaping FlutterResult) {
        let network = "/System/Library/CoreServices/Finder.app/Contents/Applications/Network.app"
        let found = FileManager.default.fileExists(atPath: network)
        NSWorkspace.shared.open(URL(fileURLWithPath: found ? network : NSHomeDirectory()))
        result(found)
    }

    private func pickMatchingData(_ result: @escaping FlutterResult) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose the matching data file: the Grand Comics Database's, or a copy of ComicVine's (localcv.db)."
        FilePanel.show(panel) { [supervisor] chosen in
            do {
                try Self.useMatchingData(chosen ? panel.url : nil, supervisor: supervisor)
                result(nil)
            } catch {
                result(Self.matchingError(error))
            }
        }
    }

    /// Any file, not only comics: the server says what's wrong with the others.
    private func pickComic(_ result: @escaping FlutterResult) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose the comic, or the folder, that isn't in your library."
        FilePanel.show(panel) { result($0 ? panel.url?.path : nil) }
    }

    /// Where the nightly copies go too.
    private func pickCopiesFolder(_ result: @escaping FlutterResult) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose a folder on another disk, or in iCloud Drive, for the nightly copies."
        FilePanel.show(panel) { result($0 ? panel.url?.path : nil) }
    }

    /// A picture for a cover, another app's library, or a reading list. What is in the file is
    /// looked at later: a name says little.
    private static func pickFile(_ what: String, _ result: @escaping FlutterResult) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        switch what {
        case "cover":
            panel.allowedContentTypes = [.image]
            panel.message = "Choose a picture for the cover."
        case "places":
            panel.canChooseDirectories = true
            panel.message = "Choose the comics folder you use in YACReader, or ComicRack's ComicDb.xml or backup."
        default:
            panel.message = "Choose a ComicRack reading list (a file that ends in .cbl)."
        }
        FilePanel.show(panel) { result($0 ? panel.url?.path : nil) }
    }

    private static func matchingError(_ e: Error) -> FlutterError {
        FlutterError(code: "matchingData", message: e.localizedDescription, details: nil)
    }

    struct NotADatabase: LocalizedError {
        var errorDescription: String? { "That file isn't a matching data file." }
    }

    /// nil = cancelled: nothing changes. The server only logs a file it can't use and
    /// leaves matching off, so anything that isn't a database is refused here.
    static func useMatchingData(_ url: URL?, supervisor: ServerSupervisor) throws {
        guard let url else { return }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard try file.read(upToCount: 16) == Data("SQLite format 3\0".utf8) else { throw NotADatabase() }
        try supervisor.setMatchingData(url)
    }

    /// The folder panel, shared with the menu bar panel. `done` gets [] when cancelled.
    static func chooseFolders(_ done: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose the folders your comics are in."
        FilePanel.show(panel) { done($0 ? panel.urls : []) }
    }
}
