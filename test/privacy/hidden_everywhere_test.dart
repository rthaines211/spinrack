// Every list that can name a series, an issue or a reading, with Saga locked.
import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/arc.dart';
import 'package:comic_reader_app/models/creator_profile.dart';
import 'package:comic_reader_app/models/download_item.dart';
import 'package:comic_reader_app/models/reading_queue.dart';
import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/arc_provider.dart';
import 'package:comic_reader_app/providers/creator_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/facet_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/read_tab_provider.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/providers/splash_covers_provider.dart';
import 'package:comic_reader_app/providers/stats_provider.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/local_session_store.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'package:image/image.dart' as img;

import 'privacy_fakes.dart';

ReadingSession _session(int id, String series, {DateTime? at}) =>
    ReadingSession(
        id: id,
        comicId: '$series-1',
        seriesId: series,
        seriesName: series,
        comicName: '$series 1',
        coverUrl: '/comics/$series-1/cover',
        startedAt: at ?? DateTime.now().subtract(Duration(minutes: id)),
        pagesRead: 10,
        durationS: 600);

DownloadItem _item(String series, {String source = 'g', int bytes = 100}) =>
    DownloadItem(
        comicId: '$source-$series-1',
        sourceId: source,
        seriesId: series,
        seriesName: series,
        comicName: '$series 1',
        totalBytes: bytes,
        downloadedBytes: bytes,
        status: DownloadStatus.completed,
        addedAt: DateTime(2026));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MirrorDatabase db;
  late FakeServer server;
  setUp(() async {
    db = MirrorDatabase(NativeDatabase.memory());
    server = FakeServer();
    await seedLibrary(db);
  });
  tearDown(() => db.close());

  Future<ProviderContainer> locked(
      {List<dynamic> overrides = const [], Map<String, Object>? prefs}) async {
    final c = await lockContainer(
        db: db,
        server: server,
        overrides: overrides,
        prefs: {
          seriesLocksKey('g'): const SeriesLocks(ids: {'saga'}).encode(),
          ...?prefs,
        });
    addTearDown(c.dispose);
    return c;
  }

  /// What [p] gives closed, then once Face ID said yes.
  Future<(T, T)> both<T>(
      ProviderContainer c, ProviderListenable<AsyncValue<T>> p) async {
    final sub = c.listen(p, (_, _) {});
    addTearDown(sub.close);
    Future<T> settled() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      return (await eventually(sub.read, (v) => v.hasValue && !v.isLoading))
          .requireValue;
    }

    final closed = await settled();
    await c.read(locksOpenProvider.notifier).open('x');
    final open = await settled();
    c.read(locksOpenProvider.notifier).close();
    expect('${await settled()}'.length, '$closed'.length);
    return (closed, open);
  }

  test('the Library and its search', () async {
    final c = await locked();
    final (closed, open) = await both(c, libraryProvider);
    expect(closed.map((s) => s.id), isNot(contains('saga')));
    expect(closed, hasLength(3));
    expect(open, hasLength(4));

    c.read(libraryFilterProvider.notifier).setQuery('sag');
    final (found, foundOpen) = await both(c, libraryProvider);
    expect(found, isEmpty);
    expect(foundOpen.single.id, 'saga');
  });

  test('the comics a search finds, by title, number, people or a near miss',
      () async {
    await db.updateIssuePayloadLocal(
        'saga-2', {'title': 'Ghost Town', 'writer': 'Fiona Staples'});
    await db.updateIssuePayloadLocal('bone-2', {'title': 'Ghost Circles'});
    final c = await locked();
    final sub = c.listen(librarySearchProvider, (_, _) {});
    addTearDown(sub.close);
    final library = c.listen(libraryProvider, (_, _) {});
    addTearDown(library.close);
    Future<List<String>> find(String q) async {
      c.read(libraryFilterProvider.notifier).setQuery(q);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final got = sub.read()!;
      return [...got.seriesIds, for (final i in got.issues) i.id];
    }

    expect(await find('ghost'), ['bone-2']);
    for (final q in ['town', 'staples', 'saga', 'saga 2', 'sagaa', 'gohst town']) {
      expect(await find(q), isEmpty, reason: q);
    }
    await c.read(locksOpenProvider.notifier).open('x');
    expect(await find('ghost'), ['bone-2', 'saga-2']);
    expect(await find('saga 2'), ['saga-2']);
    // Closed with the search still up: gone at once, not after a reload.
    c.read(locksOpenProvider.notifier).close();
    expect(sub.read()!.isEmpty, true);
  });

  test('LCS on the Mac still looks in series names only', () async {
    isMac = true;
    addTearDown(() => isMac = false);
    await db.updateIssuePayloadLocal('bone-2', {'title': 'Ghost Circles'});
    final c = await lockContainer(
        db: db,
        server: server,
        overrides: [macNoFoldersProvider.overrideWithValue(false)]);
    addTearDown(c.dispose);
    final sub = c.listen(libraryProvider, (_, _) {});
    addTearDown(sub.close);
    for (final (q, ids) in [
      ('on', ['bone', 'monstress']), ('ghost', []), ('image', []), ('boen', [])
    ]) {
      c.read(libraryFilterProvider.notifier).setQuery(q);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(sub.read().requireValue.map((s) => s.id), ids, reason: q);
      expect(c.read(librarySearchProvider), isNull);
    }
  });

  test('the filters: a publisher, genre or writer only it has', () async {
    final c = await locked();
    for (final (facet, value) in [
      ('genre', 'Mature'),
      ('writer', 'Brian K. Vaughan')
    ]) {
      final (closed, open) = await both(c, facetProvider(facet));
      expect(closed.map((f) => f.value), isNot(contains(value)));
      expect(open.map((f) => f.value), contains(value));
    }
    final (closed, open) = await both(c, facetProvider('publisher'));
    expect(closed.firstWhere((f) => f.value == 'Image').count, 1);
    expect(open.firstWhere((f) => f.value == 'Image').count, 2);
  });

  test('Read: going on, and what is new', () async {
    final c = await locked();
    final (closed, open) = await both(c, readTabProvider);
    expect(closed.continueReading.map((p) => p.comicId),
        isNot(contains('saga-1')));
    expect(closed.continueReading, hasLength(3));
    expect(closed.recentSeries.map((s) => s.id), isNot(contains('saga')));
    expect(open.continueReading, hasLength(4));
  });

  test('queues', () async {
    await db.upsertQueueLocal(ReadingQueue(
        id: 'q',
        name: 'Weekend',
        seriesIds: const ['bone', 'saga', 'akira'],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026)));
    final c = await locked();
    final (closed, open) = await both(c, queuesProvider);
    expect(closed.single.seriesIds, ['bone', 'akira']);
    expect(open.single.seriesIds, ['bone', 'saga', 'akira']);
  });

  test('a queue changed while it is locked keeps it, here and on the server',
      () async {
    final dir = Directory.systemTemp.createTempSync('privacy_q');
    addTearDown(() => dir.deleteSync(recursive: true));
    final outbox = SyncQueue(queuePath: '${dir.path}/q.json');
    await db.upsertQueueLocal(ReadingQueue(
        id: 'q',
        name: 'Weekend',
        seriesIds: const ['bone', 'saga', 'akira'],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026)));
    final c = await locked();
    c.listen(queuesProvider, (_, _) {});
    final shown = (await c.read(queuesProvider.future)).single;
    final actions = QueueActions(
        db: db,
        outbox: outbox,
        syncEngine: null,
        hidden: () => c.read(hiddenSeriesProvider).ids);
    await actions.removeSeries(shown, 'akira');
    await actions.addSeries(
        shown.copyWith(seriesIds: ['bone']), 'monstress');
    final saved = (await db.watchQueues().first).single;
    expect(saved.seriesIds, ['bone', 'saga', 'monstress']);
    final sent = await outbox.readAll();
    expect((sent.last['payload'] as Map)['series_ids'],
        ['bone', 'saga', 'monstress']);
  });

  test('reading orders: one of only locked comics goes, an empty one stays',
      () async {
    final c = await locked();
    final (closed, open) = await both<List<Arc>>(c, arcsProvider);
    expect(closed.map((a) => a.name),
        unorderedEquals(['Both of them', 'Nothing here yet']));
    final part = closed.firstWhere((a) => a.name == 'Both of them');
    expect(part.present, 1);
    expect(part.coverUrl, isNot(contains('saga')));
    expect(open, hasLength(3));
    final (issues, all) = await both(c, arcIssuesProvider('both'));
    expect(issues.map((i) => i.id), ['bone-1']);
    expect(all, hasLength(2));
  });

  test('creators, review and smart lists', () async {
    final c = await locked();
    final (creators, allCreators) =
        await both<List<CreatorSummary>>(c, creatorsProvider);
    expect(creators.single.name, 'Two books');
    expect(creators.single.seriesIds, ['bone']);
    expect(allCreators, hasLength(2));

    final (review, allReview) = await both(c, reviewQueueProvider);
    expect(review.items.single.seriesId, 'bone');
    expect(allReview.items, hasLength(2));

    final (smart, allSmart) = await both(c, smartFilterSeriesProvider(1));
    expect(smart.single.id, 'bone');
    expect(allSmart, hasLength(2));
  });

  test('covers on the opening picture', () async {
    final docs = Directory.systemTemp.createTempSync('privacy_docs');
    addTearDown(() => docs.deleteSync(recursive: true));
    for (final (id, tall) in [('saga', 40), ('bone', 80)]) {
      File('${docs.path}/covers/g/$id.jpg')
        ..createSync(recursive: true)
        ..writeAsBytesSync(img.encodePng(img.Image(width: 20, height: tall)));
    }
    final c = await locked(overrides: [
      docsDirProvider.overrideWith((_) async => docs.path),
    ]);
    final sub = c.listen(splashCoversProvider, (_, _) {});
    addTearDown(sub.close);
    final covers = await c.read(splashCoversProvider.future);
    expect(covers.map((i) => i.height), [80]);
  });

  test('downloads: not listed, but their room is', () async {
    final c = await locked(overrides: [
      downloadStateProvider.overrideWith((_) => Stream.value(
          DownloadManagerState(
              queue: [_item('saga', source: 'k')],
              completed: [_item('saga', bytes: 700), _item('bone')]))),
    ], prefs: {
      // The other server's own lock hides its series too.
      seriesLocksKey('k'): const SeriesLocks(ids: {'saga'}).encode(),
    });
    c.listen(shownDownloadsProvider, (_, _) {});
    await c.read(downloadStateProvider.future);
    var shown = c.read(shownDownloadsProvider);
    expect(shown.state.completed.single.seriesId, 'bone');
    expect(shown.state.queue, isEmpty);
    expect(shown.lockedBytes, 700);
    await c.read(locksOpenProvider.notifier).open('x');
    shown = c.read(shownDownloadsProvider);
    expect(shown.state.completed, hasLength(2));
    expect(shown.state.queue, hasLength(1));
    expect(shown.lockedBytes, 0);
  });

  test('stats keep the totals and lose the names', () async {
    const period = PeriodStats(
        pagesRead: 50, issuesFinished: 2, seriesCompleted: 0, timeReadS: 900);
    server.stats = const StatsSummary(
      allTime: period,
      thisWeek: period,
      thisMonth: period,
      pagesPerDay: [],
      topGenres: [
        NameCount(name: 'Fantasy', count: 2),
        NameCount(name: 'Mature', count: 1),
      ],
      topPublishers: [NameCount(name: 'Image', count: 2)],
      topSeries: [
        SeriesPages(
            seriesId: 'saga', name: 'Saga', pages: 9, timeReadS: 1, coverUrl: ''),
        SeriesPages(
            seriesId: 'bone', name: 'Bone', pages: 5, timeReadS: 1, coverUrl: ''),
      ],
      topWriters: [NameCount(name: 'Brian K. Vaughan', count: 1)],
      avgSessionS: 60,
      completionRate: CompletionRate(started: 2, completed: 1, ratePercent: 50),
      streak: StreakStats(current: 1, longest: 1),
      hourHistogram: [],
    );
    final c = await locked();
    final (closed, open) = await both(c, statsSummaryProvider);
    expect(closed.allTime.pagesRead, 50);
    expect(closed.topSeries.single.name, 'Bone');
    // Bone is Fantasy and Monstress is Image, so those say nothing of Saga.
    expect(closed.topGenres.map((g) => g.name), ['Fantasy']);
    expect(closed.topPublishers.map((g) => g.name), ['Image']);
    expect(closed.topWriters, isEmpty);
    expect(open.topSeries, hasLength(2));
    expect(open.topWriters, hasLength(1));
  });

  test('the week in panels counts it with no name or cover', () async {
    server.sessions = [_session(1, 'saga'), _session(2, 'bone')];
    final c = await locked();
    final (closed, open) = await both(c, recentSessionsProvider);
    expect(closed, hasLength(2));
    final hidden = closed.first;
    expect(hidden.pagesRead, 10);
    expect('${hidden.comicName}${hidden.seriesName}${hidden.comicId}'
        '${hidden.seriesId}${hidden.coverUrl}', 'A locked series');
    expect(open.first.seriesId, 'saga');
  });

  test('history leaves it out, page after page', () async {
    server.sessions = [
      // A first page of nothing else, then a mix.
      for (var i = 0; i < 25; i++) _session(i, 'saga'),
      for (var i = 25; i < 45; i++) _session(i, i.isEven ? 'saga' : 'bone'),
    ];
    final c = await locked();
    c.listen(statsHistoryProvider, (_, _) {});
    StatsHistoryState now() => c.read(statsHistoryProvider);
    await eventually(now, (s) => s.sessions.isNotEmpty && !s.loading);
    expect(now().hasMore, isTrue);
    c.read(statsHistoryProvider.notifier).loadMore();
    await eventually(now, (s) => !s.loading && !s.hasMore);
    expect(now().sessions, hasLength(10));
    expect(now().sessions.map((s) => s.seriesId).toSet(), {'bone'});
    // Nothing more to ask for: the missing rows don't make it ask forever.
    expect(now().hasMore, isFalse);

    await c.read(locksOpenProvider.notifier).open('x');
    await eventually(now, (s) => s.sessions.length == 20);
    expect(now().sessions.first.seriesId, 'saga');
  });

  test('stats kept on the device (Komga and the others)', () async {
    final docs = Directory.systemTemp.createTempSync('privacy_s');
    addTearDown(() => docs.deleteSync(recursive: true));
    final store = LocalSessionStore('${docs.path}/sessions.json');
    for (final id in ['saga', 'bone']) {
      await store.append(LocalSession(
          comicId: '$id-1',
          seriesId: id,
          startedAt: DateTime.now().subtract(const Duration(minutes: 5)),
          pagesRead: 10,
          durationS: 300));
    }
    final c = await lockContainer(db: db, server: server, sources: const [
      komga
    ], prefs: {
      seriesLocksKey('k'): const SeriesLocks(ids: {'saga'}).encode(),
    }, localSessions: store);
    addTearDown(c.dispose);
    final (closed, open) = await both(c, statsSummaryProvider);
    expect(closed.allTime.pagesRead, 20);
    expect(closed.topSeries.map((s) => s.name), ['Bone']);
    expect(open.topSeries, hasLength(2));
    final (week, _) = await both(c, recentSessionsProvider);
    expect(week, hasLength(2));
    expect(week.where((s) => s.seriesName == 'Saga'), isEmpty);
    c.listen(statsHistoryProvider, (_, _) {});
    await eventually(() => c.read(statsHistoryProvider),
        (s) => s.sessions.isNotEmpty && !s.loading);
    expect(c.read(statsHistoryProvider).sessions.map((s) => s.seriesId),
        ['bone']);
  });

  test('an annual read when it was a series of its own goes with its series',
      () async {
    ReadingSession annual() => ReadingSession(
        id: 9,
        comicId: 'saga-2', // in Saga now
        seriesId: 'saga-annual',
        seriesName: 'Saga Annual',
        comicName: 'Saga Annual 1',
        coverUrl: '/x',
        startedAt: DateTime.now(),
        pagesRead: 4,
        durationS: 60);
    server.sessions = [annual(), _session(2, 'bone')];
    final c = await locked(overrides: [
      downloadStateProvider
          .overrideWith((_) => Stream.value(DownloadManagerState(completed: [
                DownloadItem(
                    comicId: 'saga-2',
                    sourceId: 'g',
                    seriesId: 'saga-annual',
                    seriesName: 'Saga Annual',
                    comicName: 'Saga Annual 1',
                    totalBytes: 50,
                    downloadedBytes: 50,
                    status: DownloadStatus.completed,
                    addedAt: DateTime(2026)),
              ]))),
    ]);
    c.listen(shownDownloadsProvider, (_, _) {});
    final shown = await eventually(() => c.read(shownDownloadsProvider),
        (s) => s.lockedBytes > 0);
    expect(shown.state.completed, isEmpty);
    expect(shown.lockedBytes, 50);
    final (week, _) = await both(c, recentSessionsProvider);
    expect(week.map((s) => s.seriesName), isNot(contains('Saga Annual')));
    c.listen(statsHistoryProvider, (_, _) {});
    await eventually(() => c.read(statsHistoryProvider),
        (s) => s.sessions.isNotEmpty && !s.loading);
    expect(c.read(statsHistoryProvider).sessions.map((s) => s.seriesId),
        ['bone']);
  });

  test('a sync that brings nothing new leaves the lock alone', () async {
    final c = await locked();
    await db.applySync(const SyncResponse(
        serverTime: 6,
        series: [],
        progress: [],
        seriesIds: ['saga', 'bone', 'monstress', 'akira'],
        progressIds: ['saga-1', 'bone-1', 'monstress-1', 'akira-1'],
        complete: false));
    final (closed, _) = await both(c, libraryProvider);
    expect(closed, hasLength(3));
  });
}
