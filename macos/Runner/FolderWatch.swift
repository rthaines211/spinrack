import CoreServices
import Foundation

/// Has macOS tell when something in the comics folders changes, so that the server can look
/// at once. It tells of every change on this Mac's own disks; on a network drive only of
/// what this Mac puts there itself.
///
/// Everything here runs on the watch's own queue: opening a stream asks the drive, and one
/// that went away can keep its caller waiting. A stream doesn't keep a drive from being
/// ejected, as long as it isn't told to watch the root itself (kFSEventStreamCreateFlagWatchRoot).
///
/// Call `stop` before letting go of it: macOS holds a plain pointer to it until then.
final class FolderWatch: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.spinrack.folder-watch", qos: .utility)
    private let folders: [String]
    private let changed: @Sendable () -> Void
    private var stream: FSEventStreamRef? // only on `queue`

    /// `changed` is called on the watch's queue, at most every two seconds.
    init(_ folders: [String], changed: @escaping @Sendable () -> Void) {
        self.folders = folders
        self.changed = changed
        queue.async { self.open() }
    }

    func stop() {
        queue.async {
            guard let s = self.stream else { return }
            self.stream = nil
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
        }
    }

    private func open() {
        // macOS gives paths with every link followed: /private/tmp/…
        watched = folders
        for folder in folders {
            guard let real = realpath(folder, nil) else { continue }
            watched.append(String(cString: real))
            free(real)
        }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let me = Unmanaged<FolderWatch>.fromOpaque(info).takeUnretainedValue()
            let paths = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            if (0..<min(count, paths.count)).contains(where: { FolderWatch.matters(paths[$0], Int(flags[$0]), in: me.watched) }) {
                me.changed()
            }
        }
        guard let s = FSEventStreamCreate(nil, callback, &context, folders as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents))
        else { return }
        FSEventStreamSetDispatchQueue(s, queue)
        guard FSEventStreamStart(s) else {
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            return
        }
        stream = s
    }

    private var watched: [String] = [] // only on `queue`

    /// Whether a change can be about a comic. Not the hidden files Finder and network drives
    /// write all the time, nor a file that was only looked at, tagged or colored.
    static func matters(_ path: String, _ flags: Int, in folders: [String]) -> Bool {
        // macOS lost count and says to look at everything.
        if flags & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount) != 0 {
            return flags & kFSEventStreamEventFlagMustScanSubDirs != 0
        }
        let real = kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved
            | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemModified
        guard flags & real != 0 else { return false }
        // A library can itself be in a hidden folder, so only what is below it counts.
        let root = folders.filter { Drives.inside(path, $0) }.max { $0.count < $1.count }
        let below = root.map { path.dropFirst($0.count) } ?? Substring((path as NSString).lastPathComponent)
        let names = below.split(separator: "/")
        return !names.dropLast().contains { $0.hasPrefix(".") }
            && names.last.map { !$0.hasPrefix(".") || $0 == ".lcsignore" } ?? true
    }
}
