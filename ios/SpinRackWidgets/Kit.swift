import ImageIO
import SwiftUI
import UIKit
import WidgetKit

// The parts of look D, as the widgets need them. Everything is placed in the
// drawing's own points (155, 342 or 715.5 wide) and scaled to the size iOS
// gives, which differs by device.

extension Color {
  /// "RRGGBB". Shop yellow for anything else.
  init(hex: String) {
    let n = hex.count == 6 ? UInt32(hex, radix: 16) ?? 0xE9B44C : 0xE9B44C
    self.init(
      .sRGB,
      red: Double((n >> 16) & 0xFF) / 255,
      green: Double((n >> 8) & 0xFF) / 255,
      blue: Double(n & 0xFF) / 255)
  }

  static let shopYellow = Color(hex: "E9B44C")
  static let shopInk = Color(hex: "111111")
}

/// White Paper and Night Page, or one color: a clear or tinted Home Screen and
/// the Lock Screen keep only how solid each part is.
struct Scheme {
  let flat: Bool
  let bg: Color, tx: Color, t2: Color, line: Color, s2: Color, s3: Color

  init(_ scheme: ColorScheme, flat: Bool) {
    self.flat = flat
    if flat {
      bg = .clear
      tx = .white
      t2 = .white.opacity(0.85)
      line = .white
      s2 = .white.opacity(0.2)
      s3 = .white.opacity(0.3)
    } else if scheme == .dark {
      bg = Color(hex: "0C0C0F")
      tx = Color(hex: "F4F1E8")
      t2 = Color(hex: "ABA9A4")
      line = Color(hex: "F4F1E8")
      s2 = Color(hex: "212126")
      s3 = Color(hex: "34343A")
    } else {
      bg = .white
      tx = Color(hex: "111111")
      t2 = Color(hex: "55555A")
      line = Color(hex: "111111")
      s2 = Color(hex: "ECECEE")
      s3 = Color(hex: "D9D9DC")
    }
  }
}

/// Bangers, the letters of look D, or heavy system letters for a title it
/// doesn't have all of.
enum Letters {
  static let name = "Bangers-Regular"

  static func font(_ size: CGFloat, display: Bool = true) -> Font {
    display ? .custom(name, fixedSize: size) : .system(size: size * 0.8, weight: .heavy)
  }

  static func width(_ text: String, _ size: CGFloat, display: Bool = true) -> CGFloat {
    let font = display ? UIFont(name: name, size: size) : nil
    let used = font ?? UIFont.systemFont(ofSize: size * 0.8, weight: .heavy)
    return ceil((text as NSString).size(withAttributes: [.font: used, .kern: size * 0.025]).width)
  }

  /// `name` and `issue` in `width`: smaller first, then on two lines when there
  /// is room for them, then shortened. The number always stays.
  static func fit(
    _ name: String, _ issue: String, in width: CGFloat, sizes: ClosedRange<Int>, lines: Int = 1,
    display: Bool = true
  ) -> (size: CGFloat, lines: [String]) {
    let full = issue.isEmpty ? name : "\(name) \(issue)"
    for size in sizes.reversed() where self.width(full, CGFloat(size), display: display) <= width {
      return (CGFloat(size), [full])
    }
    let size = CGFloat(sizes.lowerBound)
    func wide(_ text: String) -> CGFloat { self.width(text, size, display: display) }
    func short(_ text: String, _ end: String) -> String {
      let tail = end.isEmpty ? "" : " \(end)"
      if wide(text + tail) <= width { return text + tail }
      var cut = text
      while !cut.isEmpty, wide(cut + "…" + tail) > width { cut.removeLast() }
      return cut.trimmingCharacters(in: .whitespaces) + "…" + tail
    }
    let words = name.split(separator: " ").map(String.init)
    if lines > 1, words.count > 1 {
      // Where the longer of the two lines is shortest.
      let splits = (1..<words.count).map { at in
        (words[..<at].joined(separator: " "), words[at...].joined(separator: " "))
      }
      let best = splits.min { a, b in
        max(wide(a.0), wide("\(a.1) \(issue)")) < max(wide(b.0), wide("\(b.1) \(issue)"))
      }!
      return (size, [short(best.0, ""), short(best.1, issue)])
    }
    return (size, [short(name, issue)])
  }
}

