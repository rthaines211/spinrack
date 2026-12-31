import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _issue(String id, String name, String number, String date,
        [Map<String, dynamic> more = const {}]) =>
    {
      'id': id,
      'name': name,
      'number': number,
      'cover_url': '/comics/$id/cover',
      'cover_date': date,
      ...more,
    };

final _regular = [
  _issue('r1', 'Batman 001.cbz', '1', '2016-08'),
  _issue('r2', 'Batman 002.cbz', '2', '2016-09'),
  _issue('r3', 'Batman 003.cbz', '3', '2016-11'),
];

Map<String, dynamic> _series(String id, String name,
        List<Map<String, dynamic>> issues,
        [Map<String, dynamic> more = const {}]) =>
    {
      'id': id,
      'name': name,
      'issue_count': issues.length,
      'updated_at': '2026-01-01T00:00:00Z',
      'issues': issues,
      ...more,
    };

Map<String, dynamic> _read(String id, {int page = 20}) => {
      'comic_id': id,
      'current_page': page,
      'total_pages': 20,
      'updated_at': '2026-01-05T00:00:00Z',
    };

void main() {
  late MirrorDatabase db;
  setUp(() => db = MirrorDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> sync(List<Map<String, dynamic>> series,
          {List<String> read = const [], int at = 1}) =>
      db.applySync(SyncResponse(
        serverTime: at,
        series: series,
        progress: [for (final id in read) _read(id)],
        seriesIds: [for (final s in series) s['id'] as String],
        progressIds: read,
      ));

  final annual = _issue('a1', 'Batman Annual 001.cbz', '1', '2016-09',
      {'annual': true, 'annual_series_id': 'ann'});
  final merged = _series('bat', 'Batman', [..._regular, annual], {
    'annual_series': [
      {'id': 'ann', 'name': 'Batman Annual'}
    ],
  });
  final apart = [
    _series('bat', 'Batman', _regular),
    _series('ann', 'Batman Annual',
        [_issue('a1', 'Batman Annual 001.cbz', '1', '2016-09')],
        {'is_annual': true}),
  ];

  test('the library counts annuals, or not, and knows what is next', () async {
    await sync([merged], read: ['r1', 'r2', 'a1']);
    var s = (await db.watchLibrary().first).single;
    expect((s.series.readCount, s.series.issueCount), (3, 4));
    expect(s.nextUnreadIssueId, 'r3');

    s = (await db.watchLibrary(countAnnuals: false).first).single;
    expect((s.series.readCount, s.series.issueCount), (2, 3));
    expect(s.series.uncountedRead, 1);
  });

  test('finished without the annual when annuals do not count', () async {
    await sync([merged], read: ['r1', 'r2', 'r3']);
    expect((await db.watchLibrary().first).single.series.isCompleted, isFalse);
    expect(
        (await db.watchLibrary(countAnnuals: false).first)
            .single
            .series
            .isCompleted,
        isTrue);
  });

  test('next is the annual when it came out then', () async {
    await sync([merged], read: ['r1', 'r2']);
    expect((await db.watchLibrary().first).single.nextUnreadIssueId, 'a1');
    // The user's own place for it.
    await db.updateIssuePayloadLocal('a1', {'read_after': 'end'});
    expect((await db.watchLibrary().first).single.nextUnreadIssueId, 'r3');
    final d = (await db.watchSeriesDetail('bat').first)!;
    expect([for (final i in d.inReadingOrder) i.id], ['r1', 'r2', 'r3', 'a1']);
    expect(d.nextUnread?.id, 'r3');
  });

  test('a word like annual in a summary changes nothing', () async {
    await sync([
      _series('x', 'X-Men', [
        _issue('x1', 'X-Men 001.cbz', '1', '2020-01',
            {'summary': 'The annual ball.'}),
        _issue('x2', 'X-Men 002.cbz', '2', '2020-02'),
      ])
    ], read: ['x1']);
    final s = (await db.watchLibrary(countAnnuals: false).first).single;
    expect((s.series.readCount, s.series.issueCount), (1, 2));
    expect(s.nextUnreadIssueId, 'x2');
  });

  test('moving an annual in and out keeps its progress and bookmarks',
      () async {
    await sync(apart, read: ['r1', 'a1']);
    await db.saveBookmarks('a1', [
      Bookmark(id: '', comicId: 'a1', pageNum: 4, createdAt: DateTime(2026))
    ]);
    expect((await db.watchSeriesDetail('ann').first)!.isAnnual, isTrue);

    await sync([merged], read: ['r1', 'a1'], at: 2);
    expect(await db.watchSeriesDetail('ann').first, isNull);
    var d = (await db.watchSeriesDetail('bat').first)!;
    expect(d.annuals.single.status, 'completed');
    expect(d.annuals.single.annualSeriesId, 'ann');
    expect(d.annualSeries.single.name, 'Batman Annual');
    expect(await db.bookmarksFor('a1'), hasLength(1));

    await sync(apart, read: ['r1', 'a1'], at: 3);
    d = (await db.watchSeriesDetail('bat').first)!;
    expect(d.annuals, isEmpty);
    d = (await db.watchSeriesDetail('ann').first)!;
    expect(d.issues.single.status, 'completed');
    expect(await db.bookmarksFor('a1'), hasLength(1));
  });

  test('the same move with the two series the other way round', () async {
    // The series that loses the comic can be written last: it must not take
    // the comic with it.
    await sync([merged], read: ['a1']);
    await sync(apart.reversed.toList(), read: ['a1'], at: 2);
    expect((await db.watchSeriesDetail('ann').first)!.issues, hasLength(1));
    expect((await db.watchSeriesDetail('bat').first)!.issues, hasLength(3));
  });
}
