import dnssd
import Foundation
import IOKit.ps

/// What goes on for as long as the helper runs: watching its comics folders, and keeping
/// macOS from slowing LCS down once its window is closed. `stop` ends it.
@MainActor
final class BesideServer {
    private var watch: FolderWatch
    private let request: URLRequest
    private let awake: NSObjectProtocol
    private var macAwake: NSObjectProtocol?
    private var name: AnnouncedName?
    private let port: Int

    /// `password` is only sent to 127.0.0.1.
    init(port: Int, password: String, folders: [String], announce: Bool) {
        self.port = port
        let request = Self.changedRequest(port: port, password: password)
        self.request = request
        watch = Self.watch(folders, request)
        // Without this an app that shows no window can be put to sleep (App Nap), and with it
        // the timers that look after the server. The Mac itself may still go to sleep (keepMacAwake).
        awake = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Serving comics to your devices")
        self.announce(announce)
    }

    /// Other folders, for the same server.
    func watch(_ folders: [String]) {
        watch.stop()
        watch = Self.watch(folders, request)
    }

    /// If the request doesn't arrive, the next scan by the clock finds the comic.
    private static func watch(_ folders: [String], _ request: URLRequest) -> FolderWatch {
        FolderWatch(folders) { URLSession.shared.dataTask(with: request).resume() }
    }

    /// While `on`, this Mac doesn't go to sleep by itself. Its screen still turns off, and a
    /// closed lid still puts it to sleep.
    func keepMacAwake(_ on: Bool) {
        guard on != (macAwake != nil) else { return }
        if let activity = macAwake {
            ProcessInfo.processInfo.endActivity(activity)
            macAwake = nil
        } else {
            macAwake = ProcessInfo.processInfo.beginActivity(
                options: .idleSystemSleepDisabled, reason: "Serving comics to your devices")
        }
    }

    /// Plugged in, or a Mac without a battery.
    nonisolated static func onPower() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return true }
        return source as String != kIOPSBatteryPowerValue
    }

    func announce(_ on: Bool) {
        name?.stop()
        name = on ? AnnouncedName(port: port) : nil
    }

    func stop() {
        watch.stop()
        name?.stop()
        name = nil
        keepMacAwake(false)
        ProcessInfo.processInfo.endActivity(awake)
    }

    nonisolated static func changedRequest(port: Int, password: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/library/changed")!, timeoutInterval: 10)
        r.httpMethod = "POST"
        r.setValue("Basic " + Data("spinrack:\(password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        return r
    }
}

/// This Mac's name on the home network, as a service other devices can look for. It says the
/// computer's name and the port, nothing else: no password, no series, no version.
///
/// Off unless switched on (Settings → Server): from macOS 15 on, announcing makes macOS ask
/// whether LCS may find devices on the network, and nothing that connects now needs it.
final class AnnouncedName {
    /// Also in Info.plist, NSBonjourServices. Apps look for it, so it can't change.
    static let type = "_lcs-comics._tcp"
    private var service: DNSServiceRef?

    init?(port: Int) {
        // No name: the computer's own, with a number if another one has it. No text record.
        let error = DNSServiceRegister(&service, 0, 0, nil, Self.type, nil, nil,
                                       UInt16(port).bigEndian, 0, nil, nil, nil)
        guard error == 0 else { return nil }
    }

    func stop() {
        if let s = service { DNSServiceRefDeallocate(s) }
        service = nil
    }

    deinit { stop() }
}
