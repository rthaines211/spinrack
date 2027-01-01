import Foundation

/// Settings → Advanced → Start Over: LCS as on the first day, with everything it had kept in
/// a folder beside it. Asked for in the window, done as LCS opens again (main.swift), when
/// nothing has a file or a setting open yet.
///
/// The comics aren't LCS's, and the keychain is left as it is: devices keep their password,
/// and a password must not end up in a file.
///
/// Foundation only, so tools/check_problem_tools.sh can try it anywhere.
struct StartOver {
    static let askedKey = "startOverAsked", failedKey = "startOverFailed"
    static let copies = "Before Starting Over"

    let support: URL
    let defaults: UserDefaults
    /// The bundle id: whose settings they are.
    let domain: String

    /// Stay where they are: how the next start finds a server that hasn't ended yet, and what
    /// keeps a second LCS from running beside the first (OneCopy). And the devices' own keys
    /// (hashes, from the server), or those devices would be shut out.
    private static let stays: Set<String> = [copies, "helper.pid", "lcs.lock", "device_keys.json"]

    /// Settings of macOS, of the updater and of the one-time move from an older app, which
    /// would bring its folders back.
    static func keeps(_ key: String) -> Bool {
        ["NS", "Apple", "SU"].contains { key.hasPrefix($0) } || ["migratedFromLCS", "keychainService"].contains(key)
    }

    static func hasCopies(_ support: URL) -> Bool {
        !((try? FileManager.default.contentsOfDirectory(atPath: support.appendingPathComponent(copies).path)) ?? []).isEmpty
    }

    /// Does it if it was asked for. When something can't be moved, all of it stays as it was
    /// and `failedKey` says why.
    func runIfAsked(now: Date = Date()) {
        guard defaults.bool(forKey: Self.askedKey) else { return }
        defaults.removeObject(forKey: Self.askedKey) // once, whatever comes
        do { try run(now: now) } catch {
            defaults.set(error.localizedDescription, forKey: Self.failedKey)
        }
    }

    @discardableResult
    func run(now: Date) throws -> URL {
        let fm = FileManager.default
        let name = ProblemReport.stamp(now).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        let copy = support.appendingPathComponent(Self.copies).appendingPathComponent(name)
        try fm.createDirectory(at: copy, withIntermediateDirectories: true)
        let settings = defaults.persistentDomain(forName: domain) ?? [:]
        var moved: [String] = []
        do {
            try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
                .write(to: copy.appendingPathComponent("settings.plist"))
            try Self.howBack.write(to: copy.appendingPathComponent("How to go back.txt"), atomically: true, encoding: .utf8)
            for item in try fm.contentsOfDirectory(atPath: support.path) where !Self.stays.contains(item) {
                // On the same disk, so this copies nothing and works on a full one.
                try fm.moveItem(at: support.appendingPathComponent(item), to: copy.appendingPathComponent(item))
                moved.append(item)
            }
        } catch {
            var allBack = true
            for item in moved {
                do { try fm.moveItem(at: copy.appendingPathComponent(item), to: support.appendingPathComponent(item)) } catch { allBack = false }
            }
            if allBack { try? fm.removeItem(at: copy) }
            throw error
        }
        for key in settings.keys where !Self.keeps(key) { defaults.removeObject(forKey: key) }
        defaults.set(true, forKey: "migratedFromLCS")
        return copy
    }

    private static let howBack = """
        This is what LCS had before you chose Start Over.

        To go back to the matches, lists and reading places in it:
        1. In LCS, add your comics folders again.
        2. Open Settings, then Advanced, and press Restore.
        3. Choose the file gutter.db in this folder.

        If you don't need it any more, move this folder to the Trash.

        """
}
