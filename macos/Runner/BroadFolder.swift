import AppKit

/// A home folder or a whole disk as a comics folder: LCS would go through everything in it at
/// each scan, and macOS asks about one folder after another. Usually someone means a folder in it.
enum BroadFolder: Equatable {
    case home, homes, disk(String), system

    /// nil: a folder like any other. `diskName` is the name of the disk when `path` is its top;
    /// nil for the top of a network share, which is often just the comics.
    init?(_ path: String, home: String, diskName: String?) {
        let p = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        switch p {
        case home: self = .home
        case "/Users": self = .homes
        case "/Volumes", "/System", "/Library", "/Applications", "/private", "/System/Volumes", "/System/Volumes/Data": self = .system
        case "/": self = .disk(diskName ?? "this Mac")
        default:
            guard let diskName else { return nil }
            self = .disk(diskName)
        }
    }

    var title: String {
        switch self {
        case .home: "Add your whole home folder?"
        case .homes: "Add the home folders of everyone on this Mac?"
        case .disk(let name): "Add all of “\(name)”?"
        case .system: "Add a folder of macOS itself?"
        }
    }

    static func text(suggesting comics: String?) -> String {
        "LCS would look through everything in it each time it scans. That takes long, and files that aren’t comics can end up in your library. "
            + (comics.map { "The folder “\($0)” in it looks like the one you mean." }
                ?? "A folder with only your comics works best, such as one named Comics.")
    }

    /// The folder in it that looks like the comics: named Comics, else with "comic" in its name.
    static func comics(among names: [String]) -> String? {
        let named = names.filter { !$0.hasPrefix(".") && $0.localizedCaseInsensitiveContains("comic") }.sorted()
        return named.first { $0.lowercased() == "comics" } ?? named.first
    }
}

extension BroadFolder {
    /// What is wrong with adding `url`, and the comics folder in it. nil also when its disk
    /// doesn't say so at once: this is only advice.
    static func look(_ url: URL) -> (folder: BroadFolder, comics: URL?)? {
        Asking { () -> (folder: BroadFolder, comics: URL?)? in
            let v = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeIsLocalKey, .volumeNameKey])
            let top = v?.volumeIsLocal == true && v?.volume?.standardizedFileURL.path == url.standardizedFileURL.path
            guard let folder = BroadFolder(url.standardizedFileURL.path, home: NSHomeDirectory(),
                                           diskName: top ? v?.volumeName ?? url.lastPathComponent : nil) else { return nil }
            let inside = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            let folders = inside.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            let name = comics(among: folders.map(\.lastPathComponent))
            return (folder, folders.first { $0.lastPathComponent == name })
        }.wait(until: Date().addingTimeInterval(2)) ?? nil
    }

    /// Asks about each such folder in `urls`. `done` gets the ones to add, with what was chosen
    /// instead.
    @MainActor
    static func ask(_ urls: [URL], done: @escaping @MainActor ([URL]) -> Void) {
        var keep: [URL] = [], another = false
        for url in urls {
            guard let (folder, comics) = look(url) else { keep.append(url); continue }
            let alert = NSAlert()
            alert.messageText = folder.title
            alert.informativeText = text(suggesting: comics?.lastPathComponent)
            if let comics { alert.addButton(withTitle: "Use “\(comics.lastPathComponent)”") }
            alert.addButton(withTitle: "Choose Another…")
            alert.addButton(withTitle: "Use It Anyway")
            NSApp.activate(ignoringOtherApps: true)
            var answer = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if comics == nil { answer += 1 }
            switch answer {
            case 0: keep.append(comics ?? url)
            case 1: another = true
            default: keep.append(url)
            }
        }
        guard another else { return done(keep) }
        ServerChannel.chooseFolders { more in ask(more) { done(keep + $0) } }
    }
}
