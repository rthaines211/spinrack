import SwiftUI
import WidgetKit

/// The comic read last, on the Home Screen and the Lock Screen. A tap opens it
/// at its page.
struct KeepReadingWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "KeepReading", provider: SnapshotProvider(daily: false)) { entry in
      KeepReadingView(entry: entry).leftToRight()
    }
    .configurationDisplayName("Keep reading")
    .description("Your comic and your page. A tap opens it right there.")
    .supportedFamilies([
      .systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline,
    ])
    .contentMarginsDisabled()
  }
}

struct KeepReadingView: View {
  let entry: SnapshotEntry
  @Environment(\.widgetFamily) private var family
  @Environment(\.colorScheme) private var scheme

  private var reading: Reading? { entry.snapshot.reading }
  private var paint: Paint? { scheme == .dark ? reading?.dark : reading?.light }
  private var fill: Color { paint.map { Color(hex: $0.fill) } ?? .shopYellow }
  private var on: Color { paint.map { Color(hex: $0.on) } ?? .shopInk }

  var body: some View {
    Group {
      switch family {
      case .systemMedium: medium
      case .systemLarge: large
      case .accessoryRectangular: rectangle.containerBackground(.clear, for: .widget)
      case .accessoryCircular: circle.containerBackground(.clear, for: .widget)
      case .accessoryInline: Text(inline).containerBackground(.clear, for: .widget)
      default: small
      }
    }
    .widgetURL(entry.url(reading?.url ?? "spinrack://library"))
    .says(said)
  }

  private var said: String {
    if entry.needsPro { return "Keep reading. Part of SpinRack Pro." }
    guard let reading else { return "SpinRack. Pick a comic to read." }
    return "Keep reading \(reading.title). \(at(reading))"
  }

  /// "Page 14 of 28, 8 min left".
  private func at(_ r: Reading) -> String { r.left.isEmpty ? r.place : "\(r.place), \(r.left)" }

  // MARK: Home Screen

  private var small: some View {
    Page(width: 155) { s in
      picture(s, w: s.w, h: 104, clip: s.ink.flat ? s.aboveCut(top: 82, cut: 17, band: 7, line: 2) : nil)
      if reading == nil { s.box(Rack(size: 62 * s.k, color: s.ink.tx), x: 47, y: 9, w: 62, h: 62) }
      s.cutBelow(top: 82, cut: 17, band: 7, line: 2, fill: fill)
      if entry.needsPro {
        s.stamp(x: 108, y: 56)
        s.big("Keep reading", 20, x: 14, y: s.h - 35)
        s.line("See Pro", 12.5, x: 14, y: s.h - 18)
      } else if let reading {
        title(s, reading, x: 14, y: s.h - 35, width: s.w - 28, sizes: 14...20)
        s.line(reading.place, 12.5, x: 14, y: s.h - 18)
      } else {
        s.big("Pick a comic", 20, x: 14, y: s.h - 34)
        s.line("Open Library", 12.5, x: 14, y: s.h - 17)
      }
    }
  }

  private var medium: some View {
    Page(width: 342) { s in
      picture(s, w: 150, h: s.h, clip: s.ink.flat ? s.besideCut(left: 106, cut: 30, band: 9, line: 2.5) : nil)
      if reading == nil { s.box(Rack(size: 92 * s.k, color: s.ink.tx), x: 14, y: 22, w: 92, h: 92) }
      s.cutBeside(left: 106, cut: 30, band: 9, line: 2.5, fill: fill)
      if entry.needsPro {
        s.stamp(x: 58, y: 84)
        s.big("Keep reading", 27, x: 144, y: 40, width: s.w - 158)
        s.line("Your comic, one tap away", 12.5, x: 144, y: 61)
        s.button("See Pro", x: 144, y: s.h - 54, w: s.w - 160, h: 38, size: 18, fill: .shopYellow, on: .shopInk)
      } else if let reading {
        title(s, reading, x: 144, y: 40, width: s.w - 158, sizes: 20...27, lines: 2)
        s.line(at(reading), 12.5, x: 144, y: titleEnd(s, reading) + 21)
        s.button(reading.button, x: 144, y: s.h - 54, w: s.w - 160, h: 38, size: 18, fill: fill, on: on)
      } else {
        s.big("Pick your", 27, x: 144, y: 40)
        s.big("first comic", 27, x: 144, y: 66)
        s.button("Open Library", x: 144, y: s.h - 54, w: s.w - 160, h: 38, size: 18, fill: fill, on: on)
      }
    }
  }

