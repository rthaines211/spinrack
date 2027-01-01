import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
let out = CommandLine.arguments[1]
for path in CommandLine.arguments.dropFirst(2) {
    let url = URL(fileURLWithPath: path)
    let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
    print(url.lastPathComponent, type?.identifier ?? "?", "opens with", NSWorkspace.shared.urlForApplication(toOpen: url)?.path ?? "nothing")
    let r = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 256, height: 256), scale: 2, representationTypes: .thumbnail)
    let done = DispatchSemaphore(value: 0)
    let t = Date()
    QLThumbnailGenerator.shared.generateBestRepresentation(for: r) { rep, err in
        if let rep {
            print("  cover", rep.cgImage.width, "x", rep.cgImage.height, String(format: "%.2f s", Date().timeIntervalSince(t)))
            try? NSBitmapImageRep(cgImage: rep.cgImage).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/" + url.lastPathComponent + ".png"))
        } else { print("  no cover:", err.map { "\($0)" } ?? "") }
        done.signal()
    }
    if done.wait(timeout: .now() + 30) == .timedOut { print("  no answer in 30 s") }
}
