import AppKit

/// LCS's file panels: one at a time, and attached to the window when there is one. A panel
/// of its own could be lost behind the window, opened twice, and kept the keyboard from
/// the window's menus.
@MainActor
enum FilePanel {
    private static var open: NSSavePanel?

    /// `done` hears whether something was chosen. With another panel open that one comes
    /// forward, and this one counts as cancelled.
    static func show(_ panel: NSSavePanel, _ done: @escaping (Bool) -> Void) {
        if let open {
            (open.sheetParent ?? open).makeKeyAndOrderFront(nil)
            return done(false)
        }
        open = panel
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            MainActor.assumeIsolated {
                open = nil
                // Gone first: `done` may ask something, or open the next panel.
                panel.orderOut(nil)
                DispatchQueue.main.async { done(response == .OK) }
            }
        }
        if let window = NSApp.windows.first(where: { $0 is MainFlutterWindow }),
           window.isVisible, !window.isMiniaturized, window.attachedSheet == nil {
            window.makeKeyAndOrderFront(nil)
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    static func show(_ panel: NSSavePanel) async -> Bool {
        await withCheckedContinuation { done in show(panel) { done.resume(returning: $0) } }
    }

    /// Something else is about to open in the window.
    static func cancel() { open?.cancel(nil) }
}
