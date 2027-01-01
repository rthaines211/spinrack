import AppKit
import Sparkle

/// Updates for the downloaded app. Sparkle asks once whether it may check by itself, then
/// reads the feed in Info.plist daily. Every update must be signed with Ryan's update key.
@MainActor
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    static let shared = Updater()

    /// nil until `start`, and for good in a build with no public key.
    private var controller: SPUStandardUpdaterController?
    private var observers: [() -> Void] = []

    /// The version Sparkle has found and is waiting to install; the menu bar item names it.
    private(set) var available: String? {
        didSet { if available != oldValue { observers.forEach { $0() } } }
    }

    func observe(_ f: @escaping () -> Void) { observers.append(f) }

    /// An Ed25519 public key: 32 bytes in base64.
    nonisolated static func isPublicKey(_ value: Any?) -> Bool {
        guard let s = value as? String, let d = Data(base64Encoded: s) else { return false }
        return d.count == 32
    }

    nonisolated static func menuTitle(available: String?) -> String {
        available.map { "Update to LCS \($0)…" } ?? "Check for Updates…"
    }

    func start() {
        guard controller == nil, !TestCopy.isOne, // the feed has the real LCS
              Self.isPublicKey(Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey")) else { return }
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    /// Whether LCS looks for updates by itself, and when it last looked; nil in a copy that
    /// doesn't update itself.
    var settings: [String: Any]? {
        guard let updater = controller?.updater else { return nil }
        return Self.settings(automatic: updater.automaticallyChecksForUpdates, last: updater.lastUpdateCheckDate)
    }

    nonisolated static func settings(automatic: Bool, last: Date?) -> [String: Any] {
        var out: [String: Any] = ["automatic": automatic]
        if let last { out["lastCheck"] = Int(last.timeIntervalSince1970 * 1000) }
        return out
    }

    /// Sparkle keeps the answer, and then doesn't ask it itself.
    func setAutomatic(_ on: Bool) { controller?.updater.automaticallyChecksForUpdates = on }

    /// Sparkle asks "Check for updates automatically?" at the second start. Somebody who quit in
    /// the middle of first run gets it once that is done, not on top of it. The names are
    /// `macFirstRunDonePref` and `macFirstRunStepPref` in mac_first_run_provider.dart.
    nonisolated static func mayAskToCheck(_ prefs: UserDefaults) -> Bool {
        prefs.bool(forKey: "flutter.mac_first_run_done") || prefs.string(forKey: "flutter.mac_first_run_step") == nil
    }

    /// Checks now, or brings the update Sparkle already found to the front.
    func check() {
        NSApp.activate(ignoringOtherApps: true) // from the menu bar the app is in the background
        if UpdateHold.shared.isHolding { return UpdateHold.shared.askAgain() }
        if let controller { return controller.checkForUpdates(nil) }
        let alert = NSAlert()
        alert.messageText = "This copy of LCS doesn't update itself."
        alert.informativeText = "It wasn't built for download."
        alert.runModal()
    }

    // MARK: SPUStandardUserDriverDelegate, called on the main thread

    /// LCS mostly runs with no window, where Sparkle's own window opens behind other apps.
    /// The menu bar item says that an update is waiting.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        let version = update.displayVersionString
        MainActor.assumeIsolated { available = version }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { available = nil }
    }
}
