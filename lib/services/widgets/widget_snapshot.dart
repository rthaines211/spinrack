import 'dart:math' as math;

import '../../models/reading_session.dart';
import '../reading_panels.dart';

/// What the Home and Lock Screen widgets show (ios/SpinRackWidgets), as the
/// JSON file the app leaves for them in the app group. The widgets only draw:
/// every word, number and rule is worked out here, where tests reach it.
///
/// `WidgetData.swift` reads the same keys; `widget_contract_test.dart` checks
/// that the two agree.

/// Bumped when an older widget couldn't read the file.
const widgetSnapshotVersion = 1;

/// Without Pro: no comic, cover or number of the reader's own, only that it is
/// locked. The widgets then draw their example.
Map<String, Object?> widgetSnapshotWithoutPro() =>
    {'v': widgetSnapshotVersion, 'pro': false};

/// A color a widget fills with, and the one that reads on it ("RRGGBB").
typedef WidgetColors = ({String fill, String on});

/// The comic on Keep reading.
class WidgetReading {
  final String title;

  /// Counted from 0, as the app keeps it.
  final int page, pages;

  /// "8 min left", or empty.
  final String left;
  final String? cover;
  final WidgetColors light, dark;

  /// Whether Bangers has every letter of [title].
  final bool display;
  final Uri url;
  final String comicId, seriesId;

  const WidgetReading(
      {required this.title,
      required this.page,
      required this.pages,
      required this.left,
      required this.cover,
      required this.light,
      required this.dark,
      required this.display,
      required this.url,
      required this.comicId,
      required this.seriesId});

  Map<String, Object?> toJson() {
    final (name, issue) = splitIssue(title);
    final of = math.max(pages, 1), at = (page + 1).clamp(1, of);
    return {
      'title': title,
      'name': name,
      'issue': issue,
      'display': display,
      'page': at,
      'place': 'Page $at of $of',
      'left': left,
      'fraction': at / of,
      'cover': cover,
      'light': _colors(light),
      'dark': _colors(dark),
      'button': page == 0 ? 'Start reading' : 'Turn the page',
      'url': '$url',
      'comic': comicId,
      'series': seriesId,
    };
  }
}

Map<String, Object?> _colors(WidgetColors c) => {'fill': c.fill, 'on': c.on};

/// "Moth Season #4" as its name and its number, so a narrow widget can
/// shorten the one and keep the other. A name with no number has ''.
(String, String) splitIssue(String title) {
  final at = RegExp(r'\s+(#\S+)$').firstMatch(title);
  return at == null || at.start == 0
      ? (title, '')
      : (title.substring(0, at.start), at.group(1)!);
}

/// A series on Just added.
typedef WidgetAdded = ({String id, String name, String? cover, Uri url});

/// How many series Just added keeps: two rows of the largest size.
const widgetAddedCount = 16;

/// How many days ahead Your week and Streak are worked out: a week in which what
/// was read leaves them, and one with nothing in it, which then repeats.
const widgetDaysAhead = 14;

/// Your week and Streak from [now] on, a day at a time, so that they turn over
/// at midnight without the app. [sessions] are the last week's, [streak] and
/// [best] what Stats says now, and [cover] the picture for a comic's day (null
/// for one that is locked).
List<Map<String, Object?>> widgetDays({
  required List<ReadingSession> sessions,
  required int streak,
  required int best,
  required DateTime now,
  required String? Function(ReadingSession most) cover,
}) {
  final today = _date(now);
  final read = {
    for (final s in sessions)
      // A day still to come was read while the clock was wrong.
      if (s.pagesRead > 0 && !_date(s.startedAt).isAfter(today))
        _date(s.startedAt)
  };
  final last = read.isEmpty
      ? null
      : read.reduce((a, b) => a.isAfter(b) ? a : b);
  return [
    for (var i = 0; i < widgetDaysAhead; i++)
      _day(
        sessions,
        // Not midnight: a clock change could put that on the day before.
        DateTime(today.year, today.month, today.day + i, 12),
        from: i == 0 ? today : DateTime(today.year, today.month, today.day + i),
        // Yesterday's streak still stands; the day after, it is over.
        streak: last == null
            ? (i == 0 ? streak : 0)
            : _apart(last, today) + i <= 1
                ? streak
                : 0,
        readToday: last != null && _apart(last, today) + i == 0,
        best: best,
        cover: cover,
      ),
  ];
}

DateTime _date(DateTime d) {
  final l = d.toLocal();
  return DateTime(l.year, l.month, l.day);
}

