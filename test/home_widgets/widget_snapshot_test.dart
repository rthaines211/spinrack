import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/services/widgets/widget_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

ReadingSession session(DateTime at, int pages,
        {String comic = 'saga-1', String series = 'saga', int seconds = 600}) =>
    ReadingSession(
        id: 0,
        comicId: comic,
        seriesId: series,
        seriesName: series,
        comicName: comic,
        coverUrl: '',
        startedAt: at,
        pagesRead: pages,
        durationS: seconds);

List<Map<String, Object?>> maps(Object? list) =>
    (list as List).cast<Map<String, Object?>>();

void main() {
  // A Wednesday.
  final now = DateTime(2026, 12, 30, 9);
  List<Map<String, Object?>> days(List<ReadingSession> sessions,
          {int streak = 0, int best = 0, DateTime? at}) =>
      widgetDays(
          sessions: sessions,
          streak: streak,
          best: best,
          now: at ?? now,
          cover: (s) => '${s.comicId}.png');

  group('a comic', () {
    WidgetReading reading({int page = 7, int pages = 22, String? title}) =>
        WidgetReading(
            title: title ?? 'Moth Season #4',
            page: page,
            pages: pages,
            left: '8 min left',
            cover: 'c.png',
            light: (fill: '112233', on: 'FFFFFF'),
            dark: (fill: '445566', on: '111111'),
            display: true,
            url: widgetLink('read', id: 'a b', source: 's'),
            comicId: 'a b',
            seriesId: 'moth');

    test('counts pages from 1', () {
      final j = reading().toJson();
      expect(j['place'], 'Page 8 of 22');
      expect(j['fraction'], closeTo(8 / 22, 1e-9));
      expect(j['button'], 'Turn the page');
      expect(reading(page: 0).toJson()['button'], 'Start reading');
    });

    test('never runs past the end, or divides by nothing', () {
      expect(reading(page: 22).toJson()['place'], 'Page 22 of 22');
      expect(reading(page: 0, pages: 0).toJson()['fraction'], 1);
    });

    test('keeps the number apart from the name', () {
      expect(splitIssue('Moth Season #4'), ('Moth Season', '#4'));
      expect(splitIssue('Moth Season Annual #1.5'),
          ('Moth Season Annual', '#1.5'));
      expect(splitIssue('Akira'), ('Akira', ''));
      expect(splitIssue('#4'), ('#4', ''));
    });

    test('a link survives any id', () {
      final uri = Uri.parse(
          '${widgetLink('read', id: 'a/b?c=d&e #1', source: 's')}');
      expect(uri.host, 'read');
      expect(uri.queryParameters, {'id': 'a/b?c=d&e #1', 'source': 's'});
      expect('${widgetLink('stats')}', 'spinrack://stats');
    });
  });

  group('the days ahead', () {
    test('one entry a day, from midnight', () {
      final d = days([session(now, 10)], streak: 3);
      expect(d, hasLength(widgetDaysAhead));
      expect([for (final e in d) e['from']], [
        for (var i = 0; i < widgetDaysAhead; i++)
          DateTime(2026, 12, 30 + i).millisecondsSinceEpoch ~/ 1000,
      ]);
    });

    test('a streak asks for today, then ends on its own', () {
      // Read yesterday, not yet today.
      final d = days([session(DateTime(2026, 12, 29, 20), 10)],
          streak: 6, best: 14);
      expect(d[0]['streak'], 6);
      expect(d[0]['streakTitle'], 'Read today for day 7');
      expect(d[0]['streakLine'], 'in a row, best is 14');
      expect(d[1]['streak'], 0);
      expect(d[1]['streakTitle'], 'Start a streak');
    });

    test('a day read while the clock was ahead keeps no streak going', () {
      final d = days([session(DateTime(2027, 1, 20), 10), session(now, 10)],
          streak: 1, best: 1);
      expect(d[0]['streakTitle'], '1 day in a row');
      expect(d[2]['streak'], 0);
    });

    test('read today, it still stands tomorrow', () {
      final d = days([session(now, 10)], streak: 7, best: 7);
      expect(d[0]['streakTitle'], '7 days in a row');
      expect(d[0]['streakLine'], 'in a row');
      expect(d[1]['streakTitle'], 'Read today for day 8');
      expect(d[2]['streak'], 0);
    });

    test('one day, one page', () {
      final d = days([session(now, 1)], streak: 1, best: 1);
      expect(d[0]['streakTitle'], '1 day in a row');
      expect(d[0]['pagesText'], '1 page');
    });

    test('a day leaves the week as the days go by', () {
      final d = days([
        session(DateTime(2026, 12, 24, 20), 30),
        session(now, 10, seconds: 4000),
      ]);
      expect(d[0]['pages'], 40);
      expect(d[0]['time'], '1h 16m');
      expect(d[1]['pages'], 10);
      expect(d.last['pages'], 0);
      expect(d.last['rows'], isEmpty);
    });

    test('bars run up to that day', () {
      final d = days([session(now, 10)]);
      expect([for (final b in maps(d[0]['bars'])) b['day']].join(), 'TFSSMTW');
      expect(maps(d[0]['bars']).last['pages'], 10);
      expect([for (final b in maps(d[1]['bars'])) b['day']].join(), 'FSSMTWT');
      expect(maps(d[1]['bars'])[5]['pages'], 10);
    });

    test("tomorrow doesn't call today Today", () {
      final d = days([session(now, 10)]);
      String label(int i) =>
          maps(maps(d[i]['rows']).single['panels']).single['label'] as String;
      expect(label(0), 'Today');
      expect(label(1), 'Wednesday');
    });

    test('a clock change neither skips nor repeats a day', () {
      for (final at in [DateTime(2026, 3, 6, 23), DateTime(2026, 10, 30, 0, 5)]) {
        final from = [
          for (final e in days([session(at, 5)], at: at))
            DateTime.fromMillisecondsSinceEpoch((e['from'] as int) * 1000)
        ];
        for (final (i, f) in from.indexed) {
          expect((f.month, f.day, f.hour),
              (() {
                final w = DateTime(at.year, at.month, at.day + i);
                return (w.month, w.day, 0);
              })());
        }
      }
    });

    test('shares of a row add up', () {
      final d = days([
        for (var i = 0; i < 7; i++)
          session(DateTime(2026, 12, 24 + i, 12), 5 + i * 9),
      ]);
      final rows = maps(d[0]['rows']);
      expect([for (final r in rows) (r['panels'] as List).length], [2, 3, 2]);
      for (final r in rows) {
        expect(
            maps(r['panels']).fold(0.0, (n, p) => n + (p['share'] as double)),
            closeTo(1, 1e-6));
      }
    });
  });

  group('leaving out', () {
    final all = widgetSnapshot(
        source: 's',
        accent: (fill: 'E9B44C', on: '111111'),
        hasComics: true,
        reading: WidgetReading(
            title: 'Saga #1',
            page: 1,
            pages: 20,
            left: '',
            cover: 'r.png',
            light: (fill: '1', on: '2'),
            dark: (fill: '1', on: '2'),
            display: true,
            url: widgetLink('read'),
            comicId: 'saga-1',
            seriesId: 'saga'),
        added: [
          (id: 'saga', name: 'Saga', cover: 'a.png', url: widgetLink('series')),
          (id: 'bone', name: 'Bone', cover: 'b.png', url: widgetLink('series')),
        ],
        days: days([
          session(now, 10),
          session(DateTime(2026, 12, 29, 12), 4, comic: 'bone-1', series: 'bone')
        ]));

    test('a series that was locked goes everywhere, its pages stay', () {
      final s = withoutHidden(all, (c, series) => series == 'saga');
      expect('$s', isNot(contains('Saga')));
      expect('$s', isNot(contains('saga')));
      expect(s['reading'], isNull);
      expect([for (final a in maps(s['added'])) a['name']], ['Bone']);
      expect(maps(s['days'])[0]['pages'], 14);
      expect(widgetCovers(s), {'b.png', 'bone-1.png'});
    });

    test('nothing hidden changes nothing', () {
      expect(withoutHidden(all, (_, _) => false), all);
    });

    test('without Pro there is nothing at all', () {
      expect(widgetSnapshotWithoutPro(), {'v': 1, 'pro': false});
      expect(widgetCovers(all),
          {'r.png', 'a.png', 'b.png', 'saga-1.png', 'bone-1.png'});
    });
  });
}
