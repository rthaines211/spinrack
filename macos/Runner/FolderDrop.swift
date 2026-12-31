import AppKit

/// Folders dragged from Finder onto the window. It lies over Flutter's view, which knows
/// nothing of drags, and lets every click through to it.
final class FolderDrop: NSView {
    /// Whether the page in front does something with a folder; Finder shows it beside the pointer.
    var takes: () -> Bool = { false }
    /// Something is over the window, or has left it.
    var dragging: (Bool) -> Void = { _ in }
    var dropped: ([URL]) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takes() else { return [] }
        dragging(true)
        return answer(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        takes() ? answer(sender) : []
    }

    /// LCS moves nothing: a link, or what the app it comes from allows.
    private func answer(_ sender: NSDraggingInfo) -> NSDragOperation {
        let mask = sender.draggingSourceOperationMask
        return [.link, .copy, .generic].first { mask.contains($0) } ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { dragging(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = Self.files(sender.draggingPasteboard)
        dragging(false)
        guard takes(), !urls.isEmpty else { return false }
        dropped(urls)
        return true
    }

    static func files(_ board: NSPasteboard) -> [URL] {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// Folders apart from files; an app or a package, which Finder shows as one file, is a file
    /// too. It asks the disk, so not on the main thread.
    nonisolated static func sort(_ urls: [URL]) -> (folders: [String], files: [String]) {
        var folders: [String] = [], files: [String] = []
        for url in urls {
            let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if v?.isDirectory == true, v?.isPackage != true { folders.append(url.path) } else { files.append(url.path) }
        }
        return (folders, files)
    }
}
