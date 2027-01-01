import Compression
import Foundation
import ImageIO

/// The first page of a CBZ, for Finder's icon and Quick Look. Reads only the list at the end of
/// the file and that one page, so a comic on a network drive is quick too. Which page is first
/// goes by the same rules as the server's (archive/cbz.go and pageorder.go): change both.
enum ComicCover {
    /// More than a page ever takes: macOS gives a Quick Look extension little memory.
    static let largestPage = 100 << 20
    private static let largestList = 32 << 20

    struct Entry: Equatable {
        let name: [UInt8]
        let method: Int
        let packed, size, offset: Int
        let locked: Bool
    }

    /// nil when it isn't a comic that can be read.
    static func page(of file: URL) -> Data? {
        guard let f = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? f.close() }
        guard let first = pages(f).first else { return nil }
        return data(of: first, in: f)
    }

    /// The page as a picture no larger than `side` pixels, turned the way its camera says.
    static func picture(_ page: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(page as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(side, 1),
        ] as CFDictionary)
    }

    /// `picture` in `box`, as large as it goes.
    static func fit(_ picture: CGImage, in box: CGSize) -> CGSize {
        let w = CGFloat(picture.width), h = CGFloat(picture.height)
        guard w > 0, h > 0 else { return box }
        let k = min(box.width / w, box.height / h)
        return CGSize(width: max(1, (w * k).rounded()), height: max(1, (h * k).rounded()))
    }

    // MARK: the zip

    /// The pages in the order they are read.
    static func pages(_ f: FileHandle) -> [Entry] {
        (entries(f) ?? []).filter { isPage($0.name) }.sorted { comesFirst($0.name, $1.name) }
    }

    static func data(of e: Entry, in f: FileHandle) -> Data? {
        guard !e.locked, e.size > 0, e.size <= largestPage, e.packed > 0, e.packed <= largestPage,
              let head = read(f, at: e.offset, 30), number(head, 0, 4) == 0x0403_4b50 else { return nil }
        // The name and what follows it can be longer here than in the list.
        let start = e.offset + 30 + number(head, 26, 2) + number(head, 28, 2)
        guard let packed = read(f, at: start, e.packed) else { return nil }
        switch e.method {
        case 0: return packed.count == e.size ? packed : nil
        case 8: return inflate(packed, to: e.size)
        default: return nil
        }
    }

    private static func inflate(_ packed: Data, to size: Int) -> Data? {
        var out = Data(count: size)
        let n = out.withUnsafeMutableBytes { to in
            packed.withUnsafeBytes { from in
                compression_decode_buffer(to.bindMemory(to: UInt8.self).baseAddress!, size,
                                          from.bindMemory(to: UInt8.self).baseAddress!, packed.count, nil, COMPRESSION_ZLIB)
            }
        }
        return n == size ? out : nil
    }

    private static func entries(_ f: FileHandle) -> [Entry]? {
        guard let end = try? f.seekToEnd() else { return nil }
        let length = Int(end)
        // The end record is 22 bytes, and a comment of up to 65,535 can follow it.
        let tail = min(length, 22 + 65_535)
        guard tail >= 22, let last = read(f, at: length - tail, tail),
              let at = stride(from: tail - 22, through: 0, by: -1).first(where: {
                  number(last, $0, 4) == 0x0605_4b50 && $0 + 22 + number(last, $0 + 20, 2) <= tail
              }) else { return nil }
        let bytes = number(last, at + 12, 4), start = number(last, at + 16, 4)
        guard bytes <= largestList, start + bytes <= length, let list = read(f, at: start, bytes) else { return nil }
        var out: [Entry] = [], p = 0
        while p + 46 <= list.count, number(list, p, 4) == 0x0201_4b50 {
            let name = number(list, p + 28, 2), next = p + 46 + name + number(list, p + 30, 2) + number(list, p + 32, 2)
            guard p + 46 + name <= list.count else { break }
            out.append(Entry(name: [UInt8](list[p + 46 ..< p + 46 + name]), method: number(list, p + 10, 2),
                             packed: number(list, p + 20, 4), size: number(list, p + 24, 4),
                             offset: number(list, p + 42, 4), locked: number(list, p + 8, 2) & 1 == 1))
            p = next
        }
        return out
    }

    /// Exactly `n` bytes, or nil.
    private static func read(_ f: FileHandle, at: Int, _ n: Int) -> Data? {
        guard at >= 0, n >= 0, (try? f.seek(toOffset: UInt64(at))) != nil else { return nil }
        if n == 0 { return Data() }
        guard let d = try? f.read(upToCount: n), d.count == n else { return nil }
        return Data(d) // counted from 0
    }

    private static func number(_ d: Data, _ at: Int, _ bytes: Int) -> Int {
        (0..<bytes).reduce(0) { $0 | Int(d[at + $1]) << (8 * $1) }
    }

    // MARK: which page is first

    private static let endings = [".jpg", ".jpeg", ".jfif", ".jpe", ".png", ".gif", ".webp", ".avif", ".jxl", ".bmp",
                                  ".tif", ".tiff", ".heic", ".heif"]

    static func isPage(_ name: [UInt8]) -> Bool {
        let parts = name.split { $0 == slash || $0 == backslash }.map { String(decoding: $0, as: UTF8.self).lowercased() }
        guard let last = parts.last, name.last != slash, !last.hasPrefix("._"), !parts.contains("__macosx") else { return false }
        return endings.contains { last.hasSuffix($0) && last.count > $0.count }
    }

    /// Numbers count as numbers, and a page named cover goes before the ones beside it.
    static func comesFirst(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        let x = key(a), y = key(b)
        if less(x, y) { return true }
        return !less(y, x) && x.lexicographicallyPrecedes(y)
    }

    private static let slash = UInt8(ascii: "/"), backslash = UInt8(ascii: "\\")
    private static let cover = try! NSRegularExpression(pattern: #"(?i)(?:^|[^\p{L}])((?:front[ ._-]?)?cover)$"#)

    private static func key(_ name: [UInt8]) -> [UInt8] {
        let base = (name.lastIndex { $0 == slash || $0 == backslash } ?? -1) + 1
        let stem = name[base...].lastIndex(of: UInt8(ascii: ".")) ?? name.count
        // A name in another alphabet's old encoding isn't UTF-8; then it has no "cover" either.
        guard let text = String(bytes: name[base..<stem], encoding: .utf8),
              let m = cover.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let word = Range(m.range(at: 1), in: text) else { return name }
        let at = base + text[..<word.lowerBound].utf8.count
        return name[..<at] + [0] + name[at...]
    }

    private static func less(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        func digit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
        func lower(_ c: UInt8) -> UInt8 { c >= 65 && c <= 90 ? c + 32 : c }
        func run(_ s: [UInt8], _ i: inout Int) -> ArraySlice<UInt8> {
            let from = i
            while i < s.count, digit(s[i]) { i += 1 }
            return s[from..<i]
        }
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if digit(a[i]), digit(b[j]) {
                let m = run(a, &i), n = run(b, &j)
                let x = m.drop { $0 == 48 }, y = n.drop { $0 == 48 }
                if x.count != y.count { return x.count < y.count }
                if !x.elementsEqual(y) { return x.lexicographicallyPrecedes(y) }
                if m.count != n.count { return m.count > n.count }
                continue
            }
            let x = lower(a[i]), y = lower(b[j])
            if x != y { return x < y }
            i += 1
            j += 1
        }
        return a.count - i < b.count - j
    }
}
