import AppKit
import UniformTypeIdentifiers

/// Folders dragged from Finder onto the window. It lies over Flutter's view, which knows
/// nothing of drags, and lets every click through to it.
final class FolderDrop: NSView {
    /// Whether the page in front does something with a folder; Finder shows it beside the pointer.
    var takes: () -> Bool = { false }
    /// Something is over the window, or has left it.
    var dragging: (Bool) -> Void = { _ in }
    var dropped: ([URL]) -> Void = { _ in }

    /// Whether the page in front has covers; a picture is then for one of them, and never a
    /// file dropped in the wrong place.
    var takesPicture: () -> Bool = { false }
    /// A picture is here, counted from the top left, or has left. The answer, whether there is
    /// a cover under it, comes a moment later.
    var pictureOver: (NSPoint?, @escaping @MainActor (Bool) -> Void) -> Void = { _, _ in }
    var pictureDropped: (NSPoint, Picture) -> Void = { _, _ in }
    private var lastSpot: NSPoint?, onCover = false

    /// A picture in Finder, or one dragged out of a browser or Photos.
    enum Picture: Equatable {
        case file(URL), data(Data)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        registerForDraggedTypes(Self.types)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    static var types: [NSPasteboard.PasteboardType] {
        [.fileURL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        lastSpot = nil
        onCover = false
        if aims(sender) { return aim(sender) }
        guard takes(), hasFiles(sender) else { return [] }
        dragging(true)
        return answer(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if aims(sender) { return aim(sender) }
        return takes() && hasFiles(sender) ? answer(sender) : []
    }

    private func hasFiles(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.availableType(from: [.fileURL]) != nil
    }

    private func aims(_ sender: NSDraggingInfo) -> Bool {
        takesPicture() && Self.holdsPicture(sender.draggingPasteboard)
    }

    /// Says where the picture is, and takes it while there is a cover under it.
    private func aim(_ sender: NSDraggingInfo) -> NSDragOperation {
        let spot = place(sender)
        if spot != lastSpot {
            lastSpot = spot
            pictureOver(spot) { [weak self] in self?.onCover = $0 }
        }
        return onCover && sender.draggingSourceOperationMask.contains(.copy) ? .copy : []
    }

    private func place(_ sender: NSDraggingInfo) -> NSPoint {
        let p = convert(sender.draggingLocation, from: nil)
        return NSPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y)
    }

    /// LCS moves nothing: a link, or what the app it comes from allows.
    private func answer(_ sender: NSDraggingInfo) -> NSDragOperation {
        let mask = sender.draggingSourceOperationMask
        return [.link, .copy, .generic].first { mask.contains($0) } ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { leave() }

    private func leave() {
        dragging(false)
        if lastSpot != nil { pictureOver(nil) { _ in } }
        lastSpot = nil
        onCover = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if aims(sender) {
            let spot = place(sender), board = sender.draggingPasteboard
            lastSpot = nil
            if let picture = Self.picture(board) {
                pictureDropped(spot, picture)
                return true
            }
            return Self.receive(board) { [weak self] in self?.pictureDropped(spot, $0) }
        }
        let urls = Self.files(sender.draggingPasteboard)
        dragging(false)
        guard takes(), !urls.isEmpty else { return false }
        dropped(urls)
        return true
    }

    static func files(_ board: NSPasteboard) -> [URL] {
        board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// One picture: a file by what its name says it is, or what a browser hands over.
    static func holdsPicture(_ board: NSPasteboard) -> Bool {
        let files = files(board)
        if !files.isEmpty { return files.count == 1 && isPicture(files[0]) }
        if board.availableType(from: [.png, .tiff]) != nil { return true }
        let coming = promises(board)
        return coming.count == 1 && coming[0].fileTypes.contains { UTType($0)?.conforms(to: .image) == true }
    }

    static func isPicture(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
    }

    static func picture(_ board: NSPasteboard) -> Picture? {
        if let file = files(board).first { return .file(file) }
        return (board.data(forType: .png) ?? board.data(forType: .tiff)).map { .data($0) }
    }

    private static func promises(_ board: NSPasteboard) -> [NSFilePromiseReceiver] {
        board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
    }

    /// A browser or Photos writes its picture only once it is asked to. It goes into a folder of
    /// its own, which is gone again once it was read.
    private static func receive(_ board: NSPasteboard, _ then: @escaping @MainActor (Picture) -> Void) -> Bool {
        guard let promise = promises(board).first else { return false }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lcs-cover-\(UUID().uuidString)")
        do { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) } catch { return false }
        promise.receivePromisedFiles(atDestination: dir, options: [:], operationQueue: .main) { url, error in
            let data = error == nil ? try? Data(contentsOf: url) : nil
            try? FileManager.default.removeItem(at: dir)
            guard let data else { return }
            MainActor.assumeIsolated { then(.data(data)) }
        }
        return true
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
