import Flutter
import WidgetKit

/// The app's side of the Home and Lock Screen widgets (channel
/// `app.comic_reader/widgets`, `lib/services/widgets/`). Dart writes what they
/// show into the app group's folder; the widgets (ios/SpinRackWidgets) read it.
///
/// Dart → native: `folder` (the shared folder's path, nil when this build has no
/// app group), `reload` (iOS draws the widgets again), `start` (Dart is
/// listening now; returns the tap that opened the app, or nil).
/// Native → Dart: `open` (the address behind the widget that was tapped, or
/// `spinrack://continue` from `ContinueReading.swift`).
final class WidgetBridge {
  static let shared = WidgetBridge()

  private var channel: FlutterMethodChannel?
  private var dartListening = false
  private var waiting: String?

  private init() {}

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "app.comic_reader/widgets", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "folder":
        let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? ""
        result(FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.path)
      case "reload":
        WidgetCenter.shared.reloadAllTimelines()
        result(nil)
      case "start":
        self?.dartListening = true
        result(self?.waiting)
        self?.waiting = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// From the scene delegate. Only the widgets use this scheme, and it isn't
  /// registered, so nothing outside the app can send one.
  func open(_ contexts: Set<UIOpenURLContext>) {
    for url in contexts.map(\.url) where url.scheme == "spinrack" {
      open(url.absoluteString)
    }
  }

  /// On the main thread, like everything on a channel.
  func open(_ address: String) {
    if dartListening {
      channel?.invokeMethod("open", arguments: address)
    } else {
      waiting = address
    }
  }
}
