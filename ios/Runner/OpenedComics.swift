import Flutter
import UIKit

/// Comics opened with the app from Files, Mail, a browser or a share sheet
/// (channel `app.comic_reader/opened`, `lib/services/opened_comics.dart`). They
/// wait here until Dart asks `ComicPicker` for them, and are then imported like
/// picked ones.
///
/// Dart → native: `start` (Dart is listening now; returns whether any wait).
/// Native → Dart: `opened` (there are new ones).
final class OpenedComics {
  static let shared = OpenedComics()

  private var channel: FlutterMethodChannel?
  private var dartListening = false
  private var waiting: [URL] = []
  private var last: (urls: Set<URL>, at: Date)?

  private init() {}

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "app.comic_reader/opened", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "start" else {
        result(FlutterMethodNotImplemented)
        return
      }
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
    waiting += files.sorted {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
    }
    if dartListening { channel?.invokeMethod("opened", arguments: nil) }
  }

  func take() -> [URL] {
    defer { waiting = [] }
    return waiting
  }

  /// Whether [url] is a copy iOS made in Documents/Inbox (from Mail, say), and
  /// not somebody's own file, which must never be deleted.
  static func isCopy(_ url: URL) -> Bool {
    guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    else { return false }
    let inbox = documents.appendingPathComponent("Inbox", isDirectory: true)
    return url.resolvingSymlinksInPath().deletingLastPathComponent().path
      == inbox.resolvingSymlinksInPath().path
  }
}
