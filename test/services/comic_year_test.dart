import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/services/comic_year.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingSession _s(DateTime at, {String comic = 'c', String series = 's', int pages = 10}) =>
    ReadingSession(
        id: 0,
        comicId: comic,
        seriesId: series,
        seriesName: 'as the server said it',
        comicName: '',
        coverUrl: '',
        startedAt: at,
        pagesRead: pages,
        durationS: pages * 30);

Series _series(String id) =>
    Series.fromJson({'id': id, 'name': 'Series $id', 'cover_url': '/$id'});

ComicYear? _year(List<ReadingSession> s,
        {int year = 2026, Map<String, DateTime> finished = const {}}) =>
    comicYear(year, s,
        finished: finished, library: {'s': _series('s'), 't': _series('t')});

void main() {
  test('only what was read in the year, in the reader\'s own time', () {
    final y = _year([
      _s(DateTime(2025, 12, 31, 23, 59), pages: 100),
      _s(DateTime(2026, 1, 1, 0, 1), pages: 7),
      _s(DateTime(2026, 12, 31, 23, 59).toUtc(), pages: 20),
      _s(DateTime(2027, 1, 1), pages: 100),
    ])!;
    expect(y.pages, 27);
    expect(y.seconds, 27 * 30);
    expect(y.months, [7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 20]);
    expect(y.bestMonth, 12);
  });

  test('a year with nothing read is no year', () {
    expect(_year([]), isNull);
    expect(_year([_s(DateTime(2026, 3), pages: 0)]), isNull);
  });

  test('finished: read this year and finished this year', () {
    final read = [
      for (final c in ['done', 'half', 'older', 'later'])
        _s(DateTime(2026, 5, 2), comic: c),
    ];
    final y = _year(read, finished: {
      'done': DateTime(2026, 5, 2),
      'older': DateTime(2025, 5, 2),
      'later': DateTime(2027, 5, 2),
      'only marked as read': DateTime(2026, 5, 2),
    })!;
    expect(y.finished, 1);
  });

  test('the streak goes over a month end and a clock change', () {
    final y = _year([
      for (var d = 25; d <= 40; d++) _s(DateTime(2026, 3, d, 21)),
      _s(DateTime(2026, 3, 30, 8)),
      _s(DateTime(2026, 6, 1)),
    ])!;
    expect(y.streak, 16);
  });

  test('top series: most pages first, and none that has left the Library', () {
    final y = _year([
      _s(DateTime(2026, 2), pages: 5),
      _s(DateTime(2026, 2), series: 't', pages: 9),
      _s(DateTime(2026, 2), series: 'gone', pages: 50),
    ])!;
    expect([for (final s in y.topSeries) (s.name, s.pages)],
        [('Series t', 9), ('Series s', 5)]);
    expect(y.pages, 64);
  });

  test('January opens on the year that just ended', () {
    final both = [
      _year([_s(DateTime(2027, 1, 2))], year: 2027)!,
      _year([_s(DateTime(2026, 5))])!,
    ];
    expect(yearToShow(both, DateTime(2027, 1, 14)).year, 2026);
    expect(yearToShow(both, DateTime(2027, 2)).year, 2027);
    expect(yearToShow([both.first], DateTime(2027, 1, 14)).year, 2027);
  });
}
