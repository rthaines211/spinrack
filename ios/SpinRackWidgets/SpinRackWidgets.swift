import SwiftUI
import WidgetKit

@main
struct SpinRackWidgets: WidgetBundle {
  var body: some Widget {
    KeepReadingWidget()
    YourWeekWidget()
    JustAddedWidget()
    StreakWidget()
  }
}

struct SnapshotEntry: TimelineEntry {
  let date: Date
  let snapshot: Snapshot

  /// Invented comics.
  let example: Bool

  /// The example stands in for the reader's own, because they don't have Pro:
  /// it says so, and a tap opens the Pro page.
  let needsPro: Bool

  var day: Day? { example ? snapshot.days?.first : snapshot.day(at: date) }

  func url(_ link: String?) -> URL? {
    URL(string: needsPro ? "spinrack://pro" : link ?? "spinrack://read")
  }
}

/// Reads what the app left. The app has iOS ask again whenever that changes
/// (`WidgetBridge.swift`), so all that's left to plan is midnight.
struct SnapshotProvider: TimelineProvider {
  /// Whether the widget turns over with the day.
  let daily: Bool

  func placeholder(in context: Context) -> SnapshotEntry {
    SnapshotEntry(date: .now, snapshot: Shared.example, example: true, needsPro: false)
  }

  func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
    completion(entry(at: .now, from: Shared.snapshot(), preview: context.isPreview))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
    let snapshot = Shared.snapshot()
    let now = Date.now
    var entries = [entry(at: now, from: snapshot, preview: context.isPreview)]
    guard daily, snapshot?.pro == true else {
      completion(Timeline(entries: entries, policy: .never))
      return
    }
    let midnights = (1...7).compactMap { days in
      Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: now))
    }
    entries += midnights.map { entry(at: $0, from: snapshot, preview: false) }
    completion(Timeline(entries: entries, policy: .atEnd))
  }

  private func entry(at date: Date, from snapshot: Snapshot?, preview: Bool) -> SnapshotEntry {
    guard let snapshot, snapshot.pro else {
      return SnapshotEntry(date: date, snapshot: Shared.example, example: true, needsPro: true)
    }
    // The gallery shows what a widget is for, not that there is nothing yet.
    if preview, snapshot.reading == nil {
      return SnapshotEntry(date: date, snapshot: Shared.example, example: true, needsPro: false)
    }
    return SnapshotEntry(date: date, snapshot: snapshot, example: false, needsPro: false)
  }
}
