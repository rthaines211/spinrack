import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/stats_summary.dart';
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

  test('who and what: by pages, a name once however it is spelled', () {
    Series series(String id, Map<String, Object?> more) =>
        Series.fromJson({'id': id, 'name': id, 'cover_url': '', ...more});
    final y = comicYear(
        2026,
        [
          _s(DateTime(2026, 2), series: 'a', pages: 30),
          _s(DateTime(2026, 2), series: 'b', pages: 20),
          _s(DateTime(2026, 2), series: 'c', pages: 25),
          _s(DateTime(2026, 2), series: 'gone', pages: 900),
        ],
        finished: const {},
        library: {
          'a': series('a', {
            'genres': ['Horror', 'Crime'],
            'publisher': 'Harvey',
            'writer': 'Ann Lee [12], Bo Ray',
          }),
          'b': series('b', {
            'genres': ['horror ', 'Horror'],
            'publisher': 'Quality',
            'writer': 'Bo Ray',
            // The files name the writer: not everybody the series ever had.
            'creators': [
              {'id': 1, 'name': 'Someone Else', 'role': 'writer'},
              {'id': 2, 'name': 'Cy Dow', 'role': 'penciler, inker'},
            ],
          }),
          'c': series('c', {'publisher': 'quality', 'penciller': 'Cy Dow'}),
          'unread': series('unread', {'publisher': 'Never'}),
        })!;
    List<(String, int)> all(List<NameCount> n) =>
        [for (final x in n) (x.name, x.count)];
    expect(all(y.genres), [('Horror', 50), ('Crime', 30)]);
    expect(all(y.publishers), [('Quality', 45), ('Harvey', 30)]);
    expect(all(y.writers), [('Bo Ray', 50), ('Ann Lee', 30)]);
    expect(all(y.artists), [('Cy Dow', 45)]);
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
