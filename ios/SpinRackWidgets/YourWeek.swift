import SwiftUI
import WidgetKit

/// The last seven days as Stats draws them: a comic page with a panel a day.
struct YourWeekWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "YourWeek", provider: SnapshotProvider(daily: true)) { entry in
      YourWeekView(entry: entry).leftToRight()
    }
    .configurationDisplayName("Your week")
    .description("Pages and days in a row, as a comic page.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    .contentMarginsDisabled()
  }
}

struct YourWeekView: View {
  let entry: SnapshotEntry
  @Environment(\.widgetFamily) private var family

  private var day: Day? { entry.day }
  private var fill: Color { entry.snapshot.accent.map { Color(hex: $0.fill) } ?? .shopYellow }
  private var blank: Bool { (day?.pages ?? 0) == 0 }

  var body: some View {
    Group {
      switch family {
      case .systemMedium: medium
      case .systemLarge: large
      default: small
      }
    }
    .widgetURL(entry.url("spinrack://stats"))
    .says(said)
  }

  private var said: String {
    if entry.needsPro { return "Your week in comics. Part of SpinRack Pro." }
    guard let day, !blank else { return "Your week. Nothing read in the last 7 days." }
    return "Your week. \(day.pagesText) in the last 7 days. \(day.streakTitle)."
  }

  private var small: some View {
    Page(width: 155) { s in
      Group {
        s.big("\(day?.pages ?? 0)", 44, x: 14, y: 50, width: s.w - 28)
        s.line((day?.pages ?? 0) == 1 ? "page in 7 days" : "pages in 7 days", 12.5, x: 14, y: 67)
      }
      .opacity(entry.needsPro ? 0.35 : 1)
      s.cutBelow(top: 82, cut: 13, band: 6, line: 2, fill: fill)
      if entry.needsPro {
        s.stamp(x: 104, y: 40)
        s.big("Your week", 24, x: 14, y: s.h - 30, width: s.w - 28)
        s.line("See Pro", 12.5, x: 14, y: s.h - 13)
      } else {
        s.big(day?.streakDays ?? "0 days", 26, x: 14, y: s.h - 29, width: s.w - 28)
        s.line("in a row", 12.5, x: 14, y: s.h - 13)
      }
    }
  }

  private var medium: some View {
    Page(width: 342) { s in
      if entry.needsPro {
        s.big("See your week", 23, x: 16, y: 41, width: 160)
        s.big("in comics", 23, x: 16, y: 64, width: 160)
        s.button("See Pro", x: 16, y: s.h - 54, w: 146, h: 38, size: 18, fill: .shopYellow, on: .shopInk)
        bars(s, x: 182, y: 20, w: s.w - 198, h: s.h - 34).opacity(0.35)
        s.stamp(x: 256, y: 58)
      } else if blank {
        s.big("Your page", 27, x: 16, y: 43, width: 146)
        s.big("is blank", 27, x: 16, y: 69, width: 146)
        s.line("Read a few pages", 12.5, x: 16, y: s.h - 43, width: 146)
        s.line("to fill it in.", 12.5, x: 16, y: s.h - 27, width: 146)
        bars(s, x: 166, y: 20, w: s.w - 182, h: s.h - 34)
      } else if let day {
        s.big(day.pagesText, 31, x: 16, y: 43, width: 142)
        s.line("in the last 7 days", 12.5, x: 16, y: 61, width: 142)
        s.big(day.streakDays, 31, x: 16, y: s.h - 45, width: 142)
        s.line(day.streakLine, 12.5, x: 16, y: s.h - 27, width: 142)
        bars(s, x: 166, y: 20, w: s.w - 182, h: s.h - 34)
      }
    }
  }

  private var large: some View {
    Page(width: 342) { s in
      let top = s.h - 68
      if let day, !blank {
        ComicPage(s: s, rows: day.rows, example: entry.example, x: 14, y: 14, w: s.w - 28, h: top - 36)
          .opacity(entry.needsPro ? 0.45 : 1)
      } else {
        blankPage(s, h: top - 36)
      }
      if entry.needsPro {
        s.stamp(x: s.w / 2, y: top / 2, size: 30)
        s.button("See Pro", x: 16, y: s.h - 58, w: s.w - 32, h: 42, size: 20, fill: .shopYellow, on: .shopInk)
      } else {
        s.cutBelow(top: top, cut: 15, band: 7, line: 2, fill: fill)
        s.big(day?.pagesText ?? "0 pages", 27, x: 16, y: s.h - 26, width: 170)
        s.line(blank ? "last 7 days" : "last 7 days, \(day?.time ?? "")", 11.5, x: 16, y: s.h - 11, width: 170)
        s.big(day?.streakDays ?? "0 days", 27, x: 186, y: s.h - 26, width: s.w - 202, align: .trailing)
        s.line("in a row", 11.5, x: 186, y: s.h - 11, width: s.w - 202, align: .trailing)
      }
    }
  }

