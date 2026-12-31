import Foundation

/// What the app left for the widgets (`widgets.json` in the app group), made by
/// `lib/services/widgets/widget_snapshot.dart`. Every word and number comes
/// from there; the widgets only draw. `widget_contract_test.dart` checks that
/// both sides use the same names, so change them together.
struct Snapshot: Decodable {
  let v: Int
  let pro: Bool
  let accent: Paint?
  let hasComics: Bool?
  let reading: Reading?
  let added: [Added]?
  let days: [Day]?

  /// The day to show at `date`. Past the last one nothing was read any more:
  /// the last seven, a day for each letter, start over.
  func day(at date: Date) -> Day? {
    guard let days, let last = days.last else { return nil }
    let time = Int(date.timeIntervalSince1970)
    if let at = days.lastIndex(where: { $0.from <= time }), at < days.count - 1 { return days[at] }
    if time < last.from { return days.first }
    let over = (time - last.from) / 86_400
    guard over > 0, days.count > 7 else { return last }
    return days[days.count - 7 + (over + 6) % 7]
  }
}

/// "RRGGBB": what is filled, and what reads on it.
struct Paint: Decodable {
  let fill: String
  let on: String
}

struct Reading: Decodable {
  let title: String
  let name: String
  let issue: String
  let display: Bool
  let page: Int
  let place: String
  let left: String
  let fraction: Double
  let cover: String?
  let light: Paint
  let dark: Paint
  let button: String
  let url: String
}

struct Added: Decodable {
  let name: String
  let cover: String?
  let url: String
}

struct Day: Decodable {
  let from: Int
  let pages: Int
  let pagesText: String
  let time: String
  let rows: [Row]
  let bars: [Bar]
  let streak: Int
  let streakDays: String
  let streakLine: String
  let streakTitle: String
}

struct Row: Decodable {
  let weight: Double
  let panels: [Panel]
}

struct Panel: Decodable {
  let label: String
  let short: String
  let pages: Int
  let share: Double
  let cover: String?
}

struct Bar: Decodable {
  let day: String
  let pages: Int
}

/// Where things are on this device.
enum Shared {
  /// The app group's folder. Nil when the build has none.
  static var folder: URL? {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String else { return nil }
    return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
  }

  /// Nil before SpinRack has run with widgets in it, or when a newer app wrote
  /// something this widget can't read.
  static func snapshot() -> Snapshot? {
    guard let file = folder?.appendingPathComponent("widgets.json"),
          let data = try? Data(contentsOf: file),
          let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
          snapshot.v == 1
    else { return nil }
    return snapshot
  }

  /// Invented comics, for the gallery and for a reader without Pro.
  static let example: Snapshot = {
    guard let file = Bundle.main.url(forResource: "Example", withExtension: "json", subdirectory: "Example"),
          let data = try? Data(contentsOf: file),
          let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
    else { return Snapshot(v: 1, pro: false, accent: nil, hasComics: false, reading: nil, added: [], days: []) }
    return snapshot
  }()

  static func cover(_ name: String, example: Bool) -> URL? {
    // A name, never a path.
    guard !name.contains("/") else { return nil }
    return example
      ? Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "Example")
      : folder?.appendingPathComponent("covers").appendingPathComponent(name)
  }
}
