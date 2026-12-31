// Reading privately: the server hears nothing, Read shows nothing, and the
// place is still there.
import 'dart:async';
import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:comic_reader_app/widgets/reader_toolbar.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

class _NoPro extends ProNotifier {
  @override
  bool build() => false;
  void unlock() => state = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..settings = {'page_fit': 'fitHeight'}
      ..comics['c1'] = List.filled(6, portraitPage)
      ..comics['c2'] = List.filled(6, portraitPage),
    (s) => server = s,
    () => server,
  );

  /// Everything that tells the server, or the next sync, that this was read.
  List<String> told() => [
        for (final r in server.requests)
          if (r.method != 'GET' && r.path != '/settings') '$r',
      ];

  /// The same without the remote's copy of the page on screen, which a comic
  /// read openly sends on every turn.
  List<String> saved() =>
      told().where((r) => !r.endsWith('/remote/state')).toList();

  /// Closes the reader and gives what it still sends the time to arrive.
  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await settleImages(t, rounds: 20);
    await disposeReader(t);
  }

  Future<void> expectNoTrace(WidgetTester t, ReaderHarness h) async {
    expect(told(), isEmpty);
    expect(await t.runAsync(() => h.syncQueue.readAll()), isEmpty);
    expect(
        await t.runAsync(
            () => h.mirrorDb.select(h.mirrorDb.progressRows).get()),
        isEmpty);
    expect(await t.runAsync(() => h.mirrorDb.watchReadingList().first),
        isEmpty);
  }

  Future<void> go(WidgetTester t, ReaderHarness h, int page) async {
    h.notifierOf(t).goToPage(page);
    await t.pump();
    await t.runAsync(() => h.notifierOf(t).saveProgressNow());
    await settleImages(t, rounds: 5);
  }

  PrivateReading privacyOf(WidgetTester t, ReaderHarness h) =>
      h.containerOf(t).read(privateReadingProvider);

  const issues = [
    SeriesIssue(id: 'c1', name: 'c1.cbz', coverUrl: '', status: 'unread'),
    SeriesIssue(id: 'c2', name: 'c2.cbz', coverUrl: '', status: 'unread'),
  ];

  testWidgets('turning pages leaves no trace, and the place comes back',
      (t) async {
    var h = await pumpReader(t, server: server, tempDir: env, private: true);
    await settlePage(t);
    await go(t, h, 3);
    expect(privacyOf(t, h).places, {'c1': 3});
    await expectNoTrace(t, h);
    final kept = h.containerOf(t).read(privateReadingProvider).places;
    final source = h.containerOf(t).read(activeSourceProvider).id;
    final db = h.mirrorDb;
    await close(t);
    await expectNoTrace(t, h);

    // Opened again from the Library, with no word about private: it goes on
    // privately, at that page.
    h = await pumpReader(t,
        server: server,
        tempDir: env,
        mirrorDb: db,
        extraPrefs: {privatePlacesKey(source): '{"c1": ${kept['c1']}}'});
    await settlePage(t);
    expect(h.stateOf(t).currentPage, 3);
    await go(t, h, 4);
    await expectNoTrace(t, h);
    await close(t);
  });

  testWidgets('the last turn before closing is kept, and nowhere else',
      (t) async {
    final h = await pumpReader(t, server: server, tempDir: env, private: true);
    await settlePage(t);
    final container = h.containerOf(t);
    final prefs = container.read(sharedPrefsProvider);
    h.notifierOf(t).goToPage(2); // its save is still waiting
    await t.pump();
    await close(t);
    expect(
        prefs.getKeys().where((k) => k.startsWith('private_places_')).map(prefs.getString),
        ['{"c1":2}']);
    await expectNoTrace(t, h);
  });

  testWidgets('minutes read are not counted', (t) async {
    final h = await pumpReader(t, server: server, tempDir: env, private: true);
    await settlePage(t);
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5500)));
    h.notifierOf(t).goToPage(2);
    await t.pump();
    await close(t);
    await expectNoTrace(t, h);
  });

  testWidgets('and are counted when it is not private', (t) async {
    // Proves that the test above would see one.
    final h = await pumpReader(t, server: server, tempDir: env);
    await settlePage(t);
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5500)));
    h.notifierOf(t).goToPage(2);
    await t.pump();
    await close(t);
    expect(told(), contains('POST /reading/sessions'));
    expect(told(), contains('PUT /reading/c1'));
  });

  testWidgets('finished, it is not marked read and opens at the start again; '
      'the next issue is private too', (t) async {
    final commands = StreamController<Map<String, dynamic>>.broadcast();
    addTearDown(commands.close);
    final h = await pumpReader(t,
        server: server,
        tempDir: env,
        private: true,
        seriesIssues: issues,
        currentIssueIndex: 0,
        remoteCommands: () => commands.stream);
    await settlePage(t);
    await go(t, h, 5);
    await settleImages(t, rounds: 20); // the pages slide by on the way
    expect(privacyOf(t, h).places, {'c1': 5});
    // The remote's "next issue" is the reader's own way on.
    final container = h.containerOf(t);
    commands.add({'type': 'nextIssue'});
    await settleImages(t, rounds: 20);
    expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).comicId, 'c2');
    expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).private, isTrue);
    expect(container.read(privateReadingProvider).places, isEmpty);
    await expectNoTrace(t, h);
    await close(t);
    await expectNoTrace(t, h);
  });

  testWidgets('with every comic private, no asking needed', (t) async {
    final h = await pumpReader(t,
        server: server, tempDir: env, extraPrefs: {'private_reading': true});
    await settlePage(t);
    await go(t, h, 2);
    await expectNoTrace(t, h);
    expect(find.text('Reading privately'), findsNothing);
    await close(t);
  });

  testWidgets('offline too: nothing waits to be sent', (t) async {
    server.failProgressWrites = true;
    final h = await pumpReader(t, server: server, tempDir: env, private: true);
    await settlePage(t);
    await go(t, h, 3);
    await expectNoTrace(t, h);
    await close(t);
  });

  group('turned on in the reader', () {
    /// From the reader's own menu.
    Future<void> turn(WidgetTester t, String label) async {
      t.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
      await t.pump(const Duration(milliseconds: 260));
      await t.pump(const Duration(milliseconds: 350));
      await t.tap(find.bySemanticsLabel('More'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.ensureVisible(find.text(label));
      await t.pump();
      await t.tap(find.text(label));
      await settleImages(t, rounds: 8);
    }

    testWidgets('a comic started now leaves Read again', (t) async {
      final h = await pumpReader(t, server: server, tempDir: env);
      await settlePage(t);
      await go(t, h, 2);
      expect(await t.runAsync(() => h.mirrorDb.watchReadingList().first),
          hasLength(1));
      await turn(t, 'Read privately');
      expect(await t.runAsync(() => h.mirrorDb.watchReadingList().first),
          isEmpty);
      expect(saved().last, 'DELETE /reading/batch');
      expect(privacyOf(t, h).places, {'c1': 2});
      final before = saved().length;
      await go(t, h, 4);
      expect(saved(), hasLength(before));
      await close(t);
      expect(saved(), hasLength(before));
    });

    testWidgets('one begun before goes back to the page it had', (t) async {
      var h = await pumpReader(t, server: server, tempDir: env);
      await settlePage(t);
      await go(t, h, 1);
      final db = h.mirrorDb;
      await close(t);

      h = await pumpReader(t,
          server: server, tempDir: env, mirrorDb: db, initialPage: 1);
      await settlePage(t);
      await go(t, h, 4);
      await turn(t, 'Read privately');
      final row = await t.runAsync(() => db.progressForComic('c1'));
      expect(row!.currentPage, 1);
      final last = server.requests.lastWhere((r) => r.path == '/reading/c1');
      expect(last.jsonBody!['current_page'], 1);
      expect(privacyOf(t, h).places, {'c1': 4});

      // And off again: this page is saved like any other.
      await turn(t, 'Stop reading privately');
      expect((await t.runAsync(() => db.progressForComic('c1')))!.currentPage,
          4);
      expect(privacyOf(t, h).places, isEmpty);
      expect(h.stateOf(t).currentPage, 4);
      await close(t);
    });

    testWidgets('one begun before keeps its spot on Read, after a sync too',
        (t) async {
      final db = MirrorDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      SyncResponse sync(String c1At) => SyncResponse(
            serverTime: 1,
            series: const [],
            progress: [
              for (final (id, at) in [('c1', c1At), ('c2', '2026-12-02T00:00:00Z')])
                {
                  'comic_id': id,
                  'current_page': 1,
                  'total_pages': 6,
                  'updated_at': at,
                },
            ],
            seriesIds: const [],
            progressIds: const ['c1', 'c2'],
            arcs: const [],
            arcIds: const [],
          );
      Future<List<String>> read() async => [
            for (final p
                in (await t.runAsync(() => db.watchReadingList().first))!)
              '${p.comicId} ${p.currentPage}',
          ];
      await t.runAsync(() => db.applySync(sync('2026-12-01T00:00:00Z')));
      final h = await pumpReader(t,
          server: server, tempDir: env, mirrorDb: db, initialPage: 1);
      await settlePage(t);
      await go(t, h, 4);
      expect(await read(), ['c1 4', 'c2 1']);
      await turn(t, 'Read privately');
      expect(await read(), ['c2 1', 'c1 1']);
      // The server dates the page by when it was put back.
      await t.runAsync(() => db.applySync(sync('2026-12-30T00:00:00Z')));
      expect(await read(), ['c2 1', 'c1 1']);
      // Read openly again, it moves up like any other.
      await turn(t, 'Stop reading privately');
      expect(await read(), ['c1 4', 'c2 1']);
      await close(t);
    });

    testWidgets('is Pro', (t) async {
      isStore = true;
      addTearDown(() => isStore = false);
      final h = await pumpReader(t,
          server: server,
          tempDir: env,
          extraOverrides: [proProvider.overrideWith(_NoPro.new)]);
      await settlePage(t);
      await turn(t, 'Read privately');
      expect(find.byType(ProSheet), findsOneWidget);
      expect(h.containerOf(t).read(privateReadingProvider.notifier).covers('c1'),
          isFalse);
      // Bought there: private from here on, as tapped.
      (h.containerOf(t).read(proProvider.notifier) as _NoPro).unlock();
      await settleImages(t, rounds: 10);
      expect(find.byType(ProSheet), findsNothing);
      expect(h.containerOf(t).read(privateReadingProvider.notifier).covers('c1'),
          isTrue);
      await close(t);
    });
  });

  testWidgets('the reader says so, and tells the lock which series is open',
      (t) async {
    final h = await pumpReader(t,
        server: server, tempDir: env, private: true, seriesId: 's9');
    await settlePage(t);
    final c = h.containerOf(t);
    expect(c.read(privateComicsProvider).onScreen.value, 1);
    expect(c.read(lockedPlacesProvider).showsAny({'s9'}), isTrue);
    t.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await settleImages(t, rounds: 10);
    expect(t.widget<ReaderTopBar>(find.byType(ReaderTopBar).first).private,
        isTrue);
    final comics = c.read(privateComicsProvider);
    final places = c.read(lockedPlacesProvider);
    await close(t);
    expect(comics.onScreen.value, 0);
    expect(places.showsAny({'s9'}), isFalse);
  });
}
