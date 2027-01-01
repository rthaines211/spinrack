import QuickLookUI

/// Space on a CBZ in Finder shows its first page.
final class CoverPreview: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        guard let page = ComicCover.page(of: request.fileURL),
              let picture = ComicCover.picture(page, side: 2400) else { throw CocoaError(.fileReadCorruptFile) }
        let size = CGSize(width: picture.width, height: picture.height)
        return QLPreviewReply(contextSize: size, isBitmap: true) { context, _ in
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(origin: .zero, size: size))
        }
    }
}