struct Poly: Shape {
  let points: [CGPoint]
  func path(in rect: CGRect) -> Path {
    Path { p in
      p.addLines(points)
      p.closeSubpath()
    }
  }
}

/// A widget's page: `w` by `h` of the drawing's points, each `k` of the screen's.
struct Sheet {
  let k: CGFloat, w: CGFloat, h: CGFloat
  let ink: Scheme

  init(_ size: CGSize, width: CGFloat, ink: Scheme) {
    // Never nothing: iOS can ask before it knows the size.
    k = max(size.width, 1) / width
    w = width
    h = size.height / k
    self.ink = ink
  }

  func poly(_ points: [(CGFloat, CGFloat)]) -> Poly {
    Poly(points: points.map { CGPoint(x: $0.0 * k, y: $0.1 * k) })
  }

  /// Letters with their baseline at `y`.
  func big(
    _ text: String, _ size: CGFloat, x: CGFloat, y: CGFloat, color: Color? = nil,
    width: CGFloat? = nil, align: Alignment = .leading, display: Bool = true
  ) -> some View {
    Text(text)
      .font(Letters.font(size * k, display: display))
      .kerning(size * 0.025 * k)
      .foregroundStyle(color ?? ink.tx)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .frame(width: (width ?? w - x) * k, alignment: align)
      .placed(x: x * k, baseline: y * k)
  }

  /// A line in the system's letters with its baseline at `y`.
  func line(
    _ text: String, _ size: CGFloat, x: CGFloat, y: CGFloat, color: Color? = nil,
    weight: Font.Weight = .medium, width: CGFloat? = nil, align: Alignment = .leading
  ) -> some View {
    Text(text)
      .font(.system(size: size * k, weight: weight))
      .foregroundStyle(color ?? ink.t2)
      .lineLimit(1)
      .minimumScaleFactor(0.75)
      .frame(width: (width ?? w - x - 12) * k, alignment: align)
      .placed(x: x * k, baseline: y * k)
  }

  func box<V: View>(_ view: V, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, align: Alignment = .center)
    -> some View
  {
    view.frame(width: max(w, 0) * k, height: max(h, 0) * k, alignment: align)
      .placed(x: x * k, y: y * k)
  }

  /// A cover that fills the box, cropped.
  func cover(
    _ name: String?, example: Bool, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
    align: Alignment = .center
  ) -> some View {
    box(
      CoverPicture(name: name, example: example, width: w * k, empty: ink.s3)
        .frame(width: w * k, height: h * k, alignment: align)
        .clipped(),
      x: x, y: y, w: w, h: h)
  }

  /// The slanted edge under a picture: its Stripe, and the page below.
  @ViewBuilder func cutBelow(top: CGFloat, cut: CGFloat, band: CGFloat, line: CGFloat, fill: Color) -> some View {
    if ink.flat {
      poly([(0, top + cut - line - band), (w, top - line - band), (w, top - line), (0, top + cut - line)])
        .fill(.white).widgetAccentable()
    } else {
      below(top, cut, band + 2 * line).fill(ink.line)
      below(top, cut, line + band).fill(fill)
      below(top, cut, line).fill(ink.line)
      below(top, cut, 0).fill(ink.bg)
    }
  }

  private func below(_ top: CGFloat, _ cut: CGFloat, _ o: CGFloat) -> Poly {
    poly([(0, top + cut - o), (w, top - o), (w, h), (0, h)])
  }

  private func beside(_ left: CGFloat, _ cut: CGFloat, _ o: CGFloat) -> Poly {
    poly([(left + cut - o, 0), (w, 0), (w, h), (left - o, h)])
  }

  /// What a picture above `cutBelow` keeps when nothing is drawn over it.
  func aboveCut(top: CGFloat, cut: CGFloat, band: CGFloat, line: CGFloat) -> Poly {
    let o = band + 2 * line + 1
    return poly([(0, 0), (w, 0), (w, top - o), (0, top + cut - o)])
  }

  /// The same edge beside a picture.
  @ViewBuilder func cutBeside(left: CGFloat, cut: CGFloat, band: CGFloat, line: CGFloat, fill: Color) -> some View {
    if ink.flat {
      poly([(left + cut - line - band, 0), (left + cut - line, 0), (left - line, h), (left - line - band, h)])
        .fill(.white).widgetAccentable()
    } else {
      beside(left, cut, band + 2 * line).fill(ink.line)
      beside(left, cut, line + band).fill(fill)
      beside(left, cut, line).fill(ink.line)
      beside(left, cut, 0).fill(ink.bg)
    }
  }

