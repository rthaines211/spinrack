import Darwin
import DiskArbitration
import Foundation
import NetFS

/// What a comics folder's bookmark leads to right now.
struct FoundFolder {
    /// Where it is, or for one that isn't there, where it was.
    var path: String
    /// nil: its drive is away.
    var url: URL?
    /// The path with every link followed, to tell a folder added twice.
    var key: String
    /// On a network share, which can stop answering while it is still connected.
    var network = false
    /// The share's address, to connect it again. Never with a password.
    var share: URL?
    /// A newer bookmark to keep instead.
    var fresh: Data?
}

/// Everything that touches a comics drive. A drive that went away doesn't fail: whoever
/// asks it something waits, possibly for good. So each of these runs on a thread of its
/// own (`Asking`), never on the main one. Tests put their own in place.
struct Drives {
    var find: (Data) -> FoundFolder = Drives.find
    /// When that finds nothing: the folder at the path it had, if it is really there.
    var repair: (_ bookmark: Data, _ path: String) -> FoundFolder? = Drives.repair
    var answers: (String) -> Bool = Drives.answers
    /// Connects a share: 0, or an error number. It may take minutes.
    var connect: (_ share: URL?, _ bookmark: Data) -> Int32 = Drives.connect
    /// Whether a folder is still where it was: false only when its drive says that it isn't.
    var there: (String) -> Bool = Drives.there

    /// Resolves a bookmark without a window and without connecting anything.
    static func find(_ bookmark: Data) -> FoundFolder {
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                               bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: u.path) else { return away(bookmark) }
        // Deleted, not moved: its comics go when the Trash is emptied.
        if inTrash(u.path) { return away(bookmark) }
        let recorded = URL.resourceValues(forKeys: [.volumeURLKey], fromBookmarkData: bookmark)?.volume
        let now = try? u.resourceValues(forKeys: [.volumeURLKey, .volumeIsLocalKey, .volumeURLForRemountingKey])
        // An unmounted share can leave its empty mount point behind: same path, other volume.
        if leftoverMountPoint(recorded: recorded, current: now?.volume, path: u) {
            return FoundFolder(path: u.path, key: u.path)
        }
        var found = FoundFolder(path: u.path, url: u, key: u.resolvingSymlinksInPath().path)
        found.network = now?.volumeIsLocal == false
        if found.network { found.share = now?.volumeURLForRemounting.flatMap(withoutPassword) }
        // A share that came back under another name (Comics-1) gets a fresh bookmark, so the
        // recorded volume follows it.
        let moved = recorded != nil && now?.volume != nil
            && recorded?.resolvingSymlinksInPath().path != now?.volume?.resolvingSymlinksInPath().path
        if stale || moved {
            found.fresh = try? u.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        return found
    }

