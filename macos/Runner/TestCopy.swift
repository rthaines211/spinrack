import Foundation

/// A test copy of LCS (macos/scripts/test-copy.sh) runs beside someone's own LCS and must
/// not share anything with it. Its name, bundle id and port come from the build
/// (Configs/TestCopy.xcconfig, which only that script writes); preferences and caches follow
/// the bundle id by themselves. All of this is nil or as usual in the app people get, and
/// check-release.sh refuses a download that is a test copy.
enum TestCopy {
    /// Its name, nil in the real app.
    static let name = value("LCSTestCopy")
    static var isOne: Bool { name != nil }

    /// The folder in Application Support.
    static var supportFolder: String { name ?? "SpinRack" }
    static var defaultPort: Int { value("LCSTestPort").flatMap(Int.init) ?? 8081 }
    static var keychainService: String { isOne ? (Bundle.main.bundleIdentifier ?? "LCSTestCopy") + ".server" : "com.ryanhaines.spinrack.server" }

    /// Said where a test copy won't do something that would change the real LCS.
    struct Refused: LocalizedError {
        var errorDescription: String? { "This is a test copy of LCS, which can't do this." }
    }

    private static func value(_ key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}