int _apart(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

Map<String, Object?> _day(
  List<ReadingSession> sessions,
  DateTime day, {
  required DateTime from,
  required int streak,
  required bool readToday,
  required int best,
  required String? Function(ReadingSession most) cover,
}) {
  final panels = weekPanels(sessions, day);
  final pages = panels.fold(0, (n, p) => n + p.pages);
  final byDay = <DateTime, int>{};
  for (final s in sessions) {
    byDay.update(_date(s.startedAt), (n) => n + s.pagesRead,
        ifAbsent: () => s.pagesRead);
  }
  return {
    'from': from.millisecondsSinceEpoch ~/ 1000,
    'pages': pages,
    'pagesText': '$pages ${pages == 1 ? 'page' : 'pages'}',
    'time': _time(panels.fold(0, (n, p) => n + p.seconds)),
    'rows': _rows(panels, cover),
    'bars': [
      for (var i = 6; i >= 0; i--)
        () {
          final d = DateTime(day.year, day.month, day.day - i);
          return {'day': _letters[d.weekday - 1], 'pages': byDay[d] ?? 0};
        }(),
    ],
    'streak': streak,
    'streakDays': '$streak ${streak == 1 ? 'day' : 'days'}',
    'streakLine': best > streak ? 'in a row, best is $best' : 'in a row',
    // The Lock Screen's own words: they ask for today when today is still open.
    'streakTitle': streak == 0
        ? 'Start a streak'
        : readToday
            ? '$streak ${streak == 1 ? 'day' : 'days'} in a row'
            : 'Read today for day ${streak + 1}',
  };
}

String _time(int seconds) {
  final minutes = seconds ~/ 60, hours = minutes ~/ 60;
  return hours > 0 ? '${hours}h ${minutes % 60}m' : '${minutes}m';
}

/// The comic page: how Stats lays out the same days on a wide page.
List<Map<String, Object?>> _rows(
    List<ReadingPanel> panels, String? Function(ReadingSession) cover) {
  final most = panels.fold(1, (n, p) => math.max(n, p.pages));
  var at = 0;
  return [
    for (final n in panelRows(panels.length, wide: true))
      () {
        final row = panels.sublist(at, at += n);
        final shares = panelShares([for (final p in row) p.pages]);
        final tallest = row.fold(0, (n, p) => math.max(n, p.pages));
        return {
          // A row with a day of much reading is taller, up to double.
          'weight': 1 + tallest / most,
          'panels': [
            for (final (i, p) in row.indexed)
              {
                'label': p.label,
                'short': p.short,
                'pages': p.pages,
                'share': shares[i],
                'cover': p.most.comicId.isEmpty ? null : cover(p.most),
                // For [withoutHidden]; a locked day has neither.
                'comic': p.most.comicId,
                'series': p.most.seriesId,
              },
          ],
        };
      }(),
  ];
}

/// Whether a comic may not show, or a whole series when [comic] is empty.
typedef WidgetHides = bool Function(String comic, String series);

/// An earlier [snapshot] without what has been locked since: what must go goes
/// at once, before servers are asked and covers read for the new one.
Map<String, Object?> withoutHidden(
    Map<String, Object?> snapshot, WidgetHides hides) {
  bool hidden(Map<String, Object?> m) =>
      hides(m['comic'] as String? ?? '', m['series'] as String? ?? '');
  final reading = snapshot['reading'] as Map<String, Object?>?;
  return {
    ...snapshot,
    'reading': reading == null || hidden(reading) ? null : reading,
    'added': [
      for (final a in (snapshot['added'] as List? ?? const [])
          .cast<Map<String, Object?>>())
        if (!hidden(a)) a,
    ],
    'days': withoutHiddenDays(snapshot['days'] as List? ?? const [], hides),
  };
}

/// [days] with the numbers kept, and no picture for a comic that [hides].
List<Map<String, Object?>> withoutHiddenDays(
        List<Object?> days, WidgetHides hides) =>
    [
      for (final d in days.cast<Map<String, Object?>>())
        {
          ...d,
          'rows': [
            for (final r in (d['rows'] as List).cast<Map<String, Object?>>())
              {
                ...r,
                'panels': [
                  for (final p
                      in (r['panels'] as List).cast<Map<String, Object?>>())
                    p['comic'] != '' &&
                            hides(p['comic'] as String, p['series'] as String)
                        ? {...p, 'cover': null, 'comic': '', 'series': ''}
                        : p,
                ],
              },
          ],
        },
    ];

/// Everything, for a reader with Pro.
Map<String, Object?> widgetSnapshot({
  required String source,
  required WidgetColors accent,
  required bool hasComics,
  required WidgetReading? reading,
  required List<WidgetAdded> added,
  required List<Map<String, Object?>> days,
}) =>
    {
      'v': widgetSnapshotVersion,
      'pro': true,
      'source': source,
      'accent': _colors(accent),
      'hasComics': hasComics,
      'reading': reading?.toJson(),
      'added': [
        for (final a in added)
          {
            'name': a.name,
            'cover': a.cover,
            'url': '${a.url}',
            'series': a.id,
          },
      ],
      'days': days,
    };

/// The names of the pictures [snapshot] uses.
Set<String> widgetCovers(Map<String, Object?> snapshot) {
  final out = <String>{};
  void walk(Object? node) {
    if (node is Map) {
      if (node['cover'] case final String c) out.add(c);
      node.values.forEach(walk);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(snapshot);
  return out;
}

/// Where a tap on a widget goes. The addresses never leave the device: iOS
/// hands them to this app only.
Uri widgetLink(String place, {String? id, String? source}) => Uri(
    scheme: 'spinrack',
    host: place,
    queryParameters:
        id == null ? null : {'id': id, 'source': ?source});
