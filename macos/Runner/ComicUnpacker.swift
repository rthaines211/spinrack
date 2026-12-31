import Foundation

/// Has the helper write the pages of one comic file into a folder, for a comic someone opened
/// from Finder. It needs no server and no comics folder. One at a time.
@MainActor
final class ComicUnpacker {
    /// What the person reads when a comic can't be opened.
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private var running: Process?

    /// `progress` gets the pages done and how many there are. `done` gets the helper's last
    /// line, which says what the comic is, or a `Failure`.
    func unpack(_ helper: URL?, path: String, into dir: String, progress: @escaping @MainActor (Int, Int) -> Void,
                done: @escaping @MainActor (Result<String, Failure>) -> Void) {
        stop()
        guard let helper else { return done(.failure(Failure("A part of LCS is missing. Download LCS again."))) }
        let p = Process(), out = Pipe()
        p.executableURL = helper
        p.arguments = ["-unpack", path, dir]
        // It needs none of the server's settings, and no password.
        p.environment = ProcessInfo.processInfo.environment
            .filter { !$0.key.hasPrefix("GUTTER_") && !$0.key.hasPrefix("LCS_") }
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return done(.failure(Failure("LCS couldn’t start its helper. Try again."))) }
        running = p
        DispatchQueue.global(qos: .userInitiated).async {
            var lines = Lines()
            while case let some = out.fileHandleForReading.availableData, !some.isEmpty {
                for line in lines.add(some) {
                    guard let (n, of) = Self.pages(line) else { continue }
                    DispatchQueue.main.async { MainActor.assumeIsolated { progress(n, of) } }
                }
            }
            p.waitUntilExit()
            let answer = Self.answer(last: lines.last, status: p.terminationStatus)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if self.running === p { self.running = nil }
                    done(answer)
                }
            }
        }
    }

    /// Cancel. `done` still comes, with a failure.
    func stop() {
        running?.terminate()
        running = nil
    }

    /// "12/40".
    nonisolated static func pages(_ line: String) -> (Int, Int)? {
        let parts = line.split(separator: "/", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 2, let n = parts[0], let of = parts[1], of > 0 else { return nil }
        return (n, of)
    }

    /// The last line is the comic's details when all went well, else the reason in a sentence.
    nonisolated static func answer(last: String, status: Int32) -> Result<String, Failure> {
        if status == 0, last.hasPrefix("{") { return .success(last) }
        // A crash leaves nothing, or half a line.
        guard status == 1, last.hasSuffix("."), pages(last) == nil else {
            return .failure(Failure("LCS couldn’t open this file."))
        }
        return .failure(Failure(last))
    }

    /// Cuts what comes in at the line ends.
    struct Lines {
        private var rest = Data()
        private(set) var last = ""

        mutating func add(_ data: Data) -> [String] {
            rest += data
            var out: [String] = []
            while let end = rest.firstIndex(of: 10) {
                out.append(String(decoding: rest[rest.startIndex..<end], as: UTF8.self))
                rest = Data(rest[rest.index(after: end)...])
            }
            if let l = out.last { last = l }
            return out
        }
    }
}
