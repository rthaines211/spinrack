import SwiftUI
import WidgetKit

/// New series nobody has started, newest first. A tap on a cover opens it. The
/// smallest size has the newest one only.
struct JustAddedWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "JustAdded", provider: SnapshotProvider(daily: false)) { entry in
      JustAddedView(entry: entry).leftToRight()
    }
    .configurationDisplayName("Just added")
    .description("New comics in your library. It updates when you open SpinRack.")
    // The widest is for iPad only; iPhone leaves it out by itself.
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    .contentMarginsDisabled()
  }
}

struct JustAddedView: View {
  let entry: SnapshotEntry
  @Environment(\.widgetFamily) private var family

  private var added: [Added] { entry.snapshot.added ?? [] }

  var body: some View {
    if family == .systemSmall { small } else { covers }
  }

  /// Laid out as Keep reading's. iOS gives this size one tap, not a tap for
  /// each cover, so there is one series on it.
  private var small: some View {
    let newest = added.first
    return Page(width: 155) { s in
      let clip = s.ink.flat ? s.aboveCut(top: 82, cut: 17, band: 7, line: 2) : nil
      if let newest {
        s.cover(newest.cover, example: entry.example, x: 0, y: 0, w: s.w, h: 104, align: .top).cutOut(clip)
      } else {
        s.box(Rectangle().fill(s.ink.s2), x: 0, y: 0, w: s.w, h: 104).cutOut(clip)
        s.box(Rack(size: 62 * s.k, color: s.ink.tx), x: 47, y: 9, w: 62, h: 62)
      }
      s.cutBelow(top: 82, cut: 17, band: 7, line: 2, fill: fill)
      if entry.needsPro { s.stamp(x: 108, y: 56) }
      s.big("Just added", 20, x: 14, y: s.h - 35, width: s.w - 28)
      s.line(smallLine(newest), 12.5, x: 14, y: s.h - 18, width: s.w - 28)
    }
    .widgetURL(entry.url(newest?.url ?? "spinrack://library"))
    .says(smallSaid(newest))
  }

  private var fill: Color { entry.snapshot.accent.map { Color(hex: $0.fill) } ?? .shopYellow }

  private func smallLine(_ newest: Added?) -> String {
    if entry.needsPro { return "See Pro" }
    return newest?.name ?? (entry.snapshot.hasComics == true ? "Nothing new" : "Open Library")
  }

  private func smallSaid(_ newest: Added?) -> String {
    if entry.needsPro { return "Just added. Part of SpinRack Pro." }
    guard let newest else { return "Just added. Nothing new right now." }
    return "Just added: \(newest.name)"
  }

  private var covers: some View {
    Page(width: family == .systemExtraLarge ? 715.5 : 342) { s in
      s.big("Just added", 23, x: 16, y: 33, width: 200)
      if entry.needsPro {
        // Says where the tap goes; the whole widget is the button.
        s.big("See Pro", 18, x: s.w - 136, y: 32, width: 98, align: .trailing)
        s.arrow(tip: s.w - 17, y: 26, size: 13, color: s.ink.tx)
      }
      let boxes = grid(s)
      ForEach(Array(boxes.enumerated()), id: \.offset) { at, box in
        if at < added.count {
          tile(s, added[at], box)
        } else if added.isEmpty {
          s.box(
            Rectangle().strokeBorder(s.ink.t2, style: StrokeStyle(lineWidth: 1.5 * s.k, dash: [5 * s.k, 4 * s.k])),
            x: box.minX, y: box.minY, w: box.width, h: box.height)
        }
      }
      if added.isEmpty { note(s, over: boxes) }
      if entry.needsPro { s.stamp(x: s.w / 2, y: (46 + s.h) / 2 - 8, size: family == .systemMedium ? 22 : 30) }
    }
    .widgetURL(entry.url("spinrack://library"))
  }

  /// Where the covers go: a row of five, or two rows of four or eight with
  /// their names under them.
  private func grid(_ s: Sheet) -> [CGRect] {
    if family == .systemMedium {
      let gap: CGFloat = 8
      let wide = (s.w - 32 - gap * 4) / 5
      return (0..<5).map {
        CGRect(x: 16 + CGFloat($0) * (wide + gap), y: 46, width: wide, height: min(wide * 1.54, s.h - 62))
      }
    }
    let across = family == .systemExtraLarge ? 8 : 4
    let wide: CGFloat = family == .systemExtraLarge ? 78 : 71
    let gap = (s.w - 32 - CGFloat(across) * wide) / CGFloat(across - 1)
    let row = (s.h - 60) / 2
    return (0..<across * 2).map {
      CGRect(
        x: 16 + CGFloat($0 % across) * (wide + gap), y: 46 + CGFloat($0 / across) * row, width: wide,
        height: min(wide * 1.54, row - 24))
    }
  }

  @ViewBuilder private func tile(_ s: Sheet, _ a: Added, _ box: CGRect) -> some View {
    let picture = CoverPicture(name: a.cover, example: entry.example, width: box.width * s.k, empty: s.ink.s3)
      .frame(width: box.width * s.k, height: box.height * s.k)
      .clipped()
      .overlay(Rectangle().strokeBorder(s.ink.line, lineWidth: 2 * s.k))
      .opacity(entry.needsPro ? 0.4 : 1)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(entry.needsPro ? "Example cover" : a.name)
    if entry.needsPro {
      s.box(picture, x: box.minX, y: box.minY, w: box.width, h: box.height)
    } else if let url = URL(string: a.url) {
      s.box(Link(destination: url) { picture }, x: box.minX, y: box.minY, w: box.width, h: box.height)
    }
    if family != .systemMedium {
      s.line(
        a.name, 10, x: box.minX, y: box.maxY + 13, color: s.ink.tx, weight: .semibold, width: box.width + 4
      )
      .opacity(entry.needsPro ? 0.4 : 1)
      .accessibilityHidden(true)
    }
  }

  private func note(_ s: Sheet, over boxes: [CGRect]) -> some View {
    let text = entry.snapshot.hasComics == true ? "Nothing new right now" : "Connect a server or import a comic"
    let middle = ((boxes.first?.minY ?? 46) + (boxes.last?.maxY ?? s.h)) / 2
    return s.box(
      Text(text)
        .font(.system(size: 12.5 * s.k, weight: .semibold))
        .foregroundStyle(s.ink.tx)
        .padding(.horizontal, 10 * s.k)
        .padding(.vertical, 5 * s.k)
        .background(s.ink.flat ? Color.clear : s.ink.bg),
      x: 0, y: middle - 14, w: s.w, h: 28)
  }
}
