import Flutter
import UIKit
import UniformTypeIdentifiers

/// Comics opened with the app from Files, Mail or a share sheet, and comics
/// dropped on the Library (channel `app.comic_reader/opened`,
/// `lib/services/opened_comics.dart`). They wait here until Dart asks
/// `ComicPicker` for them, and are then imported like picked ones.
///
/// Dart → native: `start {extensions}` (Dart is listening now; returns whether
/// any wait). Native → Dart: `opened` (there are new ones) and `canDrop` (a
/// drag came over the app; Dart answers whether the Library shows).
final class OpenedComics: NSObject, UIDropInteractionDelegate {
  static let shared = OpenedComics()

  private var channel: FlutterMethodChannel?
  private var dartListening = false
  private var waiting: [URL] = []
  private var last: (urls: Set<URL>, at: Date)?
  private var types: [UTType] = []
  private var canDrop = false

  private override init() { super.init() }

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "app.comic_reader/opened", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "start" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      let extensions = args?["extensions"] as? [String] ?? []
      if !self.dartListening { self.takeDrops(extensions) }
      self.dartListening = true
      result(!self.waiting.isEmpty)
    }
  }

  /// From the scene delegate.
  func open(_ contexts: Set<UIOpenURLContext>) {
    let files = Set(contexts.map(\.url).filter(\.isFileURL))
    guard !files.isEmpty else { return }
    // iOS 26 can hand over one tap twice, as with the widgets.
    if let last, last.urls == files, Date().timeIntervalSince(last.at) < 2 { return }
    last = (files, Date())
    add(files.sorted {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    })
  }

  private func add(_ files: [URL]) {
    guard !files.isEmpty else { return }
    waiting += files
    if dartListening { channel?.invokeMethod("opened", arguments: nil) }
  }

  func take() -> [URL] {
    defer { waiting = [] }
    return waiting
  }

  // MARK: Copies

  /// Dropped comics, each in a folder of its own: two can have one name.
  private static let dropped = FileManager.default.temporaryDirectory
    .appendingPathComponent("Dropped", isDirectory: true)

  /// Whether [url] is a copy made for the app, by iOS in Documents/Inbox (from
  /// Mail, say) or by a drop, and not somebody's own file, which must never be
  /// deleted.
  static func isCopy(_ url: URL) -> Bool {
    guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    else { return false }
    let inbox = documents.appendingPathComponent("Inbox", isDirectory: true)
    let folder = url.resolvingSymlinksInPath().deletingLastPathComponent()
    return folder.path == inbox.resolvingSymlinksInPath().path
      || folder.deletingLastPathComponent().path == dropped.resolvingSymlinksInPath().path
  }

  // MARK: Drops

  /// Lets comics be dropped on the app. What isn't imported from an earlier
  /// drop, because the app was closed, goes.
  private func takeDrops(_ extensions: [String]) {
    try? FileManager.default.removeItem(at: Self.dropped)
    types = extensions.compactMap { UTType(filenameExtension: $0) }
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    window?.rootViewController?.view.addInteraction(UIDropInteraction(delegate: self))
  }

  func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
    session.hasItemsConforming(toTypeIdentifiers: types.map(\.identifier))
  }

  func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
    canDrop = false
    channel?.invokeMethod("canDrop", arguments: nil) { [weak self] answer in
      self?.canDrop = answer as? Bool ?? false
    }
  }

  func dropInteraction(
    _ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession
  ) -> UIDropProposal {
    UIDropProposal(operation: canDrop ? .copy : .cancel)
  }

  /// Copies every comic first, because a drop's files are only lent for a
  /// moment. iOS shows how far it is, with a Cancel, when that takes a while.
  func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
    var copies = [URL?](repeating: nil, count: session.items.count)
    let group = DispatchGroup()
    for (i, item) in session.items.enumerated() {
      let provider = item.itemProvider
      guard let type = provider.registeredTypeIdentifiers.first(where: { id in
        guard let type = UTType(id) else { return false }
        return types.contains { type.conforms(to: $0) }
      }) else { continue }
      let named = provider.suggestedName ?? "Comic"
      group.enter()
      _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
        // The file is gone once this returns. One that didn't arrive keeps its
        // place, with no file behind it, so the import names it.
        let cancelled = (error as NSError?)?.code == NSUserCancelledError
        let copy = cancelled ? nil : Self.keep(url, named: named)
        DispatchQueue.main.async {
          copies[i] = copy
          group.leave()
        }
      }
    }
    group.notify(queue: .main) { self.add(copies.compactMap { $0 }) }
  }

  private static func keep(_ file: URL?, named: String) -> URL {
    let files = FileManager.default
    let folder = dropped.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let copy = folder.appendingPathComponent(file?.lastPathComponent ?? named)
    guard let file else { return copy }
    try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    do { try files.moveItem(at: file, to: copy) } catch { try? files.copyItem(at: file, to: copy) }
    return copy
  }
}
