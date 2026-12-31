// The year in comics is made to be shared: what is locked or read privately
// must not be in it, by name or as a number.
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/comic_year_provider.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/services/comic_year.dart';
import 'package:comic_reader_app/services/local_session_store.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'privacy_fakes.dart';

final _now = DateTime(2026, 12, 30, 20);

ReadingSession _s(int id, String series, int pages,
        {String? comic, DateTime? at}) =>
    ReadingSession(
        id: id,
        comicId: comic ?? '$series-1',
        seriesId: series,
        seriesName: series,
        comicName: '',
        coverUrl: '',
        startedAt: at ?? DateTime(2026, 12, 20),
        pagesRead: pages,
        durationS: 60);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MirrorDatabase db;
  late FakeServer server;
  setUp(() async {
    db = MirrorDatabase(NativeDatabase.memory());
    await seedLibrary(db);
    // Saga 1 and Bone 1 are finished.
    await db.applySync(SyncResponse(
      serverTime: 7,
      series: const [],
      progress: [
        for (final id in const ['saga-1', 'bone-1'])
          {
            'comic_id': id,
            'current_page': 20,
            'total_pages': 20,
            'updated_at': '2026-12-20T12:00:00Z',
          },
      ],
      seriesIds: const ['saga', 'bone', 'monstress', 'akira'],
      progressIds: const ['saga-1', 'bone-1', 'monstress-1', 'akira-1'],
    ));
    server = FakeServer()
      ..sessions = [
        _s(4, 'saga', 1000),
        _s(3, 'bone', 100),
        _s(2, 'monstress', 10),
        _s(1, 'removed', 1),
      ];
  });
  tearDown(() => db.close());

  Future<List<ComicYear>> years(ProviderContainer c) =>
      withClock(Clock.fixed(_now), () {
        final sub = c.listen(comicYearsProvider, (_, _) {});
        addTearDown(sub.close);
        return c.read(comicYearsProvider.future);
      });

  Future<ProviderContainer> open(
      {SeriesLocks locks = const SeriesLocks(),
      Map<String, Object> prefs = const {}}) async {
    final c = await lockContainer(db: db, server: server, prefs: {
      if (!locks.isEmpty) seriesLocksKey('g'): locks.encode(),
      ...prefs,
    });
    addTearDown(c.dispose);
    return c;
  }

  List<String> names(ComicYear y) => [for (final s in y.topSeries) s.name];

  test('nothing locked: all of it', () async {
    final y = (await years(await open())).single;
    expect(y.pages, 1111);
    expect(y.finished, 2);
    expect(names(y), ['Saga', 'Bone', 'Monstress']);
  });

  test('a series locked by hand is gone, numbers too, open or not', () async {
    final c = await open(locks: const SeriesLocks(ids: {'saga'}));
    for (final unlocked in [false, true]) {
      if (unlocked) {
        await c.read(locksOpenProvider.notifier).open('x');
        expect(c.read(locksOpenProvider), isTrue);
      }
      final y = (await years(c)).single;
      expect(y.pages, 111);
      expect(y.finished, 1);
      expect(names(y), ['Bone', 'Monstress']);
      // Nor who made it, or the genre only it has. Image has another series.
      expect([for (final w in y.writers) w.name], ['Jeff Smith', 'Marjorie Liu']);
      expect([for (final g in y.genres) g.name], ['Fantasy', 'Horror']);
      expect([for (final p in y.publishers) (p.name, p.count)],
          [('Cartoon Books', 100), ('Image', 10)]);
    }
  });

  test('locking a series takes it out of a page that is open', () async {
    final c = await open();
    expect((await years(c)).single.pages, 1111);
    final saga = (await c.read(wholeLibraryProvider.future))
        .firstWhere((m) => m.series.id == 'saga')
        .series;
    c.read(seriesLocksProvider.notifier).setLocked(saga, true);
    expect((await years(c)).single.pages, 111);
  });

  test('by a rule; a series that is gone might have been one', () async {
    final c = await open(
        locks: const SeriesLocks(rules: [LockRule(LockBy.publisher, 'Image')]));
    final y = (await years(c)).single;
    expect(y.pages, 100);
    expect(names(y), ['Bone']);
  });

  test('a comic of a locked series read under another series', () async {
    server.sessions = [
      _s(2, 'saga annual', 500, comic: 'saga-2'),
      _s(1, 'bone', 100),
    ];
    final c = await open(locks: const SeriesLocks(ids: {'saga'}));
    expect((await years(c)).single.pages, 100);
  });

  test('a comic left part way in private reading', () async {
    final c = await open(
        prefs: {privatePlacesKey('g'): '{"saga-1":4}'});
    final y = (await years(c)).single;
    expect(y.pages, 111);
    expect(names(y), isNot(contains('Saga')));
  });

  test('sessions kept on the device', () async {
    final dir = Directory.systemTemp.createTempSync('year');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = LocalSessionStore('${dir.path}/sessions.json');
    for (final (series, pages) in [('saga', 50), ('bone', 5)]) {
      await store.append(LocalSession(
          comicId: '$series-1',
          seriesId: series,
          startedAt: DateTime(2026, 4),
          pagesRead: pages,
          durationS: 60));
    }
    final c = await lockContainer(
        db: db,
        sources: const [komga],
        localSessions: store,
        prefs: {
          seriesLocksKey('k'): const SeriesLocks(ids: {'saga'}).encode()
        });
    addTearDown(c.dispose);
    final y = (await years(c)).single;
    expect(y.pages, 5);
    expect(names(y), ['Bone']);
  });

  test('a server is asked back to the start of last year, no further',
      () async {
    server.sessions = [
      for (var i = 0; i < 250; i++) _s(2000 - i, 'bone', 1),
      for (var i = 0; i < 250; i++)
        _s(1000 - i, 'bone', 2, at: DateTime(2025, 6)),
      for (var i = 0; i < 900; i++)
        _s(-i, 'bone', 3, at: DateTime(2024, 6)),
    ];
    final got = await years(await open());
    expect([for (final y in got) (y.year, y.pages)], [(2026, 250), (2025, 500)]);
  });
}
