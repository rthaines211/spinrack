// The checks behind tools/check_pdf_pages.sh, compiled beside PdfPages.swift.
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

let dir = CommandLine.arguments[1]
var failures = 0

func check(_ ok: Bool, _ what: String) {
  print(ok ? "ok    \(what)" : "FAIL  \(what)")
  if !ok { failures += 1 }
}

func path(_ name: String) -> String { "\(dir)/\(name)" }

/// The most memory this process has held, in MB.
func peakMB() -> Int {
  var usage = rusage()
  getrusage(RUSAGE_SELF, &usage)
  return Int(usage.ru_maxrss) / 1_048_576
}

/// Writes a PDF of [pages] pages of [size], each drawn by [draw].
func makePDF(_ name: String, size: CGSize, crop: CGRect? = nil, pages: Int = 1,
             draw: (CGContext, Int) -> Void) -> String {
  var box = CGRect(origin: .zero, size: size)
  let ctx = CGContext(URL(fileURLWithPath: path(name)) as CFURL, mediaBox: &box, nil)!
  for i in 0..<pages {
    var info: [CFString: Any] = [:]
    if var crop {
      info[kCGPDFContextCropBox] = Data(bytes: &crop, count: MemoryLayout<CGRect>.size)
    }
    ctx.beginPDFPage(info as CFDictionary)
    draw(ctx, i)
    ctx.endPDFPage()
  }
  ctx.closePDF()
  return path(name)
}

/// Fills the quarters of [r]: red top left, green top right, blue bottom
/// left, black bottom right.
func quarters(_ ctx: CGContext, _ r: CGRect) {
  let w = r.width / 2, h = r.height / 2
  for (x, y, c) in [(0, 1, [1, 0, 0]), (1, 1, [0, 1, 0]), (0, 0, [0, 0, 1]), (1, 0, [0, 0, 0])]
    as [(CGFloat, CGFloat, [CGFloat])] {
    ctx.setFillColor(red: c[0], green: c[1], blue: c[2], alpha: 1)
    ctx.fill(CGRect(x: r.minX + x * w, y: r.minY + y * h, width: w, height: h))
  }
}

func load(_ file: String) -> CGImage {
  let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: file) as CFURL, nil)!
  return CGImageSourceCreateImageAtIndex(source, 0, nil)!
}

