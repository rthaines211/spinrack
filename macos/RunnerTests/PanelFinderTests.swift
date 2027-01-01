import CoreGraphics
import FlutterMacOS
import XCTest
@testable import SpinRack

/// Guided view's panel finder, on the comic LCS comes with: the model that is in the app, on
/// this Mac, has to find the panels it found before. The cutoff and the overlap are those of
/// lib/services/panel_detector.dart, which has its own tests for what follows (reading order).
final class PanelFinderTests: XCTestCase {
    /// Left, top, right, bottom in thousandths of the page.
    /// Looked at on the pages: the cover and the last page are one picture each, so nothing.
    private let known: [Int: [[Int]]] = [
        1: [[49, 0, 946, 317], [42, 333, 950, 634], [45, 662, 948, 960]],
        2: [[49, 0, 944, 307], [44, 323, 949, 614], [46, 658, 945, 979]],
    ]

    func testAPanelThatMovedIsNoticed() {
        let panel = CGRect(x: 0.045, y: 0.33, width: 0.9, height: 0.3)
        XCTAssertGreaterThan(Self.overlap(panel, panel.offsetBy(dx: 0.002, dy: 0.002)), 0.95)
        XCTAssertLessThan(Self.overlap(panel, panel.offsetBy(dx: 0, dy: 0.02)), 0.95)
        XCTAssertLessThan(Self.overlap(panel, panel.insetBy(dx: 0.03, dy: 0)), 0.95)
    }

    func testThePanelsOfTheSampleComic() throws {
        let file = try FileHandle(forReadingFrom: FinderTests.sample())
        defer { try? file.close() }
        let pages = ComicCover.pages(file), model = PanelModel()
        XCTAssertEqual(pages.count, 4)
        for (n, entry) in pages.enumerated() {
            let data = try XCTUnwrap(ComicCover.data(of: entry, in: file))
            let page = try XCTUnwrap(ComicCover.picture(data, side: 10_000))
            let out = model.detect(try Self.letterbox(page))
            let raw = try XCTUnwrap(out as? FlutterStandardTypedData, "page \(n): \(out)").data
            let found = Self.panels(raw.withUnsafeBytes { Array($0.bindMemory(to: Float32.self)) }, page: page)
            let boxes = "found \(found.map { [$0.minX, $0.minY, $0.maxX, $0.maxY].map { Int(($0 * 1000).rounded()) } })"
            let want = (known[n] ?? []).map { b in
                CGRect(x: b[0], y: b[1], width: b[2] - b[0], height: b[3] - b[1]).applying(.init(scaleX: 0.001, y: 0.001))
            }
            XCTAssertEqual(found.count, want.count, "page \(n): \(boxes)")
            for w in want {
                // 0.95: an edge may move by about a hundredth of the page.
                XCTAssertGreaterThan(found.map { Self.overlap($0, w) }.max() ?? 0, 0.95, "page \(n), \(w): \(boxes)")
            }
        }
    }

    /// The page at the top left of a grey square, as `letterbox` in panel_detector.dart makes it.
    private static func letterbox(_ page: CGImage) throws -> Data {
        let side = 640, k = CGFloat(side) / CGFloat(max(page.width, page.height))
        let w = CGFloat(page.width) * k, h = CGFloat(page.height) * k
        var data = Data(count: PanelModel.inputBytes)
        try data.withUnsafeMutableBytes { bytes in
            let c = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            c.setFillColor(CGColor(srgbRed: 114 / 255, green: 114 / 255, blue: 114 / 255, alpha: 1))
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            c.interpolationQuality = .medium
            c.draw(page, in: CGRect(x: 0, y: CGFloat(side) - h, width: w, height: h)) // it counts from the bottom
        }
        return data
    }

    /// As shares of the page.
    private static func panels(_ raw: [Float32], page: CGImage) -> [CGRect] {
        let longest = CGFloat(max(page.width, page.height)), whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        let sx = longest / 640 / CGFloat(page.width), sy = longest / 640 / CGFloat(page.height)
        let boxes = stride(from: 0, to: raw.count - 5, by: 6).compactMap { i -> (Float32, CGRect)? in
            let score = raw[i + 4] * raw[i + 5]
            guard score >= 0.4 else { return nil }
            let (x, y, w, h) = (CGFloat(raw[i]) * sx, CGFloat(raw[i + 1]) * sy, CGFloat(raw[i + 2]) * sx, CGFloat(raw[i + 3]) * sy)
            return (score, CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
        }.sorted { $0.0 > $1.0 }
        var kept: [CGRect] = []
        for (_, b) in boxes where kept.allSatisfy({ overlap($0, b) <= 0.45 }) { kept.append(b) }
        return kept.map { $0.intersection(whole) }.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        guard !i.isNull else { return 0 }
        let shared = i.width * i.height
        return shared / (a.width * a.height + b.width * b.height - shared)
    }
}
