import AppKit

/// "Add to LCS" in Finder's right-click menu for folders (`NSServices` in Info.plist). A Mac
/// service needs no extension and no signing of its own. Only a download offers it: other builds
/// would take the click from the LCS someone uses (`LCS_FOLDER_TYPE` in AppInfo.xcconfig).
final class FolderService: NSObject {
    private let add: @MainActor ([URL]) -> Void

    init(add: @escaping @MainActor ([URL]) -> Void) { self.add = add }

    /// macOS calls it by the `NSMessage` in Info.plist.
    @objc func addToLCS(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let folders = FolderDrop.files(board)
        guard !folders.isEmpty else {
            error.pointee = "LCS got no folder."
            return
        }
        // After the answer: Finder waits for it, and LCS may ask something first.
        DispatchQueue.main.async { [add] in add(folders) }
    }
}
