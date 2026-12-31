// What reaches the Home and Lock Screen widgets, and above all what doesn't.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/app_breadcrumbs.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/stats_provider.dart';
import 'package:comic_reader_app/providers/widget_sync.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:drift/native.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../privacy/privacy_fakes.dart';
import 'home_widgets_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MirrorDatabase db;
  late Directory folder;
  late FakeBridge bridge;
  late FakeServer server;
  late ProviderContainer c;
  late WidgetSync sync;
  var pictures = 0;
  final now = DateTime.now();

  setUp(() async {
    db = MirrorDatabase(NativeDatabase.memory());
    await seedLibrary(db);
    folder = await Directory.systemTemp.createTemp('widgets');
    bridge = FakeBridge(folder.path);
    server = FakeServer()
      ..stats = statsWith(streak: 6, best: 14)
      ..sessions = [
        sessionOf('saga', now, 12),
        sessionOf('bone', now.subtract(const Duration(days: 1)), 5),
      ];
    pictures = 0;
  });

  Future<void> start(
      {bool pro = true,
      SeriesLocks locks = const SeriesLocks(),
      List<ServerSource> sources = const [lcs],
      Map<String, Object> prefs = const {}}) async {
    c = await lockContainer(db: db, server: server, sources: sources, prefs: {
      if (!locks.isEmpty) seriesLocksKey('g'): locks.encode(),
      ...prefs,
    }, overrides: [
      proProvider.overrideWith(() => TestPro(pro)),
      widgetBridgeProvider.overrideWithValue(bridge),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
    ]);
    sync = WidgetSync(c,
        wait: const Duration(milliseconds: 20),
        png: (ImageProvider image, int width) async {
      pictures++;
      return Uint8List.fromList(utf8.encode('$width'));
    });
    await sync.start();
  }

  tearDown(() async {
    sync.dispose();
    // A write still running would use the folder while it's being deleted.
    await sync.flush();
    c.dispose();
    await db.close();
    await folder.delete(recursive: true);
  });

  File file() => File('${folder.path}/widgets.json');
  Map<String, Object?> shown() => jsonDecode(file().readAsStringSync());
  List<String> covers() {
    final d = Directory('${folder.path}/covers');
    return d.existsSync()
        ? [for (final f in d.listSync()) f.uri.pathSegments.last]
        : [];
  }

  String? title() => (shown()['reading'] as Map?)?['title'] as String?;
  Map<String, Object?> today() =>
      (shown()['days'] as List).first as Map<String, Object?>;

  /// [id] was read last.
  Future<void> readNow(String id, {int page = 9}) => db.applySync(SyncResponse(
        serverTime: 6,
        series: const [],
        progress: [
          {
            'comic_id': id,
            'current_page': page,
            'total_pages': 20,
            'updated_at': '2026-12-30T00:00:00Z',
          },
        ],
        seriesIds: const ['saga', 'bone', 'monstress', 'akira'],
        progressIds: const ['saga-1', 'bone-1', 'monstress-1', 'akira-1'],
        arcs: const [],
        arcIds: const [],
      ));

  test('the comic read last, its place and its cover', () async {
    await readNow('bone-1');
    await start();
    expect(title(), 'Bone #1');
    final r = shown()['reading'] as Map;
    expect(r['place'], 'Page 10 of 20');
    expect(r['left'], contains('min left'));
    expect(covers(), contains(r['cover']));
    expect(Uri.parse(r['url'] as String).queryParameters,
        {'id': 'bone-1', 'source': 'g'});
    expect(bridge.reloads, 1);
  });

  test('the week and the streak', () async {
    await start();
    expect(today()['pages'], 17);
    expect(today()['streakTitle'], '6 days in a row');
    expect(today()['streakLine'], 'in a row, best is 14');
  });

  test('without Pro nothing of the reader leaves the app', () async {
    await start(pro: false);
    expect(shown(), {'v': 1, 'pro': false});
    expect(covers(), isEmpty);
    expect(pictures, 0);
  });

  test('Pro bought, then gone', () async {
    await start(pro: false);
    (c.read(proProvider.notifier) as TestPro).set(true);
    await eventually(title, (t) => t != null);
    expect(shown()['pro'], true);
    expect(covers(), isNotEmpty);
    (c.read(proProvider.notifier) as TestPro).set(false);
    await eventually(shown, (s) => s['pro'] == false);
    await eventually(covers, (c) => c.isEmpty);
    expect(file().readAsStringSync(), '{"v":1,"pro":false}');
    expect(covers(), isEmpty);
  });

  group('a locked series', () {
    test('never shows: the next comic does', () async {
      await readNow('saga-1');
      await start(locks: const SeriesLocks(ids: {'saga'}));
      expect(title(), isNot(contains('Saga')));
      expect(title(), isNotNull);
      expect(file().readAsStringSync().toLowerCase(), isNot(contains('saga')));
      // Its pages still count, as in Stats.
      expect(today()['pages'], 17);
    });

    test('also not while the locks are open in the app', () async {
      await readNow('saga-1');
      await start(locks: const SeriesLocks(ids: {'saga'}));
      await c.read(locksOpenProvider.notifier).open('test');
      expect(c.read(hiddenSeriesProvider).isEmpty, isTrue);
      c.read(sessionsRecordedProvider.notifier).bump();
      await sync.flush();
      expect(file().readAsStringSync().toLowerCase(), isNot(contains('saga')));
    });

    test('goes the moment it is locked, its cover too', () async {
      await readNow('saga-1');
      await start();
      expect(title(), 'Saga #1');
      final cover = (shown()['reading'] as Map)['cover'];
      final saga = (await db.watchLibrary().first)
          .firstWhere((m) => m.series.id == 'saga')
          .series;
      c.read(seriesLocksProvider.notifier).setLocked(saga, true);
      await eventually(title, (t) => t != 'Saga #1');
      await sync.flush();
      expect(file().readAsStringSync().toLowerCase(), isNot(contains('saga')));
      expect(covers(), isNot(contains(cover)));
    });

    test('by rule', () async {
      await readNow('monstress-1');
      await start(
          locks: const SeriesLocks(rules: [LockRule(LockBy.publisher, 'Image')]));
      final all = file().readAsStringSync().toLowerCase();
      expect(all, isNot(contains('saga')));
      expect(all, isNot(contains('monstress')));
      expect(title(), isNotNull);
    });

    test('with every comic locked there is nothing to keep reading', () async {
      await start(
          locks: const SeriesLocks(ids: {'saga', 'bone', 'monstress', 'akira'}));
      expect(shown()['reading'], isNull);
      expect(shown()['hasComics'], true);
      expect(covers(), isEmpty);
    });

    test('a comic the library does not know stays out while anything is locked',
        () async {
      await db.applySync(SyncResponse(
        serverTime: 7,
        series: const [],
        progress: const [
          {
            'comic_id': 'gone-1',
            'current_page': 3,
            'total_pages': 20,
            'updated_at': '2026-12-30T00:00:00Z',
          },
        ],
        seriesIds: const ['saga', 'bone', 'monstress', 'akira'],
        progressIds: const ['gone-1', 'saga-1', 'bone-1'],
        arcs: const [],
        arcIds: const [],
      ));
      await start(locks: const SeriesLocks(ids: {'saga'}));
      expect((shown()['reading'] as Map)['comic'], 'bone-1');
    });
  });

  test('a comic being read privately stays out', () async {
    await readNow('bone-1');
    await start();
    expect(title(), 'Bone #1');
    c.read(privateReadingProvider.notifier).savePlace('bone-1', 12, 20);
    await eventually(title, (t) => t != 'Bone #1');
    expect(title(), isNot('Bone #1'));
  });

  test('page turns wait for the reader to close', () async {
    await readNow('bone-1');
    await start();
    final before = bridge.reloads;
    final crumbs = c.read(appBreadcrumbsProvider.notifier)
      ..readerOpened(comicId: 'bone-1', totalPages: 20, initialPage: 9);
    await readNow('bone-1', page: 14);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(bridge.reloads, before);
    crumbs.readerClosed();
    await eventually(() => (shown()['reading'] as Map)['page'], (p) => p == 15);
    expect((shown()['reading'] as Map)['page'], 15);
  });

  test('what is recorded once the app is left shows, the reader still open',
      () async {
    await start();
    final crumbs = c.read(appBreadcrumbsProvider.notifier)
      ..readerOpened(comicId: 'bone-1', totalPages: 20, initialPage: 9);
    final binding = TestWidgetsFlutterBinding.instance;
    void go(List<AppLifecycleState> states) =>
        states.forEach(binding.handleAppLifecycleStateChanged);
    addTearDown(() => go([AppLifecycleState.resumed]));
    go([AppLifecycleState.inactive, AppLifecycleState.hidden,
        AppLifecycleState.paused]);
    await sync.flush();
    // The reader's session arrives after the app was hidden.
    server.sessions = [...server.sessions, sessionOf('bone', now, 10)];
    server.stats = statsWith(streak: 7, best: 14);
    c.read(sessionsRecordedProvider.notifier).bump();
    await eventually(() => today()['pages'], (p) => p == 27);
    expect(today()['pages'], 27);
    expect(today()['streak'], 7);
    await sync.flush(); // that write is all done

    // Back in the app, they wait for the reader to close again.
    go([AppLifecycleState.hidden, AppLifecycleState.inactive,
        AppLifecycleState.resumed]);
    final before = bridge.reloads;
    await readNow('bone-1', page: 14);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(bridge.reloads, before);
    crumbs.readerClosed();
  });

  test('nothing new, nothing written', () async {
    await start();
    final (reloads, drawn) = (bridge.reloads, pictures);
    await sync.flush();
    expect(bridge.reloads, reloads);
    expect(pictures, drawn);
  });

  test("the last week stays while the server can't be asked", () async {
    await start();
    sync.dispose();
    c.dispose();
    server.stats = null; // it fails
    await start(locks: const SeriesLocks(ids: {'saga'}));
    expect(today()['pages'], 17);
    expect(today()['streak'], 6);
    expect(file().readAsStringSync().toLowerCase(), isNot(contains('saga')));
  });

  test("another server's week is not this one's", () async {
    await start();
    sync.dispose();
    c.dispose();
    server.stats = null;
    await start(sources: [
      const ServerSource(
          id: 'other',
          name: 'LCS 2',
          type: SourceType.custom,
          baseUrl: 'http://other',
          authType: AuthType.none)
    ]);
    expect(today()['pages'], 0);
    expect(shown()['source'], 'other');
  });

  test('just added: new and unread, newest first', () async {
    String days(int n) =>
        now.toUtc().subtract(Duration(days: n)).toIso8601String();
    await db.applySync(SyncResponse(
      serverTime: 8,
      series: [
        for (final (id, age) in [('two', 2), ('one', 1), ('old', 40)])
          {
            'id': id,
            'name': 'Series $id',
            'folder_path': '/c/$id',
            'issue_count': 1,
            'cover_url': '/series/$id/cover',
            'created_at': days(age),
            'updated_at': days(age),
            'issues': [
              {'id': '$id-1', 'name': '$id 001.cbz', 'number': '1', 'total_pages': 20},
            ],
          },
      ],
      progress: const [],
      seriesIds: const ['saga', 'bone', 'monstress', 'akira', 'one', 'two', 'old'],
      progressIds: const ['saga-1', 'bone-1', 'monstress-1', 'akira-1'],
      arcs: const [],
      arcIds: const [],
    ));
    await start(locks: const SeriesLocks(ids: {'two'}));
    expect([for (final a in shown()['added'] as List) (a as Map)['name']],
        ['Series one']);
    c.read(seriesLocksProvider.notifier).setLocked(
        (await db.watchLibrary().first)
            .firstWhere((m) => m.series.id == 'two')
            .series,
        false);
    await eventually(() => (shown()['added'] as List).length, (n) => n == 2);
    expect([for (final a in shown()['added'] as List) (a as Map)['name']],
        ['Series one', 'Series two']);
  });

  test('no server yet', () async {
    await start(sources: [
      const ServerSource(
          id: 'none',
          name: '',
          type: SourceType.custom,
          baseUrl: '',
          authType: AuthType.none)
    ]);
    expect(shown()['hasComics'], false);
    expect(shown()['reading'], isNull);
    expect(today()['streakTitle'], 'Start a streak');
  });

  test('a build with no shared folder does nothing', () async {
    bridge = FakeBridge(null);
    await start();
    expect(file().existsSync(), isFalse);
  });
}
