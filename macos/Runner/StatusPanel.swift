import AppKit
import SwiftUI

/// The window under the menu bar item that `MenuPanel` is in. It takes the keyboard without
/// bringing LCS forward, so closing it leaves the app you were in as it was.
@MainActor
final class StatusPanel: NSPanel {
    nonisolated static let width: CGFloat = 334
    /// Between the menu bar and the panel, and the screen edges and the panel.
    nonisolated private static let gap: CGFloat = 4

    var closed: () -> Void = {}
    private let model: MenuPanelModel
    private(set) var closedAt = Date.distantPast
    private var clicks: Any?
    private var anchor = NSRect.zero
    private var height: CGFloat = 400

    init(model: MenuPanelModel) {
        self.model = model
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 400),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = TestCopy.name ?? "LCS" // VoiceOver says it as the panel opens
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.transient, .fullScreenAuxiliary, .moveToActiveSpace, .ignoresCycle]
        let host = NSHostingView(rootView: MenuPanel(model: model) { [weak self] in self?.fit($0) })
        host.sizingOptions = [] // `fit` sizes the window, from its top down
        contentView = host
    }

    override var canBecomeKey: Bool { true }

    /// Under `button`, which may be on any screen.
    func show(under button: NSStatusBarButton) {
        guard let bar = button.window else { return }
        anchor = bar.convertToScreen(button.convert(button.bounds, to: nil))
        model.room = (bar.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        place()
        makeKeyAndOrderFront(nil)
        // A click in another app; one in LCS's own window makes that the key window.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    func dismiss() {
        guard isVisible else { return }
        if let clicks { NSEvent.removeMonitor(clicks) }
        clicks = nil
        closedAt = Date()
        orderOut(nil)
        closed()
    }

    // Esc and ⌘.
    override func cancelOperation(_ sender: Any?) { dismiss() }

    override func keyDown(with event: NSEvent) {
        event.keyCode == 53 ? dismiss() : super.keyDown(with: event)
    }

    override func resignKey() {
        super.resignKey()
        // Not inside AppKit's own hand-over to the next window.
        DispatchQueue.main.async { [weak self] in
            if let self, !self.isKeyWindow { self.dismiss() }
        }
    }

    private func fit(_ size: CGSize) {
        guard size.height > 0, abs(size.height - height) > 0.5 else { return }
        height = size.height
        place()
    }

    private func place() {
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let room = screen?.visibleFrame ?? anchor
        let frame = Self.frame(anchor: anchor, height: height, room: room)
        guard frame != self.frame else { return }
        setFrame(frame, display: true)
        invalidateShadow()
    }

    /// Centred under the icon, kept on the screen; never taller than it.
    nonisolated static func frame(anchor: NSRect, height: CGFloat, room: NSRect) -> NSRect {
        let h = min(height, room.height - 2 * gap)
        let x = min(max(anchor.midX - width / 2, room.minX + gap), room.maxX - width - gap)
        let top = min(anchor.minY, room.maxY) - gap
        return NSRect(x: x.rounded(), y: (top - h).rounded(), width: width, height: h.rounded())
    }
}
