// Each of these decodes several full-size pages.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
import 'fake_comic_server.dart';
import 'harness.dart';

/// What the reader says about guided zoom by itself: the free note's way to
/// Pro, the line at a two-page spread, the sample's ending, the offer after a
/// finished comic, and that no two of them come close together.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  setUp(() => isStore = newLook = true);
  tearDown(() => isStore = newLook = false);
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(4, portraitPage)
      ..comics['wide'] = [portraitPage, landscapeSpread, landscapeSpread]
      ..comics[sampleComicId] = List.filled(3, portraitPage)
      ..settings = {'page_fit': 'fitHeight', 'zoom_mode': 'off'},
    (s) => server = s,
    () => server,
  );

  const over = {
    zoomTrialKey: ['a', 'b', 'd'],
    'zoom_trial_offer_shown': true,
  };
  int ago(Duration d) =>
      DateTime.now().subtract(d).millisecondsSinceEpoch;
  Future<SharedPreferences> saved() => SharedPreferences.getInstance();

  Future<ReaderHarness> open(WidgetTester t,
      {String comic = 'c1',
      Map<String, Object> prefs = const {},
      int page = 0,
      bool private = false,
      bool local = false,
      List<String>? series}) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final h = await pumpReader(t,
        server: server,
        tempDir: env,
        comicId: comic,
        initialPage: page,
        private: private,
        overRoute: true,
        seriesId: series == null ? null : 's1',
        seriesIssues: series == null
            ? null
            : [
                for (final (i, id) in series.indexed)
                  SeriesIssue(
                      id: id,
                      name: 'Moth Season 00${i + 1}.cbz',
                      number: '${i + 1}',
                      coverUrl: '/comics/$id/cover',
                      status: 'unread',
                      totalPages: 4),
              ],
        currentIssueIndex: series == null ? null : 0,
        extraPrefs: {'reader_zone_peek': false, ...prefs},
        extraOverrides: [
          proStoreProvider.overrideWithValue(FakeProStore()),
          wallCoversProvider.overrideWith((_) async => const []),
          coverColorProvider.overrideWith((ref, id) => CoverColor.none),
          if (local) isLocalSourceProvider.overrideWithValue(true),
        ]);
    await settleImages(t);
    await t.pump(const Duration(seconds: 1));
    return h;
  }

  Future<void> next(WidgetTester t) async {
    await t.fling(find.byType(PageView).first, const Offset(-300, 0), 2000);
    await settleImages(t);
    await t.pump(const Duration(seconds: 1));
    await settleImages(t, rounds: 5);
  }

  final seePro = find.text('See Pro');

  group('the free note', () {
    testWidgets('leads to the Pro page', (t) async {
      server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'};
      await open(t);
      expect(find.textContaining('free for this issue (1 of 3)'), findsOneWidget);
      await t.tap(seePro);
      await t.pump();
      await settleImages(t);
      expect(find.byType(ProSheet), findsOneWidget);
      await disposeReader(t);
    });

    for (final (why, prefs) in [
      ('right after another word about zoom', {zoomWordKey: 0}),
      ('in the last free issue, whose end page offers it',
          {zoomTrialKey: ['a', 'b']}),
    ]) {
      testWidgets('is only a note $why', (t) async {
        server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'};
        await open(t, prefs: {
          ...prefs,
          if (prefs.containsKey(zoomWordKey))
            zoomWordKey: ago(const Duration(minutes: 2)),
        });
        expect(find.textContaining('free for this issue'), findsOneWidget);
        expect(seePro, findsNothing);
        await disposeReader(t);
      });
    }
  });

  group('a two-page spread after the free issues', () {
    final hint = find.textContaining('zooms through a wide page');

    testWidgets('says so once, with a way to Pro', (t) async {
      await open(t, comic: 'wide', prefs: over);
      expect(hint, findsNothing, reason: 'a page of one');
      await next(t);
      expect(hint, findsOneWidget);
      await t.tap(seePro);
      await t.pump();
      await settleImages(t);
      expect(find.byType(ProSheet), findsOneWidget);
      expect((await saved()).getBool('spread_hint_shown'), isTrue);
      await disposeReader(t);
    });

    testWidgets('waits, unused, right after another word about zoom',
        (t) async {
      await open(t, comic: 'wide', page: 1, prefs: {
        ...over,
        zoomWordKey: ago(const Duration(minutes: 9)),
      });
      expect(hint, findsNothing);
      expect((await saved()).getBool('spread_hint_shown'), isNull);
      await (await saved())
          .setInt(zoomWordKey, ago(const Duration(minutes: 11)));
      await next(t);
      expect(hint, findsOneWidget);
      await disposeReader(t);
    });

    for (final (why, prefs, private) in [
      ('said before', {...over, 'spread_hint_shown': true}, false),
      ('free issues left', {zoomTrialKey: ['a'], zoomStartedKey: true}, false),
      ('Pro', {...over, 'pro_unlocked': true}, false),
      ('private reading', over, true),
    ]) {
      testWidgets('nothing: $why', (t) async {
        await open(t, comic: 'wide', page: 1, prefs: prefs, private: private);
        expect(hint, findsNothing);
        await disposeReader(t);
      });
    }
  });

  group('the sample comic ends with', () {
    for (final look in [true, false]) {
      testWidgets('what zoom did and an import button, look D $look',
          (t) async {
        newLook = look;
        server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'};
        await open(t,
            comic: sampleComicId,
            page: 2,
            local: true,
            series: [sampleComicId],
            prefs: {'review_finished_count': 5});
        await next(t);
        expect(find.textContaining('Guided zoom took you through it'),
            findsOneWidget);
        expect(find.textContaining('free in your next 3 comics'), findsOneWidget);
        expect(find.textContaining('Now add comics of your own.'), findsOneWidget);
        expect(find.text('Import comics from Files'), findsOneWidget);
        expect(find.byKey(const Key('endcard.pro')), findsNothing);
        await t.ensureVisible(find.byKey(const Key('endcard.backToSeries')));
        await t.tap(find.byKey(const Key('endcard.backToSeries')));
        await settleImages(t);
        await t.pump(const Duration(seconds: 1));
        await settleImages(t);
        expect(find.byType(ProSheet), findsNothing);
        final prefs = await saved();
        expect(prefs.getString('review_asked_version'), isNull);
        expect(prefs.getBool('pro_offer_after_finish_shown'), isNull);
        await disposeReader(t);
      });
    }

    testWidgets('no word of zoom when it was off', (t) async {
      await open(t,
          comic: sampleComicId,
          page: 2,
          local: true,
          series: [sampleComicId],
          prefs: {zoomSampleKey: true});
      await next(t);
      expect(find.textContaining('That was the whole sample.'), findsOneWidget);
      expect(find.textContaining('Guided zoom'), findsNothing);
      expect(find.text('Import comics from Files'), findsOneWidget);
      await disposeReader(t);
    });

    testWidgets('the usual page when another comic follows', (t) async {
      await open(t,
          comic: sampleComicId,
          page: 3,
          local: true,
          series: [sampleComicId, 'c1'],
          prefs: {zoomSampleKey: true});
      expect(find.byKey(const Key('endcard.next')), findsOneWidget);
      expect(find.text('Import comics from Files'), findsNothing);
      await disposeReader(t);
    });
  });

  group('the offer after the 3rd finished comic', () {
    const third = {
      ...over,
      'review_finished_count': 3,
      'review_asked_version': 'any',
    };
    const used = 'pro_offer_after_finish_shown';

    Future<void> close(WidgetTester t) async {
      await t.tap(find.byKey(const Key('endcard.close')));
      await settleImages(t, rounds: 5);
      await t.pump(const Duration(milliseconds: 100));
      expect((await saved()).getBool(used), isNull, reason: 'not on screen yet');
    }

    testWidgets('is used up once its page is there', (t) async {
      await open(t, page: 4, series: ['c1'], prefs: third);
      await close(t);
      await t.pump(const Duration(milliseconds: 700));
      await t.pump();
      expect(find.byType(ProSheet), findsOneWidget);
      expect((await saved()).getBool(used), isTrue);
      await disposeReader(t);
    });

    testWidgets('stays due when the app is left first', (t) async {
      await open(t, page: 4, series: ['c1'], prefs: third);
      await close(t);
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump(const Duration(seconds: 1));
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump();
      expect(find.byType(ProSheet), findsNothing);
      expect((await saved()).getBool(used), isNull);
      await disposeReader(t);
    });

    testWidgets('stays due right after another word about zoom', (t) async {
      await open(t, page: 4, series: ['c1'], prefs: {
        ...third,
        zoomWordKey: ago(const Duration(minutes: 1)),
      });
      await close(t);
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(ProSheet), findsNothing);
      expect((await saved()).getBool(used), isNull);
      await disposeReader(t);
    });
  });

  testWidgets('right after its end page made the offer, zoom goes quietly',
      (t) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'};
    await open(t, prefs: {...over, zoomWordKey: ago(const Duration(minutes: 1))});
    expect(find.text(zoomTrialOver), findsNothing);
    expect(find.byType(ProSheet), findsNothing);
    await disposeReader(t);
  });

  test('a clock set back holds nothing up', () async {
    SharedPreferences.setMockInitialValues({
      zoomWordKey:
          DateTime.now().add(const Duration(days: 9)).millisecondsSinceEpoch,
    });
    expect(zoomWordDue(await SharedPreferences.getInstance()), isTrue);
  });
}
