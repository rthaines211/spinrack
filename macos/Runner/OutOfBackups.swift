import Foundation

/// The window's own copies of covers, and comics it downloaded, can be made again from the
/// library, so Time Machine needs none of them. (The server does the same for its own.)
enum OutOfBackups {
    static let folders = ["covers", "downloads"]

    /// `base` is where Flutter keeps the window's files (`appDataDirectory` in Dart).
    static func keep(in base: URL? = home) {
        guard let base else { return }
        for name in folders {
            var dir = base.appendingPathComponent(name)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
    }

    private static var home: URL? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent(id)
    }
}