  @ViewBuilder private func blankPage(_ s: Sheet, h: CGFloat) -> some View {
    s.box(
      Rectangle().strokeBorder(s.ink.t2, style: StrokeStyle(lineWidth: 2 * s.k, dash: [7 * s.k, 5 * s.k])),
      x: 14, y: 14, w: s.w - 28, h: h)
    s.big("Your page is blank", 27, x: 14, y: 14 + h / 2, width: s.w - 28, align: .center)
    s.line("Read a few pages to fill it in.", 13, x: 14, y: 36 + h / 2, width: s.w - 28, align: .center)
  }

  private func bars(_ s: Sheet, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> some View {
    let bars = day?.bars ?? []
    let gap: CGFloat = 7
    let wide = (w - gap * CGFloat(max(bars.count, 1) - 1)) / CGFloat(max(bars.count, 1))
    let most = CGFloat(max(bars.map(\.pages).max() ?? 1, 1))
    return ZStack(alignment: .topLeading) {
      s.page
      ForEach(Array(bars.enumerated()), id: \.offset) { at, bar in
        let left = x + CGFloat(at) * (wide + gap)
        let tall = max(4, (h - 17) * CGFloat(bar.pages) / most)
        let last = at == bars.count - 1
        s.box(Rectangle().fill(s.ink.line), x: left, y: y + h - 17 - tall, w: wide, h: tall)
        if tall > 5, !s.ink.flat {
          s.box(Rectangle().fill(fill), x: left + 2, y: y + h - 15 - tall, w: wide - 4, h: tall - 4)
        }
        s.line(
          bar.day, 11.5, x: left - 3, y: y + h - 3, color: last ? s.ink.tx : s.ink.t2,
          weight: last ? .bold : .medium, width: wide + 6, align: .center)
      }
    }
    .placed(x: 0, y: 0)
  }
}

/// The leaning panels of Stats (`look_stats.dart`): a row is taller the more
/// was read in it, and a panel wider.
struct ComicPage: View {
  let s: Sheet
  let rows: [Row]
  let example: Bool
  let x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat

  private let gap: CGFloat = 6
  private let lean: CGFloat = 13

  private struct Placed: Identifiable {
    let id: Int
    let panel: Panel
    let x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat
    /// How far its left and right edges lean.
    let l: CGFloat, r: CGFloat
  }

  private var placed: [Placed] {
    let weights = rows.reduce(0) { $0 + $1.weight }
    let height = h - gap * CGFloat(rows.count - 1)
    var out: [Placed] = []
    var top = y
    for row in rows {
      let tall = height * CGFloat(row.weight / max(weights, 1))
      var before: CGFloat = 0
      for (at, panel) in row.panels.enumerated() {
        let last = at == row.panels.count - 1
        let left = at == 0 ? x : x + before * w - lean / 2 + gap / 2
        before += CGFloat(panel.share)
        let right = last ? x + w : x + before * w + lean / 2 - gap / 2
        out.append(
          Placed(
            id: out.count, panel: panel, x: left, y: top, w: right - left, h: tall,
            l: at == 0 ? 0 : lean, r: last ? 0 : lean))
      }
      top += tall + gap
    }
    return out
  }

  var body: some View {
    // Many short rows get smaller letters.
    let small = rows.count > 3
    ZStack(alignment: .topLeading) {
      s.page
      ForEach(placed) { p in
        if s.ink.flat {
          edge(p, 1.2).stroke(.white, lineWidth: 2.4 * s.k)
        } else {
          edge(p, 0).fill(s.ink.line)
        }
        s.cover(p.panel.cover, example: example, x: p.x, y: p.y, w: p.w, h: p.h)
          .clipShape(within(p, 2.4))
        tag(p, small ? 11 : 14)
        number(p, small ? 19 : 26)
      }
    }
    .placed(x: 0, y: 0)
  }

  /// A panel's outline on the page, `i` inside its edge.
  private func edge(_ p: Placed, _ i: CGFloat) -> Poly {
    s.poly([
      (p.x + p.l + i, p.y + i), (p.x + p.w - i, p.y + i), (p.x + p.w - p.r - i, p.y + p.h - i), (p.x + i, p.y + p.h - i),
    ])
  }

