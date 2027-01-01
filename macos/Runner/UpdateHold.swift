import AppKit
import Sparkle

/// An update restarts the server. While a comic is being read on another device, or a scan
/// runs, the restart waits; it comes by itself once it is quiet. Only the restart: the update
/// is already downloaded and checked.
@MainActor
final class UpdateHold {
    static let shared = UpdateHold(busy: { await busyNow(.shared) }, say: ask)

    struct Words: Equatable { let title, line: String }

    /// What the server is busy with (`busy` of `GET /now`), in words; nil when nothing is in
    /// the way. An older server doesn't say, and one that doesn't answer keeps nobody reading.
    nonisolated static func words(_ busy: String?) -> Words? {
        switch busy {
        case "reading":
            return Words(title: "Someone is reading on another device",
                         line: "LCS updates by itself a few minutes after the last page. Updating now stops the server for a moment.")
        case "scanning":
            return Words(title: "LCS is looking through your comics",
                         line: "It updates by itself when that is done. Updating now stops the scan.")
        default: return nil
        }
    }

    private let busy: () async -> String?
    private let say: (Words) async -> Bool
    private let every: TimeInterval
    private var install: (() -> Void)?

    /// `say` tells why it waits and answers whether to update now.
    init(busy: @escaping () async -> String?, say: @escaping (Words) async -> Bool, every: TimeInterval = 15) {
        self.busy = busy
        self.say = say
        self.every = every
    }

    var isHolding: Bool { install != nil }

    /// Calls `install` once, at once when it is quiet.
    func hold(_ install: @escaping () -> Void) {
        let waiting = isHolding
        self.install = install
        if !waiting { Task { await wait() } }
    }

    private func wait() async {
        var told = false
        while isHolding {
            guard let words = Self.words(await busy()) else { return go() }
            if !told {
                told = true
                if await say(words) { return go() }
            }
            try? await Task.sleep(nanoseconds: UInt64(every * 1_000_000_000))
        }
    }

    /// Someone asks for the waiting update again: says why, and offers Update Now.
    func askAgain() {
        Task {
            guard let words = Self.words(await busy()) else { return go() }
            if await say(words) { go() }
        }
    }

    private func go() {
        let install = self.install
        self.install = nil
        install?()
    }

    private struct Now: Decodable { let busy: String? }

    private static func busyNow(_ supervisor: ServerSupervisor) async -> String? {
        guard let req = supervisor.localRequest("now", timeout: 10),
              let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return (try? JSONDecoder().decode(Now.self, from: data))?.busy
    }

    private static func ask(_ words: Words) async -> Bool {
        await withCheckedContinuation { answer in
            // Not inside this task: the alert runs its own loop, and would hold up every other.
            RunLoop.main.perform {
                MainActor.assumeIsolated {
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = words.title
                    alert.informativeText = words.line
                    alert.addButton(withTitle: "Update Later by Itself")
                    alert.addButton(withTitle: "Update Now")
                    answer.resume(returning: alert.runModal() == .alertSecondButtonReturn)
                }
            }
        }
    }
}

extension Updater: SPUUpdaterDelegate {
    // The selector by name: a method Sparkle doesn't find would just never be asked.
    @objc(updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:)
    nonisolated func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                             untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        MainActor.assumeIsolated { UpdateHold.shared.hold(installHandler) }
        return true
    }

    @objc(updaterShouldPromptForPermissionToCheckForUpdates:)
    nonisolated func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool {
        Updater.mayAskToCheck(.standard)
    }
}
