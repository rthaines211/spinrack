import 'dart:io';

import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/read_tab_provider.dart';
import 'package:comic_reader_app/providers/stats_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/komga_client.dart';
import 'package:comic_reader_app/services/local_session_store.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/reading_session_tracker.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:comic_reader_app/services/sync_queue_drainer.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// This week's pages = 10 x the number of stats fetches; counts session posts.
class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://t', deviceId: 'd');
  int fetches = 0;
  int posts = 0;

  @override
  Future<StatsSummary> fetchStatsSummary() async {
    fetches++;
    return StatsSummary.fromJson({
      'all_time': const <String, dynamic>{},
      'this_week': {'pages_read': fetches * 10},
      'this_month': const <String, dynamic>{},
    });
  }

  @override
  Future<void> postReadingSession({
    required String comicId,
    required String seriesId,
    required DateTime startedAt,
    required int pagesRead,
    required int durationS,
  }) async =>
      posts++;
}

/// Keeps its sessions on the device, as Komga's does.
class _LocalApi extends ApiClient with LocalReaderData {
  _LocalApi(this.sessions) : super(baseUrl: 'http://x', deviceId: 'd');
  @override
  final LocalSessionStore sessions;
  bool offline = false;

  @override
  Future<void> postReadingSession({
    required String comicId,
    required String seriesId,
    required DateTime startedAt,
    required int pagesRead,
    required int durationS,
  }) async {
    if (offline) throw Exception('offline');
    await super.postReadingSession(
        comicId: comicId,
        seriesId: seriesId,
        startedAt: startedAt,
        pagesRead: pagesRead,
        durationS: durationS);
  }
}

void main() {
  test('the tracker reports a recorded session, not one under 5 s', () async {
    final api = _FakeApi();
    var recorded = 0;
    final t = ReadingSessionTracker(
        comicId: 'c', deriveSeriesId: () => 's', initialPage: 0)
      ..updateCaptures(client: api, onRecorded: () => recorded++);
    t.endSessionWithPage(3); // under 5 s: dropped
    await Future<void>.delayed(Duration.zero);
    expect((api.posts, recorded), (0, 0));

    final long = ReadingSessionTracker(
        comicId: 'c', deriveSeriesId: () => 's', initialPage: 0)
      ..updateCaptures(client: api, onRecorded: () => recorded++)
      ..resume(0);
    // Back-date the start past the 5 s minimum.
    long.startedAtForTesting = DateTime.now().subtract(const Duration(seconds: 30));
    long.endSessionWithPage(4);
    await Future<void>.delayed(Duration.zero);
    expect((api.posts, recorded), (1, 1));
  });

  test('a session waiting to be sent says its time zone, and is replayed on '
      'the day it was read', () async {
    await AppLogger.init(logDirFactory: () async => null);
    addTearDown(AppLogger.resetForTest);
    final dir = await Directory.systemTemp.createTemp('sessions');
    addTearDown(() => dir.delete(recursive: true));
    final store = LocalSessionStore('${dir.path}/sessions.json');
    final queue = SyncQueue(queuePath: '${dir.path}/queue.json');
    final api = _LocalApi(store)..offline = true;
    final t = ReadingSessionTracker(
        comicId: 'c', deriveSeriesId: () => 's', initialPage: 0)
      ..updateCaptures(client: api, syncQueue: queue);
    final start = DateTime.now().subtract(const Duration(seconds: 60));
    t.startedAtForTesting = start;
    t.pause(4);
    while (await queue.pendingCount == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final payload = (await queue.readAll()).single['payload'] as Map;
    expect(payload['started_at'], endsWith('Z'));
    expect(payload['duration_s'], 60);

    api.offline = false;
    await SyncQueueDrainer(queue: queue, client: api).drain();
    final kept = (await store.all()).single;
    expect(kept.startedAt.isUtc, isFalse);
    expect(kept.startedAt.isAtSameMomentAs(start), isTrue);
  });

  test('going private takes back what the sitting recorded', () async {
    final dir = await Directory.systemTemp.createTemp('sessions');
    addTearDown(() => dir.delete(recursive: true));
    final store = LocalSessionStore('${dir.path}/sessions.json');
    final queue = SyncQueue(queuePath: '${dir.path}/queue.json');
    final earlier = LocalSession(
        comicId: 'c',
        seriesId: 's',
        startedAt: DateTime(2026, 12, 1),
        pagesRead: 9,
        durationS: 90);
    await store.append(earlier);
    final api = _LocalApi(store);
    var told = 0;
    final t = ReadingSessionTracker(
        comicId: 'c', deriveSeriesId: () => 's', initialPage: 0)
      ..updateCaptures(client: api, syncQueue: queue, onRecorded: () => told++);
    void sitting(int secondsAgo) {
      t.resume(0);
      t.startedAtForTesting =
          DateTime.now().subtract(Duration(seconds: secondsAgo));
      t.pause(4);
    }

    sitting(60);
    api.offline = true;
    sitting(30); // waits to be sent
    await queue.enqueue({'type': 'progress', 'payload': {'comic_id': 'c'}});
    t.private = true;
    await t.takeBack();
    expect([for (final s in await store.all()) s.pagesRead], [9]);
    expect([for (final e in await queue.readAll()) e['type']], ['progress']);
    expect(told, greaterThan(0));
  });

  // The reader posts its session in dispose(), after the Read tab's refetch
  // on pop: This Week kept showing the pages from before the read.
  test('the Read tab refetches stats when a session is recorded', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = MirrorDatabase(NativeDatabase.memory());
    await db.setSyncState('last_server_time', '1');
    final api = _FakeApi();
    final c = ProviderContainer(overrides: [
      hiddenSeriesProvider.overrideWithValue(HiddenSeries.none),
      sharedPrefsProvider.overrideWithValue(prefs),
      mirrorDbProvider.overrideWithValue(db),
      apiClientProvider.overrideWithValue(api),
    ]);
    addTearDown(() async {
      c.dispose();
      await db.close();
    });
    final seen = <int?>[];
    c.listen(readTabProvider,
        (_, next) => seen.add(next.value?.stats?.thisWeek.pagesRead),
        fireImmediately: true);

    await pumpEventQueue();
    expect(seen.last, 10);

    c.read(sessionsRecordedProvider.notifier).bump();
    await pumpEventQueue();
    expect(seen.last, 20);
    // The card keeps the old figure while the new one loads: no blank frame.
    expect(seen.skipWhile((p) => p != 10), isNot(contains(null)));
  });
}
