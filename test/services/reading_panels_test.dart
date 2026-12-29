import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/services/reading_panels.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingSession _s(DateTime at, int pages, {String comic = 'a', int secs = 60}) =>
    ReadingSession(
        id: 0,
        comicId: comic,
        seriesId: 's',
        seriesName: 'S',
        comicName: comic,
        coverUrl: '',
        startedAt: at,
        pagesRead: pages,
        durationS: secs);

void main() {
  final now = DateTime(2026, 12, 29, 9); // a Tuesday

  test('a week is the last seven days, oldest first, without the days off', () {
    final panels = weekPanels([
      _s(DateTime(2026, 12, 29, 0, 5), 4),
      _s(DateTime(2026, 12, 25, 23, 55), 10),
      _s(DateTime(2026, 12, 25, 8), 7, comic: 'b'),
      _s(DateTime(2026, 12, 25, 7), 7, comic: 'b', secs: 90),
      _s(DateTime(2026, 12, 23, 8), 3),
      _s(DateTime(2026, 12, 22, 23, 59), 99),
    ], now);
    expect([for (final p in panels) (p.label, p.short, p.pages)],
        [('Wednesday', 'Wed', 3), ('Friday', 'Fri', 24), ('Today', 'Today', 4)]);
    // 14 pages of b over two sittings beat 10 of a.
    expect(panels[1].most.comicId, 'b');
    expect(panels[1].seconds, 210);
  });

  test('a month is a panel a week, and leaves last month out', () {
    final panels = monthPanels([
      _s(DateTime(2026, 12, 28), 5),
      _s(DateTime(2026, 12, 13, 22), 6),
      _s(DateTime(2026, 12, 7), 2),
      _s(DateTime(2026, 12, 1), 8),
      _s(DateTime(2026, 11, 30), 50),
    ], now);
    expect([for (final p in panels) (p.label, p.pages)],
        [('Dec 1 to 6', 8), ('Dec 7 to 13', 8), ('This week', 5)]);
  });

  test('a one-day week at the end of a month', () {
    // Nov 1 2026 is a Sunday.
    final panels =
        monthPanels([_s(DateTime(2026, 11, 1, 12), 5)], DateTime(2026, 11, 20));
    expect(panels.single.label, 'Nov 1');
  });

  test('the pages asked for cover both the week and the month', () {
    expect(panelsSince(now), DateTime(2026, 12));
    expect(panelsSince(DateTime(2026, 12, 3)), DateTime(2026, 11, 27));
  });

  test('every count of panels fills its rows, and no panel is a sliver', () {
    for (var n = 0; n <= 7; n++) {
      for (final wide in [false, true]) {
        expect(panelRows(n, wide: wide).fold(0, (a, b) => a + b), n);
      }
    }
    for (final pages in [
      [1, 500],
      [0, 0],
      [1, 500, 1],
    ]) {
      final shares = panelShares(pages);
      expect(shares.fold(0.0, (a, b) => a + b), lessThanOrEqualTo(1.0001));
      expect(shares.every((s) => s >= .28), isTrue);
    }
  });

  test('history days are named, then dated', () {
    final days = historyDays([
      _s(DateTime(2026, 12, 29, 8), 1),
      _s(DateTime(2026, 12, 28, 23), 1),
      _s(DateTime(2026, 12, 28, 1), 1),
      _s(DateTime(2026, 12, 23), 1),
      _s(DateTime(2026, 12, 22), 1),
      _s(DateTime(2025, 12, 31), 1),
    ], now);
    expect([for (final d in days) (d.label, d.sessions.length)], [
      ('Today', 1),
      ('Yesterday', 2),
      ('Wednesday', 1),
      ('December 22', 1),
      ('December 31, 2025', 1),
    ]);
  });

  test('time read', () {
    expect(formatReadFor(0), '0 min');
    expect(formatReadFor(20), '1 min');
    expect(formatReadFor(7200), '2h');
    expect(formatReadFor(7320), '2h 2m');
  });
}
