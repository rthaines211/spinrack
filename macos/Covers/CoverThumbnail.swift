import QuickLookThumbnailing

/// A CBZ's icon in Finder is its first page.
final class CoverThumbnail: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        let box = request.maximumSize
        let side = max(box.width, box.height) * request.scale
        guard let page = ComicCover.page(of: request.fileURL),
              let picture = ComicCover.picture(page, side: Int(side.rounded(.up))) else {
            return handler(nil, CocoaError(.fileReadCorruptFile)) // the usual icon
        }
        let size = ComicCover.fit(picture, in: box)
        handler(QLThumbnailReply(contextSize: size) { (context: CGContext) -> Bool in
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(origin: .zero, size: size))
            return true
        }, nil)
    }
}
