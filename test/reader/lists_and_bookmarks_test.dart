// The reader opened from a bookmark or a reading list, and bookmarks made
// while reading privately.
import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/widgets/jump_back_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

SeriesIssue _comic(String id, String series, int n) => SeriesIssue(
    id: id,
    name: '$series 00$n.cbz',
    number: '$n',
    seriesId: series.toLowerCase(),
    seriesName: series,
    coverUrl: '',
    totalPages: 6,
    status: 'unread');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..settings = {'page_fit': 'fitHeight'}
      ..comics['c1'] = List.filled(10, portraitPage)
      ..comics['c2'] = List.filled(6, portraitPage)
      ..comics['c3'] = List.filled(6, portraitPage),
    (s) => server = s,
    () => server,
  );

  Future<List<int>> kept(WidgetTester t, MirrorDatabase db) async =>
      (await t.runAsync(() => db.bookmarksFor('c1')))!
          .map((b) => b.pageNum)
          .toList();

  Future<void> save(WidgetTester t, ReaderHarness h) async {
    await t.pump();
    await t.runAsync(() => h.notifierOf(t).saveProgressNow());
    await settleImages(t, rounds: 5);
  }

  List<int> savedPages() => [
        for (final r in server.requestsWhere(
            (r) => r.method == 'PUT' && r.path == '/reading/c1'))
          r.jsonBody!['current_page'] as int,
      ];

  group('a private bookmark', () {
    testWidgets('stays out of the library and off the server, and is there '
        'the next time', (t) async {
      final h = await pumpReader(t, server: server, tempDir: env, private: true);
      await settlePage(t);
      h.notifierOf(t).toggleBookmark(2);
      await save(t, h);
      expect(await kept(t, h.mirrorDb), isEmpty);
      expect(server.requests.where((r) => r.method == 'PUT'), isEmpty);
      final prefs = h.containerOf(t).read(sharedPrefsProvider);
      final key = privateMarksKey(h.containerOf(t).read(activeSourceProvider).id);
      expect(prefs.getString(key), '{"c1":[2]}');
      final saved = prefs.getString(key)!;
      await disposeReader(t);

      final again = await pumpReader(t,
          server: server,
          tempDir: env,
          private: true,
          extraPrefs: {key: saved});
      await settlePage(t);
      expect(again.stateOf(t).bookmarks.map((b) => b.pageNum), [2]);
      again.notifierOf(t).toggleBookmark(2);
      await t.pump();
      expect(again.containerOf(t).read(sharedPrefsProvider).getString(key),
          isNull);
      await disposeReader(t);
    });

    testWidgets('read openly, that comic does not show it', (t) async {
      final h = await pumpReader(t, server: server, tempDir: env);
      await settlePage(t);
      h.containerOf(t).read(privateReadingProvider.notifier).saveMarks('c1', [2]);
      await t.pump(const Duration(milliseconds: 10));
      h.notifierOf(t).toggleBookmark(4);
      await save(t, h);
      expect(h.stateOf(t).bookmarks.map((b) => b.pageNum), [4]);
      expect(await kept(t, h.mirrorDb), [4]);
      expect(h.containerOf(t).read(privateReadingProvider).marks,
          {'c1': [2]});
      await disposeReader(t);
    });

    testWidgets('going private takes what was marked this sitting with it',
        (t) async {
      final h = await pumpReader(t, server: server, tempDir: env);
      await settlePage(t);
      h.notifierOf(t).toggleBookmark(1);
      await save(t, h);
      expect(await kept(t, h.mirrorDb), [1]);
      await t.runAsync(() => h.notifierOf(t).setPrivate(true));
      await settleImages(t, rounds: 5);
      expect(await kept(t, h.mirrorDb), isEmpty);
      expect(h.containerOf(t).read(privateReadingProvider).marks,
          {'c1': [1]});
      expect(h.stateOf(t).bookmarks.single.private, isTrue);
      await disposeReader(t);
    });
  });

  group('opened at a bookmark', () {
    testWidgets('the place stays until reading goes on from there', (t) async {
      final h = await pumpReader(t,
          server: server, tempDir: env, initialPage: 7, jumpedFrom: 2);
      await settlePage(t);
      expect(h.stateOf(t).currentPage, 7);
      expect(find.byType(JumpBackChip), findsOne);
      await save(t, h);
      expect(savedPages().where((p) => p != 2), isEmpty);
      await disposeReader(t);
      expect(savedPages().where((p) => p != 2), isEmpty,
          reason: 'closing must not save the bookmarked page');
    });

    testWidgets('page 1 too', (t) async {
      final h = await pumpReader(t,
          server: server, tempDir: env, initialPage: 0, jumpedFrom: 5);
      await settlePage(t);
      await save(t, h);
      await disposeReader(t);
      expect(savedPages().where((p) => p != 5), isEmpty);
    });

    testWidgets('a finished comic stays finished, with nowhere to go back to',
        (t) async {
      final h = await pumpReader(t,
          server: server, tempDir: env, initialPage: 4, jumpedFrom: 10);
      await settlePage(t);
      expect(find.byType(JumpBackChip), findsNothing);
      await save(t, h);
      await disposeReader(t);
      expect(savedPages().where((p) => p != 10), isEmpty);
    });
  });

  group('a reading list', () {
    final run = [
      _comic('c1', 'Saga', 1),
      _comic('c2', 'Bone', 4),
      _comic('c3', 'Akira', 2),
    ];
    setUp(() => newLook = true);
    tearDown(() => newLook = false);

    Future<ReaderHarness> atTheEnd(WidgetTester t,
        {Set<String> hidden = const {}}) async {
      final h = await pumpReader(t,
          server: server,
          tempDir: env,
          initialPage: 9,
          seriesId: 'saga',
          seriesName: 'Saga',
          seriesIssues: run,
          currentIssueIndex: 0,
          listName: 'Crossover',
          extraOverrides: [
            if (hidden.isNotEmpty)
              hiddenSeriesProvider
                  .overrideWithValue(HiddenSeries(hidden, const SeriesLocks())),
          ]);
      await settlePage(t);
      await t.tapAt(Offset(t.view.physicalSize.width / t.view.devicePixelRatio - 20, 300));
      await settleImages(t, rounds: 15);
      return h;
    }

    testWidgets('the end names the next comic with its own series, and opens '
        'it as that series', (t) async {
      await atTheEnd(t);
      expect(find.textContaining('Bone', findRichText: true), findsWidgets);
      expect(find.text('Back to the list'), findsOne);
      await t.tap(find.byKey(const Key('endcard.next')));
      await settleImages(t, rounds: 25);
      final reader = t.widgetList<ReaderScreen>(find.byType(ReaderScreen)).last;
      expect(
          (reader.comicId, reader.seriesId, reader.seriesName, reader.listName),
          ('c2', 'bone', 'Bone', 'Crossover'));
      await disposeReader(t);
    });

    testWidgets('a locked comic is passed over and not named', (t) async {
      await atTheEnd(t, hidden: {'bone'});
      expect(find.textContaining('Bone', findRichText: true), findsNothing);
      expect(find.textContaining('Akira', findRichText: true), findsWidgets);
      await disposeReader(t);
    });
  });
}
