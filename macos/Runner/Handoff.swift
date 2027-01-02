import FlutterMacOS
import Foundation

/// The comic open in LCS's window, offered to the person's other devices (Dart:
/// `lib/services/handoff.dart`). macOS carries it over Bluetooth to devices of the same Apple
/// Account, encrypted, and only when one of them takes it. An app there has to be from the same
/// developer and name `activityType` in its Info.plist.
@MainActor
final class Handoff {
    static let activityType = "com.ryanhaines.gutter.reading"

    private(set) var activity: NSUserActivity?

    init(messenger: FlutterBinaryMessenger? = nil) {
        guard let messenger else { return }
        FlutterMethodChannel(name: "app.spinrack/handoff", binaryMessenger: messenger)
            .setMethodCallHandler { [weak self] call, result in
                MainActor.assumeIsolated {
                    switch call.method {
                    case "show":
                        self?.show(call.arguments as? [String: Any] ?? [:])
                        result(nil)
                    case "clear":
                        self?.clear()
                        result(nil)
                    default: result(FlutterMethodNotImplemented)
                    }
                }
            }
    }

    /// The same activity while pages turn: a new one each time would make the icon in the iPad's
    /// Dock come and go.
    func show(_ page: [String: Any]) {
        let now = activity ?? NSUserActivity(activityType: Self.activityType)
        now.title = page["title"] as? String
        now.userInfo = page
        now.requiredUserInfoKeys = ["v", "server", "comic", "page"]
        now.isEligibleForHandoff = true
        now.isEligibleForSearch = false
        now.isEligibleForPublicIndexing = false
        now.needsSave = true
        activity = now
        now.becomeCurrent()
    }

    func clear() {
        activity?.invalidate()
        activity = nil
    }
}