/// The colours of a picture's quarters, clockwise from the top left.
func corners(_ image: CGImage) -> String {
  let w = image.width, h = image.height
  var data = [UInt8](repeating: 0, count: w * h * 4)
  let ctx = CGContext(
    data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
  return [(1, 1), (3, 1), (3, 3), (1, 3)].map { (qx, qy) in
    let i = (h * qy / 4 * w + w * qx / 4) * 4
    switch (data[i] > 150, data[i + 1] > 150, data[i + 2] > 150) {
    case (true, false, false): return "R"
    case (false, true, false): return "G"
    case (false, false, true): return "B"
    case (false, false, false): return "K"
    case (true, true, true): return "W"
    default: return "?"
    }
  }.joined()
}

func render(_ pdf: String, _ index: Int = 0) throws -> CGImage {
  try PdfPages.render(pdf, index: index, to: path("page.jpg"))
  return load(path("page.jpg"))
}

func failure(_ work: () throws -> Void) -> PdfPages.Failure? {
  do { try work(); return nil } catch { return error as? PdfPages.Failure }
}

// Sizes. A US comic page is 6.625 by 10.25 inches.
let comic = CGSize(width: 477, height: 738)

func checkPages() throws {
  let single = makePDF("single.pdf", size: comic) { ctx, _ in
    quarters(ctx, CGRect(origin: .zero, size: comic))
  }
  var image = try render(single)
  check(image.height == 3200 && image.width == 2068, "a page is 3200 px tall: \(image.width)x\(image.height)")
  check(corners(image) == "RGKB", "a page is the right way up: \(corners(image))")

  let wide = CGSize(width: 954, height: 738)
  image = try render(makePDF("spread.pdf", size: wide) { ctx, _ in
    quarters(ctx, CGRect(origin: .zero, size: wide))
  })
  check(image.height == 3200 && image.width == 4137, "a spread keeps that height: \(image.width)x\(image.height)")

  let strip = CGSize(width: 800, height: 3600)
  image = try render(makePDF("strip.pdf", size: strip) { ctx, _ in
    quarters(ctx, CGRect(origin: .zero, size: strip))
  })
  check(image.width == 1600 && image.height == 7200, "a strip is 1600 px wide: \(image.width)x\(image.height)")

  let huge = CGSize(width: 14000, height: 14000)
  image = try render(makePDF("huge.pdf", size: huge) { ctx, _ in
    quarters(ctx, CGRect(origin: .zero, size: huge))
  })
  check(image.width * image.height <= 16_010_000, "a huge page stays within 16 MP: \(image.width)x\(image.height)")

  // Rotation, with a crop that cuts white margins off the quarters.
  let crop = CGRect(x: 40, y: 60, width: 400, height: 600)
  for (angle, want) in [(0, "RGKB"), (90, "BRGK"), (180, "KBRG"), (270, "GKBR")] {
    let plain = makePDF("crop.pdf", size: comic, crop: crop) { ctx, _ in quarters(ctx, crop) }
    let doc = PDFDocument(url: URL(fileURLWithPath: plain))!
    doc.page(at: 0)!.rotation = angle
    doc.write(toFile: path("turned.pdf"))
    image = try render(path("turned.pdf"))
    let upright = angle % 180 == 0
    let sized = upright ? image.height == 3200 && image.width == 2133
      : image.height == 3200 && image.width == 4800
    check(sized && corners(image) == want,
          "turned \(angle)°, cropped: \(image.width)x\(image.height) \(corners(image))")
  }

  // See-through paper is white.
  image = try render(makePDF("empty.pdf", size: comic) { _, _ in })
  check(corners(image) == "WWWW", "an empty page is white")

  // Files that can't be read.
  PDFDocument(url: URL(fileURLWithPath: single))!.write(
    toFile: path("locked.pdf"),
    withOptions: [.userPasswordOption: "secret", .ownerPasswordOption: "secret"])
  check(failure { _ = try PdfPages.pageCount(path("locked.pdf")) } == .locked, "a password is noticed")
  PDFDocument(url: URL(fileURLWithPath: single))!.write(
    toFile: path("limited.pdf"), withOptions: [.ownerPasswordOption: "secret"])
  check((try? PdfPages.pageCount(path("limited.pdf"))) == 1, "a file that only limits printing opens")
  try Data("%PDF-1.7\nnot really".utf8).write(to: URL(fileURLWithPath: path("broken.pdf")))
  check(failure { _ = try PdfPages.pageCount(path("broken.pdf")) } == .damaged, "a broken file is noticed")
  check(failure { try PdfPages.render(single, index: 5, to: path("page.jpg")) } == .page, "a missing page is noticed")
  check(failure { try PdfPages.render(single, index: 0, to: "/no/such/place.jpg") } == .write, "a failed save is noticed")
}

// A long comic: 200 pages, each a different full-page scan of 1988x3056.
func scan(_ seed: Int) -> CGImage {
  let w = 1988, h = 3056
  var data = [UInt8](repeating: 255, count: w * h * 4)
  var n = UInt32(truncatingIfNeeded: seed &* 7919 &+ 1)
  for y in 0..<h {
    for x in 0..<w {
      n = n &* 1_664_525 &+ 1_013_904_223
      let i = (y * w + x) * 4
      data[i] = UInt8(truncatingIfNeeded: (x / 8 + seed * 9) & 0xE0 | Int(n >> 28))
      data[i + 1] = UInt8(truncatingIfNeeded: (y / 8) & 0xE0 | Int(n >> 28))
      data[i + 2] = UInt8(truncatingIfNeeded: ((x + y) / 16) & 0xE0 | Int(n >> 28))
    }
  }
  let provider = CGDataProvider(data: Data(data) as CFData)!
  let raw = CGImage(
    width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
  let jpeg = NSMutableData()
  let dest = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, raw, nil)
  CGImageDestinationFinalize(dest)
  return CGImage(
    jpegDataProviderSource: CGDataProvider(data: jpeg)!, decode: nil,
    shouldInterpolate: true, intent: .defaultIntent)!
}

func time(_ pdf: String, keep: String) throws {
  let count = try PdfPages.pageCount(pdf)
  let before = peakMB()
  let start = Date()
  var bytes = 0, slowest = 0.0, tenth = 0
  for i in 0..<count {
    let out = "\(keep)/\(i + 1).jpg"
    let began = Date()
    try PdfPages.render(pdf, index: i, to: out)
    slowest = max(slowest, Date().timeIntervalSince(began))
    bytes += (try FileManager.default.attributesOfItem(atPath: out)[.size] as? Int) ?? 0
    if i == min(9, count - 1) { tenth = peakMB() }
  }
  let took = Date().timeIntervalSince(start)
  print(String(
    format: "      %d pages in %.1f s, slowest %.2f s, %d MB of pictures; memory %d MB before, %d MB after 10 pages, %d MB at the end",
    count, took, slowest, bytes / 1_048_576, before, tenth, peakMB()))
  check(peakMB() - tenth < 150, "memory stays flat after the first pages")
}

// Each mode is a run of its own, so the memory one takes doesn't hide another's.
switch CommandLine.arguments.dropFirst(2).first {
case "--make-long":
  _ = makePDF("long.pdf", size: comic, pages: 200) { ctx, i in
    autoreleasepool { ctx.draw(scan(i % 20), in: CGRect(origin: .zero, size: comic)) }
  }
case "--time":
  let pdf = CommandLine.arguments[3]
  let size = (try FileManager.default.attributesOfItem(atPath: pdf)[.size] as? Int) ?? 0
  let keep = path("pictures-\(URL(fileURLWithPath: pdf).deletingPathExtension().lastPathComponent)")
  try FileManager.default.createDirectory(atPath: keep, withIntermediateDirectories: true)
  print("\n\(pdf), \(size / 1_048_576) MB\n      pictures in \(keep)")
  try time(pdf, keep: keep)
default:
  try checkPages()
}

if failures > 0 { print("\(failures) failed.") }
exit(failures == 0 ? 0 : 1)