  /// The same, on the panel's own picture.
  private func within(_ p: Placed, _ i: CGFloat) -> Poly {
    s.poly([(p.l + i, i), (p.w - i, i), (p.w - p.r - i, p.h - i), (i, p.h - i)])
  }

  private func tag(_ p: Placed, _ size: CGFloat) -> some View {
    // The short name where the long one would run into the number or the edge.
    let room = p.w - p.l - p.r - 6
    let text = Letters.width(p.panel.label, size) + 13 <= room ? p.panel.label : p.panel.short
    let wide = Letters.width(text, size) + 13
    let tall = size * 1.32
    let x = p.x + p.l
    return s.plate(
      text, size: size, shape: s.poly([(x, p.y), (x + wide, p.y), (x + wide, p.y + tall), (x, p.y + tall)]),
      letters: CGPoint(x: x + 6.5, y: p.y + tall * 0.77), width: wide - 6, fill: .shopYellow, line: 1.7)
  }

  private func number(_ p: Placed, _ size: CGFloat) -> some View {
    let text = "\(p.panel.pages)"
    let wide = Letters.width(text, size) + size * 0.42 + 8
    let tall = size * 1.02 + 3
    let right = p.x + p.w - p.r - (p.r == 0 ? 0 : 1)
    let bottom = p.y + p.h
    return s.plate(
      text, size: size,
      shape: s.poly([
        (right - wide + tall * 0.22, bottom - tall), (right, bottom - tall), (right, bottom), (right - wide, bottom),
      ]),
      letters: CGPoint(x: right - wide, y: bottom - tall * 0.17), width: wide - 5, align: .trailing, fill: .white,
      line: 2.4)
  }
}

/// Days in a row, on the Lock Screen. Only the count: no comic is named.
struct StreakWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Streak", provider: SnapshotProvider(daily: true)) { entry in
      StreakView(entry: entry).leftToRight()
    }
    .configurationDisplayName("Streak")
    .description("Your days in a row, with a circle for each day.")
    .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
  }
}

struct StreakView: View {
  let entry: SnapshotEntry
  @Environment(\.widgetFamily) private var family

  private var day: Day? { entry.day }

  var body: some View {
    Group {
      switch family {
      case .accessoryCircular: circle.containerBackground(.clear, for: .widget)
      case .accessoryInline:
        Text(entry.needsPro ? "SpinRack Pro: your streak" : day?.streakTitle ?? "Start a streak")
          .containerBackground(.clear, for: .widget)
      default: rectangle.containerBackground(.clear, for: .widget)
      }
    }
    .widgetURL(entry.url("spinrack://stats"))
    .says(entry.needsPro ? "Your reading streak. Part of SpinRack Pro." : day?.streakTitle ?? "Start a streak")
  }

  private var rectangle: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(day?.streakTitle ?? "Start a streak")
        .font(Letters.font(21)).kerning(0.5).lineLimit(1).minimumScaleFactor(0.7)
        .widgetAccentable()
      HStack(spacing: 0) {
        ForEach(Array((day?.bars ?? []).enumerated()), id: \.offset) { at, bar in
          let last = at == (day?.bars.count ?? 0) - 1
          VStack(spacing: 2) {
            Image(systemName: bar.pages > 0 ? "checkmark.circle.fill" : "circle")
              .font(.system(size: 15, weight: .medium))
              .opacity(bar.pages > 0 || last ? 1 : 0.55)
            if !entry.needsPro {
              Text(bar.day).font(.system(size: 11, weight: last ? .bold : .medium)).opacity(last ? 1 : 0.85)
            }
          }
          .frame(maxWidth: .infinity)
        }
      }
      .opacity(entry.needsPro ? 0.5 : 1)
      if entry.needsPro {
        Text("Example, tap for Pro").font(.system(size: 13, weight: .medium)).lineLimit(1).opacity(0.88)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private var circle: some View {
    GeometryReader { box in
      let k = min(box.size.width, box.size.height) / 76
      ZStack {
        AccessoryWidgetBackground()
        if entry.needsPro {
          VStack(spacing: 0) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 26 * k, weight: .medium))
            Text("Pro").font(Letters.font(19 * k)).kerning(0.4)
          }
        } else {
          VStack(spacing: -2) {
            Text(verbatim: "\(day?.streak ?? 0)").font(Letters.font(40 * k)).lineLimit(1).minimumScaleFactor(0.5)
              .widgetAccentable()
            Text(day?.streak == 1 ? "day" : "days").font(.system(size: 11 * k, weight: .semibold)).opacity(0.88)
          }
          .padding(.horizontal, 10 * k)
        }
      }
      .frame(width: box.size.width, height: box.size.height)
    }
  }
}
