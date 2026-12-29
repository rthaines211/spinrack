import FileProvider
import Foundation

/// The comics of one pick in the Files picker, read where they are.
///
/// A picked file can live in Dropbox, Google Drive, OneDrive or iCloud Drive
/// and not be on the device yet. Reading it through `NSFileCoordinator` is what
/// makes its app download it, so each comic is fetched when its turn comes:
/// the import can count them, stop, and never hold two copies of a whole pick.
/// (The picker's own `asCopy` downloads everything first, with no progress.)
///
/// Foundation only, so `tools/check_comic_files.sh` can try it on a Mac.
/// `list` and `fetch` block: call them off the main thread.
final class ComicFiles {
  struct Item {
    let url: URL
    let name: String
    /// The folders it was found in, from the picked one down ("Comics/Saga");
    /// empty for a file picked by itself.
    let folder: String
    /// In bytes, when its provider says.
    let size: Int?
  }

  enum Failure: String, Error {
    /// `stop` was called.
    case stopped
    /// The cloud can't be reached.
    case network
    /// Its app is signed out.
    case signIn
    /// No room on the device.
    case space
    /// Anything else: the file is gone, or its app gave an error.
    case read
  }

  private(set) var items: [Item] = []
  /// Folders inside a picked one that couldn't be opened.
  private(set) var unread: [String] = []

  /// Picked folders, whose access stays open until `close`.
  private var folders: [URL] = []
  private let lock = NSLock()
  private var coordinator: NSFileCoordinator?
  private var stopped = false

  /// Finds the comics in what was picked: each file as it is, and every file
  /// with one of [extensions] in a folder and the folders inside it.
  func list(_ picked: [URL], extensions: Set<String>) throws {
    for url in picked {
      let access = url.startAccessingSecurityScopedResource()
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
        if access { folders.append(url) }
        try walk(url, folder: url.lastPathComponent, extensions: extensions)
      } else {
        items.append(Item(url: url, name: url.lastPathComponent, folder: "", size: size(of: url)))
        if access { url.stopAccessingSecurityScopedResource() }
      }
    }
  }

  private func walk(_ dir: URL, folder: String, extensions: Set<String>) throws {
    let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey]
    var found: [URL] = []
    do {
      // Coordinated, so a cloud folder is listed by its app first.
      try coordinate(dir) {
        found = try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: keys)
      }
    } catch Failure.stopped {
      throw Failure.stopped
    } catch {
      unread.append(folder)
      return
    }
    // As Files shows them: "Saga 2" before "Saga 10".
    found.sort {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    }
    for url in found {
      let name = url.lastPathComponent
      if name.hasPrefix(".") || name == "__MACOSX" { continue }
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
        try walk(url, folder: "\(folder)/\(name)", extensions: extensions)
      } else if extensions.contains(url.pathExtension.lowercased()) {
        items.append(Item(url: url, name: name, folder: folder, size: size(of: url)))
      }
    }
  }

  private func size(of url: URL) -> Int? {
    (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
  }

  /// Copies comic [index] to [destination], after its app has downloaded it.
  func fetch(_ index: Int, to destination: URL) throws {
    guard items.indices.contains(index) else { throw Failure.read }
    let url = items[index].url
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let files = FileManager.default
    try coordinate(url) {
      try? files.removeItem(at: destination)
      try files.copyItem(at: $0, to: destination)
    }
  }

  /// Ends the fetch that is running, and every one after it.
  func stop() {
    lock.lock()
    stopped = true
    let running = coordinator
    lock.unlock()
    running?.cancel()
  }

  /// Gives back the access to the picked folders.
  func close() {
    folders.forEach { $0.stopAccessingSecurityScopedResource() }
    folders = []
  }

  private func coordinate(_ url: URL, _ read: (URL) throws -> Void) throws {
    let mine = NSFileCoordinator()
    lock.lock()
    let ended = stopped
    if !ended { coordinator = mine }
    lock.unlock()
    if ended { throw Failure.stopped }
    defer {
      lock.lock()
      coordinator = nil
      lock.unlock()
    }
    var coordination: NSError?
    var reading: Error?
    var ran = false
    mine.coordinate(readingItemAt: url, options: [], error: &coordination) {
      ran = true
      do { try read($0) } catch { reading = error }
    }
    if let error = (coordination as Error?) ?? reading { throw failure(error) }
    // Cancelled without an error, or never handed over.
    if !ran { throw isStopped ? Failure.stopped : Failure.read }
  }

  private var isStopped: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }

  /// What went wrong, looking through the errors underneath: a cloud's app
  /// often wraps its own in a general one.
  private func failure(_ error: Error) -> Failure {
    if isStopped { return .stopped }
    var next: NSError? = error as NSError
    while let e = next {
      switch (e.domain, e.code) {
      case (NSFileProviderErrorDomain, NSFileProviderError.Code.serverUnreachable.rawValue),
        (NSURLErrorDomain, _):
        return .network
      case (NSFileProviderErrorDomain, NSFileProviderError.Code.notAuthenticated.rawValue):
        return .signIn
      case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)):
        return .space
      default:
        next = e.userInfo[NSUnderlyingErrorKey] as? NSError
      }
    }
    return .read
  }
}