  func besideCut(left: CGFloat, cut: CGFloat, band: CGFloat, line: CGFloat) -> Poly {
    let o = band + 2 * line + 1
    return poly([(0, 0), (left + cut - o, 0), (left - o, h), (0, h)])
  }

  /// Looks like the app's main button. The whole widget is what is tapped.
  @ViewBuilder func button(
    _ label: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, size: CGFloat, fill: Color, on: Color,
    line: CGFloat = 2.5
  ) -> some View {
    if ink.flat {
      box(Rectangle().strokeBorder(.white, lineWidth: line * k), x: x, y: y, w: w, h: h).widgetAccentable()
    } else {
      box(Rectangle().fill(ink.line), x: x, y: y, w: w, h: h)
      box(Rectangle().fill(fill), x: x + line, y: y + line, w: w - 2 * line, h: h - 2 * line)
    }
    big(label, size, x: x + h * 0.36, y: y + h / 2 + size * 0.36, color: ink.flat ? .white : on, width: w - h * 1.4)
    arrow(tip: x + w - h * 0.36, y: y + h / 2, size: size * 0.62, color: ink.flat ? .white : on)
  }

  func arrow(tip x: CGFloat, y: CGFloat, size z: CGFloat, color: Color) -> some View {
    Path { p in
      p.move(to: CGPoint(x: (x - z) * k, y: y * k))
      p.addLine(to: CGPoint(x: x * k, y: y * k))
      p.move(to: CGPoint(x: (x - z * 0.42) * k, y: (y - z * 0.42) * k))
      p.addLine(to: CGPoint(x: x * k, y: y * k))
      p.addLine(to: CGPoint(x: (x - z * 0.42) * k, y: (y + z * 0.42) * k))
    }
    .stroke(color, style: StrokeStyle(lineWidth: z * 0.17 * k, lineCap: .round, lineJoin: .miter))
  }

  /// Letters on a small plate. In one color the plate is solid and the letters
  /// are cut out of it.
  @ViewBuilder func plate(
    _ text: String, size: CGFloat, shape: Poly, letters: CGPoint, width: CGFloat, align: Alignment = .leading,
    fill: Color, on: Color = .shopInk, line: CGFloat
  ) -> some View {
    let label = big(text, size, x: letters.x, y: letters.y, color: on, width: width, align: align)
    if ink.flat {
      ZStack(alignment: .topLeading) {
        page
        shape.fill(.white)
        label.blendMode(.destinationOut)
      }
      .placed(x: 0, y: 0)
      .compositingGroup()
    } else {
      shape.fill(fill)
      shape.stroke(Color.shopInk, lineWidth: line * k)
      label
    }
  }

  /// "Example", stamped across what isn't the reader's own.
  func stamp(x: CGFloat, y: CGFloat, size: CGFloat = 17) -> some View {
    Text("Example")
      .font(Letters.font(size * k))
      .kerning(size * 0.025 * k)
      .foregroundStyle(Color(hex: "A61B1B"))
      .blendMode(ink.flat ? .destinationOut : .normal)
      .padding(.horizontal, size * 0.55 * k)
      .padding(.vertical, size * 0.15 * k)
      .background(Color.white)
      .overlay(Rectangle().strokeBorder(ink.flat ? Color.white : Color.shopInk, lineWidth: 2 * k))
      .compositingGroup()
      .rotationEffect(.degrees(-8))
      .fixedSize()
      .frame(width: 0, height: 0)
      .placed(x: x * k, y: y * k)
  }

  /// Keeps a layer the size of the page, so that what is on it is placed right.
  var page: some View { Color.clear.frame(width: w * k, height: h * k) }
}

extension View {
  /// The widgets are in English and placed from the left, also on an iPhone set
  /// to Arabic or Hebrew.
  func leftToRight() -> some View { environment(\.layoutDirection, .leftToRight) }
}

/// Where a part goes, for a stack that lines up its `.topLeading`. A stack takes
/// these over from what is in it, so one inside another needs its own.
extension View {
  func placed(x: CGFloat, y: CGFloat) -> some View {
    alignmentGuide(.leading) { _ in -x }.alignmentGuide(.top) { _ in -y }
  }

  func placed(x: CGFloat, baseline y: CGFloat) -> some View {
    alignmentGuide(.leading) { _ in -x }.alignmentGuide(.top) { $0[.firstTextBaseline] - y }
  }
}

