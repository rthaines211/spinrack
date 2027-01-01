import AppKit

/// The menu bar item: the server's state in its icon, and `MenuPanel` under it. There while
/// the window is closed.
@MainActor
final class StatusMenu: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let supervisor: ServerSupervisor
    private let model: MenuPanelModel
    private let panel: StatusPanel

    /// `openWindow` brings the window forward, on a place in it when one is given.
    init(supervisor: ServerSupervisor, openWindow: @escaping (MenuPanelModel.Place?) -> Void) {
        self.supervisor = supervisor
        model = MenuPanelModel(supervisor: supervisor)
        panel = StatusPanel(model: model)
        super.init()
        model.openWindow = openWindow
        model.close = { [weak self] in self?.panel.dismiss() }
        panel.closed = { [weak self] in
            self?.item.button?.highlight(false)
            self?.supervisor.sees(.panel, false)
            self?.model.closed()
        }
        item.button?.target = self
        item.button?.action = #selector(toggle)
        // On the press, as a menu opens.
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        supervisor.observe { [weak self] in self?.rebuild() }
        Updater.shared.observe { [weak self] in self?.rebuild() }
        rebuild()
    }

    /// Where LCS is once the window is closed, for `WindowClosedTip`.
    var button: NSStatusBarButton? { item.button }

    /// Only when comics can't be served; series to review never warn.
    static func warns(_ problem: String?) -> Bool { problem != nil }

    /// Dimmed = the user stopped it. A server that failed to run warns instead.
    static func dims(_ state: ServerSupervisor.State, problem: String?) -> Bool {
        state == .stopped && !warns(problem)
    }

    static func accessibilityLabel(_ problem: String?) -> String {
        let lcs = TestCopy.name ?? "LCS"
        switch problem {
        case nil: return TestCopy.name ?? "LCS: Local Comic Server"
        case "offline": return "\(lcs): a comics folder is offline"
        case "port": return "\(lcs): the port is in use by another app"
        case "password": return "\(lcs): the keychain won't give the server's password"
        case "crash": return "\(lcs): the server stopped unexpectedly"
        case "missing": return "\(lcs): a part of LCS is missing"
        default: return "\(lcs): the server can't start"
        }
    }

    /// LCS's own mark (tools/make_lcs_icons.py), with a warning triangle beside it when
    /// asked. One template image, so the menu bar tints both.
    static func icon(warning: Bool) -> NSImage? {
        guard let mark = NSImage(named: "MenuBarIcon") else { return nil }
        mark.isTemplate = true
        guard warning else { return mark }
        let gap: CGFloat = 3, sign = NSSize(width: 13, height: 12)
        let size = NSSize(width: mark.size.width + gap + sign.width, height: mark.size.height)
        let both = NSImage(size: size, flipped: false) { _ in
            mark.draw(in: NSRect(origin: .zero, size: mark.size))
            warningSign(in: NSRect(origin: NSPoint(x: mark.size.width + gap, y: (size.height - sign.height) / 2),
                                   size: sign))
            return true
        }
        both.isTemplate = true
        return both
    }

    /// A filled triangle with the exclamation mark cut out. Drawn, not a system symbol:
    /// brand_name_guard_test keeps those out of the menu bar item.
    private static func warningSign(in r: NSRect) {
        let inset = r.insetBy(dx: 1, dy: 1) // the stroke rounds the corners outward
        let triangle = NSBezierPath()
        triangle.move(to: NSPoint(x: inset.midX, y: inset.maxY))
        triangle.line(to: NSPoint(x: inset.maxX, y: inset.minY))
        triangle.line(to: NSPoint(x: inset.minX, y: inset.minY))
        triangle.close()
        triangle.lineJoinStyle = .round
        triangle.lineWidth = 2
        NSColor.black.set()
        triangle.fill()
        triangle.stroke()
        NSGraphicsContext.current?.compositingOperation = .clear
        NSBezierPath(rect: NSRect(x: r.midX - 0.75, y: r.minY + 4, width: 1.5, height: 4)).fill()
        NSBezierPath(rect: NSRect(x: r.midX - 0.75, y: r.minY + 1.5, width: 1.5, height: 1.5)).fill()
    }

    private func rebuild() {
        let s = supervisor.status()
        let state = ServerSupervisor.State(rawValue: s["state"] as? String ?? "") ?? .stopped
        let problem = s["problem"] as? String
        item.button?.image = Self.icon(warning: Self.warns(problem))
        item.button?.setAccessibilityLabel(Self.accessibilityLabel(problem))
        item.button?.appearsDisabled = Self.dims(state, problem: problem)
        model.refresh()
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        // The press that closes an open panel by taking its focus must not open it again.
        if panel.isVisible || Date().timeIntervalSince(panel.closedAt) < 0.2 { return panel.dismiss() }
        supervisor.sees(.panel, true)
        model.opened()
        panel.show(under: button)
        // After the press: AppKit takes the highlight off as the mouse comes up.
        DispatchQueue.main.async { [weak self] in button.highlight(self?.panel.isVisible == true) }
    }
}