    /// The folder at `path`, where it was the last time, when its bookmark no longer leads to it:
    /// the bookmark can be damaged, or the folder was put back from a copy. nil when what is
    /// there may be something else, such as the empty folder a lost drive leaves behind.
    static func repair(_ bookmark: Data, at path: String) -> FoundFolder? {
        let u = URL(fileURLWithPath: path)
        guard path.hasPrefix("/"), !inTrash(path), let entries = try? FileManager.default.contentsOfDirectory(atPath: path),
              entries.contains(where: { !$0.hasPrefix(".") }),
              let volume = try? u.resourceValues(forKeys: [.volumeURLKey]).volume else { return nil }
        let recorded = URL.resourceValues(forKeys: [.volumeURLKey], fromBookmarkData: bookmark)?.volume
        guard !leftoverMountPoint(recorded: recorded, current: volume, path: u),
              !(inside(path, "/Volumes") && volume.resolvingSymlinksInPath().path == "/"),
              let fresh = try? u.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return nil }
        var found = find(fresh)
        guard found.url != nil else { return nil }
        found.fresh = found.fresh ?? fresh
        return found
    }

    static func inTrash(_ path: String) -> Bool { path.contains("/.Trash/") || path.contains("/.Trashes/") }

    static func there(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 || ![ENOENT, ENOTDIR].contains(errno)
    }

    /// The folder as its bookmark remembers it. Asks no drive.
    static func away(_ bookmark: Data) -> FoundFolder {
        let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path ?? "a comics folder"
        return FoundFolder(path: path, key: path)
    }

    /// True when `path` sits inside the bookmark's recorded mount point but that path is
    /// now on another volume: the share is gone and only its empty directory is left.
    /// No recorded volume, or the boot volume (it can't unmount), is never a leftover.
    static func leftoverMountPoint(recorded: URL?, current: URL?, path: URL) -> Bool {
        guard let r = recorded?.resolvingSymlinksInPath().path, r != "/",
              r != current?.resolvingSymlinksInPath().path else { return false }
        return inside(path.resolvingSymlinksInPath().path, r)
    }

    /// Whether `path` is `dir` or below it.
    static func inside(_ path: String, _ dir: String) -> Bool {
        path == dir || path.hasPrefix(dir.hasSuffix("/") ? dir : dir + "/")
    }

    static func withoutPassword(_ url: URL) -> URL? {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        c.password = nil
        return c.url
    }

    /// Asks the folder's drive for a name nobody has, because the Mac remembers what it
    /// asked before. "No such file" is an answer; so is "not allowed".
    static func answers(_ path: String) -> Bool {
        var st = stat()
        if lstat(path + "/.lcs-" + UUID().uuidString, &st) == 0 { return true }
        return [ENOENT, EACCES, EPERM, ENOTDIR].contains(errno)
    }

    /// Connects with the login macOS has saved, without a window. LCS never sees it.
    static func connect(_ share: URL?, _ bookmark: Data) -> Int32 {
        guard let share else {
            // Added before LCS kept addresses: the bookmark knows its share, but not why
            // it can't be connected.
            var stale = false
            let u = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                             bookmarkDataIsStale: &stale)
            return u == nil ? EHOSTUNREACH : 0
        }
        // NetFS.h: kNAUIOptionKey = kNAUIOptionNoUI. kNetFSSoftMountKey: a share that goes away
        // gives an error in the end, instead of making everyone wait for good.
        let open = NSMutableDictionary(dictionary: ["UIOption": "NoUI"])
        let mount = NSMutableDictionary(dictionary: ["SoftMount": true])
        return NetFSMountURLSync(share as CFURL, nil, nil, nil, open as CFMutableDictionary, mount as CFMutableDictionary, nil)
    }

    /// Why a share couldn't be connected.
    enum Trouble: String { case login, unreachable, failed }

    /// nil: it is connected. `login` must not be tried again by itself: many a network
    /// drive shuts out a computer that keeps coming with a wrong password.
    static func trouble(_ status: Int32) -> Trouble? {
        switch status {
        case 0, EEXIST: return nil
        case EPERM, EACCES, EAUTH, ENEEDAUTH, -5000, -5023, -5042, -5045: return .login // the last four are AFP's
        case EHOSTUNREACH, EHOSTDOWN, ENETUNREACH, ENETDOWN, ETIMEDOUT, ECONNREFUSED, ECONNRESET, ENOTCONN, EIO, ENOENT:
            return .unreachable
        default: return .failed
        }
    }
}

/// One question to a drive, on a thread of its own.
final class Asking<Answer>: @unchecked Sendable {
    private let done = NSCondition()
    private var value: Answer?
    private var then: [(Answer) -> Void] = []

    init(_ ask: @escaping () -> Answer) {
        Thread.detachNewThread {
            let a = ask()
            self.done.lock()
            self.value = a
            let waiting = self.then
            self.then = []
            self.done.broadcast()
            self.done.unlock()
            for f in waiting { DispatchQueue.main.async { f(a) } }
        }
    }

    var answer: Answer? {
        done.lock()
        defer { done.unlock() }
        return value
    }

    /// The answer, if it comes before `limit`.
    @discardableResult
    func wait(until limit: Date) -> Answer? {
        done.lock()
        defer { done.unlock() }
        while value == nil, done.wait(until: limit) {}
        return value
    }

    /// Runs `f` on the main thread once there is an answer.
    func then(_ f: @escaping (Answer) -> Void) {
        done.lock()
        defer { done.unlock() }
        if let a = value { DispatchQueue.main.async { f(a) } } else { then.append(f) }
    }
}

/// Tells when macOS is about to take a drive away because someone ejects it, while there is
/// still time to close what is open on it.
final class EjectWatch {
    private let session: DASession
    private let leaving: (String) -> Void

    /// `leaving` gets the drive's path on the main thread, and macOS waits until it returns.
    init?(leaving: @escaping (String) -> Void) {
        guard let s = DASessionCreate(kCFAllocatorDefault) else { return nil }
        session = s
        self.leaving = leaving
        DASessionSetDispatchQueue(s, DispatchQueue.main)
        DARegisterDiskUnmountApprovalCallback(s, nil, { disk, me in
            if let me, let d = DADiskCopyDescription(disk) as? [String: Any],
               let at = d[kDADiskDescriptionVolumePathKey as String] as? URL {
                Unmanaged<EjectWatch>.fromOpaque(me).takeUnretainedValue().leaving(at.path)
            }
            return nil // LCS never stands in the way
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit { DASessionSetDispatchQueue(session, nil) }
}