/// Lays a widget out on its `Sheet`, on the page's color.
struct Page<Content: View>: View {
  let width: CGFloat
  @ViewBuilder let content: (Sheet) -> Content
  @Environment(\.colorScheme) private var scheme
  @Environment(\.widgetRenderingMode) private var mode

  var body: some View {
    let ink = Scheme(scheme, flat: mode != .fullColor)
    GeometryReader { box in
      let sheet = Sheet(box.size, width: width, ink: ink)
      ZStack(alignment: .topLeading) {
        // The square on the iPad's Lock Screen has no page of its own.
        if mode == .vibrant { ContainerRelativeShape().fill(.white.opacity(0.17)) }
        sheet.page
        content(sheet)
      }
      .placed(x: 0, y: 0)
      .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
    }
    .containerBackground(for: .widget) { ink.bg }
  }
}

extension Image {
  /// Covers keep their colors on a clear or tinted Home Screen. iOS 17 has
  /// neither, nor the modifier.
  @ViewBuilder func inFullColor() -> some View {
    if #available(iOS 18.0, *) { widgetAccentedRenderingMode(.fullColor) } else { self }
  }
}

struct CoverPicture: View {
  let name: String?
  let example: Bool
  /// In points, to load no more than is drawn: a widget may hold only so much.
  let width: CGFloat
  let empty: Color

  var body: some View {
    if let picture {
      Image(uiImage: picture)
        .resizable()
        .inFullColor()
        .aspectRatio(contentMode: .fill)
    } else {
      empty
    }
  }

  private var picture: UIImage? {
    guard let name, let file = Shared.cover(name, example: example),
          let source = CGImageSourceCreateWithURL(file as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // A cover is about one and a half times as tall as it is wide.
            kCGImageSourceThumbnailMaxPixelSize: max(120, width * 3 * 1.55),
          ] as [CFString: Any] as CFDictionary)
    else { return nil }
    return UIImage(cgImage: image)
  }
}

/// The spinner rack, from the brand mark (`tools/make_spinrack_icons.py`).
struct Rack: View {
  let size: CGFloat
  let color: Color

  var body: some View {
    let k = size / 120
    ZStack(alignment: .topLeading) {
      Path { p in
        p.move(to: CGPoint(x: 60 * k, y: 6 * k))
        p.addLine(to: CGPoint(x: 60 * k, y: 112 * k))
      }
      .stroke(color, style: StrokeStyle(lineWidth: 4.5 * k, lineCap: .round))
      Path(ellipseIn: CGRect(x: 56.5 * k, y: 2.5 * k, width: 7 * k, height: 7 * k)).fill(color)
      ForEach(0..<3, id: \.self) { shelf in
        let y = CGFloat(shelf) * 29
        books([(27.55, 4.95, 22), (87.5, 4.95, 22)], y, k).fill(color.opacity(0.22))
        books([(37, 9, 24), (74, 9, 24)], y, k).fill(color.opacity(0.5))
        Path(roundedRect: CGRect(x: 50 * k, y: (12 + y) * k, width: 20 * k, height: 27 * k), cornerRadius: 2 * k)
          .fill(color)
        Path { p in
          p.move(to: CGPoint(x: 24 * k, y: (33 + y) * k))
          p.addQuadCurve(to: CGPoint(x: 96 * k, y: (33 + y) * k), control: CGPoint(x: 60 * k, y: (43 + y) * k))
        }
        .stroke(color, style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
      }
    }
    .frame(width: size, height: size, alignment: .topLeading)
  }

  private func books(_ books: [(CGFloat, CGFloat, CGFloat)], _ y: CGFloat, _ k: CGFloat) -> Path {
    Path { p in
      for (x, w, h) in books {
        p.addRoundedRect(
          in: CGRect(x: x * k, y: (38 + y - h) * k, width: w * k, height: h * k),
          cornerSize: CGSize(width: 1.5 * k, height: 1.5 * k))
      }
    }
  }
}

extension View {
  /// One thing to VoiceOver, as it is one thing to tap.
  func says(_ text: String) -> some View {
    accessibilityElement(children: .ignore).accessibilityLabel(text)
  }

  @ViewBuilder func cutOut(_ shape: Poly?) -> some View {
    if let shape { clipShape(shape) } else { self }
  }
}
