import Flutter
import UIKit
import UniformTypeIdentifiers

/// The Files picker for comics, on the `files` channel (Dart side:
/// `lib/services/comic_files.dart`).
///
/// `pickComics {folder, extensions}` shows the picker for files, or for a
/// folder, and answers `{files: [{name, folder, size}], unread: [String]}`, or
/// nil on cancel. The files stay where they are: `fetchComic {index, name}`
/// copies one into the app's temp directory and answers its path; Dart deletes
/// the copy after importing it. `stopComics` ends a listing or a fetch, and
/// `closeComics` must follow every pick that wasn't cancelled. Errors carry a
/// `ComicFiles.Failure` as the code.
///
/// `openedComics {extensions}` answers like a pick, with the comics opened with
/// the app from somewhere else or dropped on it (`OpenedComics`), or nil when there are none.
final class ComicPicker: NSObject, UIDocumentPickerDelegate {
  private var pending: FlutterResult?
  private var extensions: Set<String> = []
  private var files: ComicFiles?
  private let queue = DispatchQueue(label: "app.comic_reader.comics", qos: .userInitiated)

  /// Whether [call] was one of this picker's.
  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) -> Bool {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "pickComics":
      extensions = Set(args?["extensions"] as? [String] ?? [])
      pick(folder: args?["folder"] as? Bool ?? false, result)
    case "openedComics":
      let opened = OpenedComics.shared.take()
      guard !opened.isEmpty else {
        result(nil)
        return true
      }
      extensions = Set(args?["extensions"] as? [String] ?? [])
      list(opened, result)
    case "fetchComic":
      guard let files, let index = args?["index"] as? Int, let name = args?["name"] as? String
      else {
        result(comicError(ComicFiles.Failure.read))
        return true
      }
      let to = FileManager.default.temporaryDirectory
        .appendingPathComponent((name as NSString).lastPathComponent)
      work(result) {
        try files.fetch(index, to: to)
        return to.path
      }
    case "stopComics":
      files?.stop()
      result(nil)
    case "closeComics":
      let done = files
      files = nil
      queue.async {
        done?.close()
        // Copies made for the app; the import has its own.
        done?.items.map(\.url).filter(OpenedComics.isCopy).forEach {
          try? FileManager.default.removeItem(at: $0)
        }
      }
      result(nil)
    default:
      return false
    }
    return true
  }

  private func pick(folder: Bool, _ result: @escaping FlutterResult) {
    guard pending == nil else {
      result(FlutterError(code: "busy", message: "A file picker is already open", details: nil))
      return
    }
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    guard var top = window?.rootViewController else {
      result(FlutterError(code: "no_view", message: "No view controller to present from", details: nil))
      return
    }
    while let presented = top.presentedViewController {
      top = presented
    }
    // .cbz, .cbr, .cb7 and .cbt have no system type: Info.plist imports them, and
    // whatever each extension resolves to on this device (ours, another
    // app's, or a dynamic type) is what the files are tagged with. Plain
    // .rar, .7z and .tar stay unpickable.
    let types: [UTType] = folder
      ? [.folder]
      : extensions.sorted().compactMap { UTType(filenameExtension: $0) }
    // Not `asCopy`: see `ComicFiles`.
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types)
    picker.allowsMultipleSelection = !folder
    picker.delegate = self
    pending = result
    // The default presentation is a sheet on iPhone and iPad: no popover
    // anchor needed.
    top.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pending else { return }
    pending = nil
    list(urls, result)
  }

  /// Makes [urls] the comics `fetchComic` counts from, and answers with them.
  private func list(_ urls: [URL], _ result: @escaping FlutterResult) {
    let picked = ComicFiles()
    files?.close()
    files = picked
    let extensions = self.extensions
    work(result) {
      try picked.list(urls, extensions: extensions)
      return [
        "files": picked.items.map { item -> [String: Any] in
          var file: [String: Any] = ["name": item.name, "folder": item.folder]
          if let size = item.size { file["size"] = size }
          return file
        },
        "unread": picked.unread,
      ] as [String: Any]
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }

  /// Runs [body] off the main thread and answers with what it returns. A
  /// download goes on for the short while iOS allows after the app is left.
  private func work(_ result: @escaping FlutterResult, _ body: @escaping () throws -> Any) {
    var task = UIBackgroundTaskIdentifier.invalid
    let end = {
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
    task = UIApplication.shared.beginBackgroundTask(withName: "Comics from Files", expirationHandler: end)
    queue.async {
      let answer: Any
      do { answer = try body() } catch { answer = comicError(error) }
      DispatchQueue.main.async {
        result(answer)
        end()
      }
    }
  }
}

private func comicError(_ error: Error) -> FlutterError {
  let failure = (error as? ComicFiles.Failure) ?? .read
  return FlutterError(code: failure.rawValue, message: "\(error)", details: nil)
}
