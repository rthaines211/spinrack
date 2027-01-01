import AppKit
import Darwin
import Foundation

/// Whether a port can be the server's, and who has it when it can't.
enum Ports {
    /// Free on every address of this Mac. The server listens on all of them, and macOS lets it
    /// even when another app has the port on just one: devices that use that address, or LCS
    /// itself, would then talk to the other app, and send it the password.
    static func free(_ port: Int) -> Bool {
        !([v4("0.0.0.0"), v4("127.0.0.1"), v6(any: true), v6(any: false)] + ownAddresses())
            .contains { taken(port, on: $0) }
    }

    /// The first free one above `after`.
    static func next(after: Int) -> Int {
        var p = after + 1
        while p < 65535 && !free(p) { p += 1 }
        return p
    }

    private static func v4(_ address: String) -> Data {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = inet_addr(address)
        return withUnsafeBytes(of: a) { Data($0) }
    }

    private static func v6(any: Bool) -> Data {
        var a = sockaddr_in6()
        a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        a.sin6_family = sa_family_t(AF_INET6)
        a.sin6_addr = any ? in6addr_any : in6addr_loopback
        return withUnsafeBytes(of: a) { Data($0) }
    }

    /// This Mac's addresses on its networks.
    private static func ownAddresses() -> [Data] {
        var out: [Data] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var next = list
        while let i = next?.pointee {
            next = i.ifa_next
            guard let a = i.ifa_addr, Int32(i.ifa_flags) & IFF_UP != 0 else { continue }
            let size = switch Int32(a.pointee.sa_family) {
            case AF_INET: MemoryLayout<sockaddr_in>.size
            case AF_INET6: MemoryLayout<sockaddr_in6>.size
            default: 0
            }
            if size > 0 { out.append(Data(bytes: a, count: size)) }
        }
        return out
    }

    /// Only "address in use" counts: an address can be gone again, and macOS keeps the low
    /// numbers for itself. SO_REUSEADDR, as the server has it: what is left of connections
    /// of a server that just stopped doesn't keep the port.
    private static func taken(_ port: Int, on address: Data) -> Bool {
        var address = address
        let n = UInt16(port)
        address[2] = UInt8(n >> 8) // sin_port and sin6_port are in the same place
        address[3] = UInt8(n & 0xff)
        let family = address.withUnsafeBytes { Int32($0.loadUnaligned(as: sockaddr.self).sa_family) }
        let fd = socket(family, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        // Else the IPv6 one would answer for IPv4 as well.
        if family == AF_INET6 { setsockopt(fd, Int32(IPPROTO_IPV6), IPV6_V6ONLY, &on, socklen_t(MemoryLayout<Int32>.size)) }
        let bound = address.withUnsafeBytes {
            bind(fd, $0.baseAddress!.assumingMemoryBound(to: sockaddr.self), socklen_t($0.count))
        }
        return bound != 0 && errno == EADDRINUSE
    }

    // MARK: who has it

    /// Another LCS on this Mac, or some other app.
    enum Holder: Equatable {
        /// In the account of this person, who is logged in too.
        case account(String)
        case lcs
        /// By the name people know it by.
        case app(String)
    }

    /// nil: nobody, or an app macOS doesn't let this one see (another person's). It asks the
    /// port, so not on the main thread.
    static func holder(of port: Int, helpers: [String] = ServerSupervisor.helperNames) -> Holder? {
        guard answersAsLCS(port) else { return listener(on: port).map(Holder.app) }
        guard let uid = helpers.flatMap(otherUsers).first else { return .lcs }
        return .account(name(of: uid) ?? "another person")
    }

    /// The app that listens on the port, asked of macOS's own tool. `-b`: it never waits for a
    /// drive that is gone.
    private static func listener(on port: Int) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        p.arguments = ["-b", "-w", "-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fpc", "+c0"]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        // Not LCS's own server, which can be on its way out.
        guard let (pid, command) = listeners(text).first(where: {
            $0.pid != getpid() && !ServerSupervisor.helperNames.contains($0.command)
        }) else { return nil }
        // "Docker Desktop" where the program itself is com.docker.backend.
        return NSRunningApplication(processIdentifier: pid)?.localizedName ?? command
    }

    /// lsof's own form for programs: a line "p123" and one "cNode", for each process.
    static func listeners(_ text: String) -> [(pid: pid_t, command: String)] {
        var out: [(pid: pid_t, command: String)] = [], pid: pid_t?
        for line in text.split(separator: "\n") {
            switch line.first {
            case "p": pid = pid_t(line.dropFirst())
            case "c":
                // It writes a space as \x20.
                let name = line.dropFirst().replacingOccurrences(of: "\\x20", with: " ").trimmingCharacters(in: .whitespaces)
                if let p = pid, !name.isEmpty { out.append((p, name)) }
                pid = nil
            default: break
            }
        }
        return out
    }

    /// /healthz needs no password, so none is sent.
    private static func answersAsLCS(_ port: Int) -> Bool {
        guard let url = URL(string: "http://127.0.0.1:\(port)/healthz") else { return false }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        let done = DispatchSemaphore(value: 0)
        final class Body: @unchecked Sendable { var text = "" }
        let body = Body()
        URLSession.shared.dataTask(with: request) { data, _, _ in
            body.text = String(decoding: (data ?? Data()).prefix(4096), as: UTF8.self)
            done.signal()
        }.resume()
        return done.wait(timeout: .now() + 4) == .success && isLCS(health: body.text)
    }

    /// What LCS says at /healthz, also while it starts.
    static func isLCS(health: String) -> Bool {
        ["server_id:", "capabilities:", "LCS is starting"].contains { health.contains($0) }
    }

    /// The users, other than this one, that run a program with this name.
    static func otherUsers(running program: String) -> [uid_t] {
        var pids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(Int(max(n, 0))).compactMap { pid in
            // The short one: macOS tells the rest only about one's own.
            var info = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard pid > 0, proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size,
                  info.pbsi_uid != getuid() else { return nil }
            let comm = withUnsafeBytes(of: info.pbsi_comm) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
            return !comm.isEmpty && program.hasPrefix(comm) ? info.pbsi_uid : nil // the first 15 letters
        }
    }

    /// As it stands in the login window.
    private static func name(of uid: uid_t) -> String? {
        guard let p = getpwuid(uid)?.pointee else { return nil }
        let full = p.pw_gecos.map { String(cString: $0) }?.split(separator: ",").first.map(String.init) ?? ""
        return full.isEmpty ? p.pw_name.map { String(cString: $0) } : full
    }
}
