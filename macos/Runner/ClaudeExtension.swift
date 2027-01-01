import AppKit

/// The file Claude Desktop installs to run `LCS --claude`: a manifest and a launcher.
/// It holds the app's path and version only, never the reading server's address or password.
enum ClaudeExtension {
    enum Failure: Error { case noClaude, moveLCS, zip }

    static let fileName = "lcs-reading.mcpb"
    /// Add one when the manifest or the launcher changes: LCS then offers to put the new
    /// one in Claude. 1 is every extension from before this number was kept.
    static let revision = 2
    static let claudeBundleID = "com.anthropic.claudefordesktop"

    static var claudeApp: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: claudeBundleID) }

    /// A disk image or a translocated copy goes away; Claude would be left pointing at nothing.
    static func mustMove(_ app: URL) -> Bool {
        app.path.contains("/AppTranslocation/")
            || (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    /// Single quotes can't hold a quote, so each ' becomes '\'' ; nothing else is special inside them.
    static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func launcher(app: URL) -> String {
        """
        #!/bin/sh
        APP=\(shellQuote(app.path))
        if [ ! -x "$APP/Contents/MacOS/LCS" ]; then
          echo "LCS isn't where it was. Open LCS and click Connect again." >&2
          exit 1
        fi
        exec "$APP/Contents/MacOS/LCS" --claude

        """
    }

    static func manifest(version: String) throws -> Data {
        let json: [String: Any] = [
            "manifest_version": "0.3",
            "name": "lcs-reading",
            "display_name": "LCS: What to read next",
            "version": version,
            "description": "Suggests what to read next from your own comics. If you allow it in LCS, Claude can also look at a page, add series to your queues and save matches.",
            "author": ["name": "LCS"],
            "server": [
                "type": "binary",
                "entry_point": "server/launch.sh",
                "mcp_config": ["command": "/bin/sh", "args": ["${__dirname}/server/launch.sh"]],
            ] as [String: Any],
            // The tools come from LCS itself, so a newer LCS has new ones without a new extension.
            "tools_generated": true,
            "prompts_generated": true,
            "compatibility": ["platforms": ["darwin"]],
        ]
        return try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Writes `dir/lcs-reading.mcpb`, replacing an earlier one. The zip is made under a
    /// temporary name and renamed into place, so a failure never leaves half a file.
    static func write(app: URL, version: String, to dir: URL) throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("lcs-ext-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        let src = work.appendingPathComponent("src")
        try fm.createDirectory(at: src.appendingPathComponent("server"), withIntermediateDirectories: true)
        try manifest(version: version).write(to: src.appendingPathComponent("manifest.json"))
        let script = src.appendingPathComponent("server/launch.sh")
        try launcher(app: app).write(to: script, atomically: false, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(fileName + ".new")
        let final = dir.appendingPathComponent(fileName)
        unlink(tmp.path)
        defer { unlink(tmp.path) } // gone after the rename; cleans up after a failure
        // The zip holds manifest.json, the server/ folder entry and server/launch.sh (mode 755),
        // the layout of the one file Claude is known to install. --norsrc: no ._ files.
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", src.path, tmp.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw Failure.zip }
        guard rename(tmp.path, final.path) == 0 else { throw Failure.zip }
        return final
    }

    /// Asks Claude to open the file, which shows its install window. The answer arrives
    /// later, on the main thread. Throws `noClaude` when Claude isn't installed.
    static func open(_ file: URL, completion: @escaping (Error?) -> Void) throws {
        guard let claude = claudeApp else { throw Failure.noClaude }
        NSWorkspace.shared.open([file], withApplicationAt: claude, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            DispatchQueue.main.async { completion(error) }
        }
    }
}

/// The Test button: starts LCS the way Claude does and asks it what Claude asks first.
enum ClaudeTry {
    /// mcpserver's TestClient: a call from it isn't noted as Claude having used LCS.
    private static let clientName = "lcs-test"

    /// What Claude would get: the answer (JSON), or the sentence that says what's wrong.
    /// Nil when nothing came within `limit` seconds. It waits, so not on the main thread.
    static func ask(_ program: URL, _ arguments: [String] = ["--claude"], limit: TimeInterval = 50) -> (ok: Bool, text: String)? {
        let helper = Process(), input = Pipe(), output = Pipe()
        helper.executableURL = program
        helper.arguments = arguments
        helper.standardInput = input
        helper.standardOutput = output
        helper.standardError = FileHandle.nullDevice
        // A helper that ended already must not end LCS with it.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? helper.run()) != nil else { return nil }
        let late = DispatchWorkItem { if helper.isRunning { helper.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: late)
        defer {
            late.cancel()
            try? input.fileHandleForWriting.close() // the helper ends when its input does
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if helper.isRunning { helper.terminate() } }
        }
        func send(_ message: [String: Any]) -> Bool {
            guard var line = try? JSONSerialization.data(withJSONObject: message.merging(["jsonrpc": "2.0"]) { $1 }) else { return false }
            line.append(0x0A)
            return (try? input.fileHandleForWriting.write(contentsOf: line)) != nil
        }
        var unread = Data()
        /// The result of the request with this id; nil once the helper is gone.
        func answer(to id: Int) -> [String: Any]? {
            while true {
                while let end = unread.firstIndex(of: 0x0A) {
                    let line = Data(unread[..<end])
                    unread = Data(unread[unread.index(after: end)...])
                    if let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                       message["id"] as? Int == id { return message["result"] as? [String: Any] }
                }
                let more = output.fileHandleForReading.availableData
                if more.isEmpty { return nil }
                unread.append(more)
            }
        }
        guard send(["id": 1, "method": "initialize", "params": [
            "protocolVersion": "2025-06-18", "capabilities": [String: Any](),
            "clientInfo": ["name": clientName, "version": "1"],
        ] as [String: Any]]), answer(to: 1) != nil,
            send(["method": "notifications/initialized"]),
            send(["id": 2, "method": "tools/call", "params": [
                "name": "reading_overview", "arguments": [String: Any](),
            ] as [String: Any]]),
            let result = answer(to: 2),
            let text = (result["content"] as? [[String: Any]])?.first?["text"] as? String
        else { return nil }
        return (result["isError"] as? Bool != true, text)
    }
}