  private var large: some View {
    Page(width: 342) { s in
      // The picture takes what a taller widget gives.
      let top = s.h - 178
      picture(s, w: s.w, h: top + 42, clip: s.ink.flat ? s.aboveCut(top: top, cut: 38, band: 12, line: 3) : nil,
              align: .center)
      if reading == nil { s.box(Rack(size: 130 * s.k, color: s.ink.tx), x: 106, y: top / 2 - 62, w: 130, h: 130) }
      s.cutBelow(top: top, cut: 38, band: 12, line: 3, fill: fill)
      if entry.needsPro {
        s.stamp(x: s.w / 2, y: top / 2, size: 30)
        s.big("Keep reading", 37, x: 18, y: s.h - 96)
        s.line("Your comic, one tap away", 14.5, x: 18, y: s.h - 75)
        s.button("See Pro", x: 18, y: s.h - 62, w: s.w - 36, h: 44, size: 21, fill: .shopYellow, on: .shopInk, line: 3)
      } else if let reading {
        title(s, reading, x: 18, y: s.h - 96, width: s.w - 36, sizes: 22...37)
        s.line(at(reading), 14.5, x: 18, y: s.h - 75)
        s.button(reading.button, x: 18, y: s.h - 62, w: s.w - 36, h: 44, size: 21, fill: fill, on: on, line: 3)
      } else {
        s.big("Pick your first comic", 32, x: 18, y: s.h - 96, width: s.w - 36)
        s.line("It shows here while you read it", 14.5, x: 18, y: s.h - 75)
        s.button("Open Library", x: 18, y: s.h - 62, w: s.w - 36, h: 44, size: 21, fill: fill, on: on, line: 3)
      }
    }
  }

  @ViewBuilder private func picture(_ s: Sheet, w: CGFloat, h: CGFloat, clip: Poly?, align: Alignment = .top)
    -> some View
  {
    if let reading {
      s.cover(reading.cover, example: entry.example, x: 0, y: 0, w: w, h: h, align: align)
        .cutOut(clip)
    } else {
      s.box(Rectangle().fill(s.ink.s2), x: 0, y: 0, w: w, h: h).cutOut(clip)
    }
  }

  private func fitted(_ s: Sheet, _ r: Reading, width: CGFloat, sizes: ClosedRange<Int>, lines: Int)
    -> (size: CGFloat, lines: [String])
  {
    Letters.fit(r.name, r.issue, in: width, sizes: sizes, lines: lines, display: r.display)
  }

  @ViewBuilder private func title(
    _ s: Sheet, _ r: Reading, x: CGFloat, y: CGFloat, width: CGFloat, sizes: ClosedRange<Int>, lines: Int = 1
  ) -> some View {
    let fit = fitted(s, r, width: width, sizes: sizes, lines: lines)
    ForEach(Array(fit.lines.enumerated()), id: \.offset) { at, text in
      s.big(text, fit.size, x: x, y: y + CGFloat(at) * fit.size, width: width + 4, display: r.display)
    }
  }

  /// The baseline of the medium size's last line of title.
  private func titleEnd(_ s: Sheet, _ r: Reading) -> CGFloat {
    let fit = fitted(s, r, width: s.w - 158, sizes: 20...27, lines: 2)
    return 40 + CGFloat(fit.lines.count - 1) * fit.size
  }

  // MARK: Lock Screen

  private var inline: String {
    if entry.needsPro { return "SpinRack Pro: keep reading" }
    guard let reading else { return "Pick a comic" }
    return "\(reading.title), page \(reading.page)"
  }

  private var rectangle: some View {
    GeometryReader { box in
      VStack(alignment: .leading, spacing: 3) {
        if let reading {
          let fit = Letters.fit(
            reading.name, reading.issue, in: box.size.width, sizes: 15...21, display: reading.display)
          Text(fit.lines[0]).font(Letters.font(fit.size, display: reading.display)).kerning(fit.size * 0.025)
            .lineLimit(1)
            .widgetAccentable()
          Text(entry.needsPro ? "Example, tap for Pro" : reading.place)
            .font(.system(size: 13.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).opacity(0.88)
          Capsule().fill(.white.opacity(0.32)).frame(height: 8)
            .overlay(alignment: .leading) {
              Capsule().fill(.white).opacity(entry.needsPro ? 0.5 : 1)
                .frame(width: max(8, box.size.width * CGFloat(reading.fraction)))
            }
            .padding(.top, 3)
        } else {
          HStack(spacing: 7) {
            Image(systemName: "book").font(.system(size: 19, weight: .semibold))
            Text("Pick a comic").font(Letters.font(21)).kerning(0.5)
          }
          .widgetAccentable()
          Text("Open SpinRack to start").font(.system(size: 13, weight: .medium)).lineLimit(1).opacity(0.85)
        }
      }
      .frame(width: box.size.width, height: box.size.height, alignment: .leading)
    }
  }

  private var circle: some View {
    GeometryReader { box in
      let k = min(box.size.width, box.size.height) / 76
      ZStack {
        AccessoryWidgetBackground()
        if entry.needsPro {
          VStack(spacing: 0) {
            Rack(size: 36 * k, color: .white)
            Text("Pro").font(Letters.font(17 * k)).kerning(0.4)
          }
        } else if let reading {
          Circle().stroke(.white.opacity(0.32), lineWidth: 5.5 * k).padding(5.5 * k)
          Circle().trim(from: 0, to: CGFloat(reading.fraction))
            .stroke(.white, style: StrokeStyle(lineWidth: 5.5 * k, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(5.5 * k)
            .widgetAccentable()
          VStack(spacing: -1) {
            Text(verbatim: "\(reading.page)").font(Letters.font(28 * k)).minimumScaleFactor(0.6).lineLimit(1)
            Text("page").font(.system(size: 9.5 * k, weight: .semibold)).opacity(0.85)
          }
          .padding(.horizontal, 13 * k)
        } else {
          Image(systemName: "book").font(.system(size: 28 * k, weight: .semibold))
        }
      }
      .frame(width: box.size.width, height: box.size.height)
    }
  }
}
