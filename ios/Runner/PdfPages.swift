import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Turns PDF comics into page pictures for the import. Uses Apple's own PDF
/// engine, so no library is bundled. No Flutter here: `tools/check_pdf_pages.sh`
/// builds this file alone on a Mac and tries it on real pages.
///
/// Every page opens the file again: a kept `CGPDFDocument` holds on to each
/// page's decoded pictures, which is gigabytes on a long comic. Opening reads
/// only the file's index, so it costs little.
enum PdfPages {
  enum Failure: String, Error {
    /// Not a PDF, or too broken to open.
    case damaged
    /// Needs a password.
    case locked
    /// The page could not be drawn.
    case page
    /// The picture could not be saved (a full disk).
    case write
  }

  /// The height a page is drawn at, in pixels: a printed comic page at about
  /// 300 dpi, what a good CBZ has. A two-page spread gets the same height, so
  /// each half is as sharp as a single page.
  static let pageHeight: CGFloat = 3200
  /// The width of a page more than twice as tall as it is wide (a webtoon
  /// strip), where the height would make the lettering unreadable.
  static let stripWidth: CGFloat = 1600
  /// Ceilings on one picture: the longest side a GPU texture surely takes,
  /// and 16 million pixels, 64 MB while it is drawn.
  static let maxSide: CGFloat = 8192
  static let maxPixels: CGFloat = 16_000_000

  static func document(_ path: String) throws -> CGPDFDocument {
    guard let doc = CGPDFDocument(URL(fileURLWithPath: path) as CFURL) else {
      throw Failure.damaged
    }
    // An empty password opens a file that only limits printing or copying.
    if !doc.isUnlocked && !doc.unlockWithPassword("") { throw Failure.locked }
    return doc
  }

  static func pageCount(_ path: String) throws -> Int {
    try document(path).numberOfPages
  }

  /// The page's size as it is read: the crop box, turned by its rotation.
  static func displaySize(_ page: CGPDFPage) -> CGSize {
    let box = page.getBoxRect(.cropBox)
    return page.rotationAngle % 180 == 0
      ? box.size : CGSize(width: box.height, height: box.width)
  }

  static func scale(for size: CGSize) -> CGFloat {
    var scale = size.height > size.width * 2
      ? stripWidth / size.width : pageHeight / size.height
    scale = min(scale, maxSide / max(size.width, size.height))
    return min(scale, (maxPixels / (size.width * size.height)).squareRoot())
  }

  static func image(of page: CGPDFPage) throws -> CGImage {
    let box = page.getBoxRect(.cropBox)
    let size = displaySize(page)
    guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else {
      throw Failure.page
    }
    let scale = Self.scale(for: size)
    let width = max(1, Int((size.width * scale).rounded()))
    let height = max(1, Int((size.height * scale).rounded()))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Failure.page }
    // PDF pages are see-through where nothing is drawn: paper is white.
    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.interpolationQuality = .high
    // `getDrawingTransform` never enlarges, so the page is placed by hand.
    ctx.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
    switch ((page.rotationAngle % 360) + 360) % 360 {
    case 90:
      ctx.translateBy(x: 0, y: size.height)
      ctx.rotate(by: -.pi / 2)
    case 180:
      ctx.translateBy(x: size.width, y: size.height)
      ctx.rotate(by: .pi)
    case 270:
      ctx.translateBy(x: size.width, y: 0)
      ctx.rotate(by: .pi / 2)
    default:
      break
    }
    ctx.translateBy(x: -box.minX, y: -box.minY)
    ctx.clip(to: box)
    ctx.drawPDFPage(page)
    guard let image = ctx.makeImage() else { throw Failure.page }
    return image
  }

  /// Draws 0-based page [index] of the PDF at [path] to a JPEG at [out].
  static func render(_ path: String, index: Int, to out: String) throws {
    try autoreleasepool {
      guard let page = try document(path).page(at: index + 1) else { throw Failure.page }
      let picture = try image(of: page)
      guard let dest = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: out) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
      else { throw Failure.write }
      CGImageDestinationAddImage(
        dest, picture, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
      if !CGImageDestinationFinalize(dest) { throw Failure.write }
    }
  }
}
