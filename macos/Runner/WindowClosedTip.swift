import AppKit

/// Shown once, under the menu bar icon, the first time the window is closed while the server
/// runs: closing it doesn't stop anything, and this is where LCS is now.
@MainActor
final class WindowClosedTip: NSObject {
    static let shownKey = "windowClosedTipShown"
    static let title = "LCS is still running up here"
    static let text = "Your iPad and iPhone can keep reading while the window is closed. Click this icon to open LCS or stop the server."

    private let popover = NSPopover()

    /// Only while there is something to keep running; else it waits for the next time.
    static func isDue(_ state: ServerSupervisor.State, defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: shownKey) else { return false }
        switch state {
        case .running, .scanning, .starting: return true
        case .stopped, .offline: return false
        }
    }

    func show(under button: NSStatusBarButton, defaults: UserDefaults = .standard) {
        let page = NSViewController()
        page.view = Self.page(ok: NSButton(title: "OK", target: self, action: #selector(done)))
        popover.contentViewController = page
        popover.contentSize = page.view.fittingSize
        // Not .transient: LCS stops being the front app just now, which would close it unread.
        popover.behavior = .applicationDefined
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        defaults.set(true, forKey: Self.shownKey)
        NSAccessibility.post(element: button, notification: .announcementRequested,
                             userInfo: [.announcement: "\(Self.title). \(Self.text)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.done() }
    }

    static func page(ok: NSButton) -> NSView {
        let title = NSTextField(labelWithString: Self.title)
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let text = NSTextField(wrappingLabelWithString: Self.text)
        text.preferredMaxLayoutWidth = 260
        ok.keyEquivalent = "\r"
        let stack = NSStackView(views: [title, text, ok])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        // Without widths of its own the fitting size squeezes it, and the words are cut off.
        NSLayoutConstraint.activate([text.widthAnchor.constraint(equalToConstant: 260),
                                     stack.widthAnchor.constraint(equalToConstant: 292)])
        return stack
    }

    @objc private func done() { popover.close() }
}
