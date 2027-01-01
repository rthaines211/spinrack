import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
import 'fake_comic_server.dart';
import 'harness.dart';

/// The rating ask comes up on the end page, before any button, and never on
/// the same finished issue as a Pro offer.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;
  var asks = 0;

  const channel = MethodChannel('dev.britannio.in_app_review');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(3, portraitPage)
      ..comics['c2'] = List.filled(3, portraitPage)
      ..comics['long'] = List.filled(20, portraitPage),
    (s) => server = s,
    () => server,
  );
  setUp(() {
    isStore = true;
    asks = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'requestReview') asks++;
      return call.method == 'isAvailable' ? true : null;
    });
  });
  tearDown(() {
    isStore = false;
    messenger.setMockMethodCallHandler(channel, null);
  });

  const run = [
    SeriesIssue(id: 'c1', name: 'c1.cbz', coverUrl: '', status: 'unread'),
    SeriesIssue(id: 'c2', name: 'c2.cbz', coverUrl: '', status: 'unread'),
  ];

  Future<ReaderHarness> open(WidgetTester tester,
      {bool series = true,
      bool private = false,
      int finished = 1,
      Map<String, Object> prefs = const {}}) async {
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        initialPage: 2,
        overRoute: true,
        private: private,
        seriesIssues: series ? run : null,
        currentIssueIndex: series ? 0 : null,
        extraPrefs: {
          'review_finished_count': finished,
          // Trials over and offered: nothing of Pro's comes up on its own.
          'zoom_trial_comics': ['x', 'y', 'z'],
          'zoom_trial_offer_shown': true,
          ...prefs,
        },
        extraOverrides: [proStoreProvider.overrideWithValue(FakeProStore())]);
    await settlePage(tester);
    return h;
  }

  Future<void> swipeOn(WidgetTester tester) async {
    await tester.fling(
        find.byType(ReaderScreen), const Offset(-500, 0), 2000);
    await settleImages(tester);
  }

  Future<int> count() async =>
      (await SharedPreferences.getInstance()).getInt('review_finished_count') ?? 0;

  testWidgets('asks on the end page of the 2nd finished issue', (tester) async {
    final h = await open(tester);
    expect(asks, 0);
    await swipeOn(tester);
    expect(h.stateOf(tester).currentPage, 3);
    await tester.pump(const Duration(seconds: 1));
    await settleImages(tester, rounds: 5);
    expect(await count(), 2);
    expect(asks, 1);
    expect(find.byType(ReaderScreen), findsOneWidget);
    await disposeReader(tester);
  });

  testWidgets('not on the end page of the 1st', (tester) async {
    await open(tester, finished: 0);
    await swipeOn(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(await count(), 1);
    expect(asks, 0);
    await disposeReader(tester);
  });

  testWidgets('a private comic never asks', (tester) async {
    await open(tester, private: true, finished: 5);
    await swipeOn(tester);
    await tester.pump(const Duration(seconds: 1));
    await settleImages(tester, rounds: 5);
    expect(asks, 0);
    await disposeReader(tester);
  });

  testWidgets('the last free zoom issue offers Pro, so the rating waits',
      (tester) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'};
    final h = await open(tester, finished: 5, prefs: {
      'zoom_trial_comics': ['x', 'y', 'c1'],
      'zoom_trial_offer_shown': false,
    });
    h.notifierOf(tester);
    tester.state<ReaderScreenState>(find.byType(ReaderScreen));
    for (var i = 0; i < 6 && h.stateOf(tester).currentPage < 3; i++) {
      await swipeOn(tester);
    }
    expect(h.stateOf(tester).currentPage, 3);
    await tester.pump(const Duration(seconds: 1));
    await settleImages(tester, rounds: 5);
    expect(asks, 0);
    await disposeReader(tester);
  });

  testWidgets('no end page (no series): counts and asks on leaving',
      (tester) async {
    final h = await open(tester, series: false);
    expect(h.stateOf(tester).hasSeriesContext, isFalse);
    expect(await count(), 1);
    await tester.dragFrom(const Offset(4, 300), const Offset(200, 0));
    await settleImages(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ReaderScreen), findsNothing);
    expect(await count(), 2);
    expect(asks, 1);
    await disposeReader(tester);
  });

  testWidgets('no series, left before the last page: not counted',
      (tester) async {
    final h = await open(tester, series: false);
    h.notifierOf(tester).goToPage(1);
    await tester.dragFrom(const Offset(4, 300), const Offset(200, 0));
    await settleImages(tester);
    expect(await count(), 1);
    expect(asks, 0);
    await disposeReader(tester);
  });

  testWidgets('scrolling to the bottom is the end page', (tester) async {
    server.settings = {'reading_mode': 'scroll'};
    final h = await open(tester);
    for (var i = 0; i < 12 && h.stateOf(tester).currentPage < 3; i++) {
      await tester.fling(
          find.byType(ReaderScreen), const Offset(0, -500), 3000);
      await settleImages(tester, rounds: 10);
    }
    expect(h.stateOf(tester).currentPage, 3);
    await tester.pump(const Duration(seconds: 1));
    await settleImages(tester, rounds: 5);
    expect(asks, 1);
    await disposeReader(tester);
  });

  testWidgets('Close after the ask offers no Pro as well', (tester) async {
    await open(tester, finished: 2);
    await swipeOn(tester);
    await tester.pump(const Duration(seconds: 1));
    await settleImages(tester, rounds: 5);
    expect(asks, 1);
    await tester.tap(find.text('Close').last);
    await settleImages(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ReaderScreen), findsNothing);
    expect(find.byType(ProSheet), findsNothing);
    await disposeReader(tester);
  });

  group('a long book closed part way', () {
    Future<void> read(WidgetTester tester,
        {required int pages, bool private = false}) async {
      server.settings = {'page_fit': 'fitHeight'};
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          comicId: 'long',
          overRoute: true,
          private: private,
          extraPrefs: {
            'review_reading_days': ['2020-1-1', '2020-1-2', '2020-1-3', '2020-1-4'],
            'zoom_trial_comics': ['x', 'y', 'z'],
            'zoom_trial_offer_shown': true,
          },
          extraOverrides: [proStoreProvider.overrideWithValue(FakeProStore())]);
      await settlePage(tester);
      for (var i = 0; i < pages; i++) {
        await swipeOn(tester);
      }
      expect(h.stateOf(tester).currentPage, pages);
      expect(asks, 0);
      await tester.dragFrom(const Offset(4, 300), const Offset(200, 0));
      await settleImages(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ReaderScreen), findsNothing);
    }

    testWidgets('asks on the fifth day', (tester) async {
      await read(tester, pages: 5);
      expect(asks, 1);
      expect(await count(), 0);
      await disposeReader(tester);
    });

    testWidgets('a peek is no reading day', (tester) async {
      await read(tester, pages: 2);
      expect(asks, 0);
      await disposeReader(tester);
    });

    testWidgets('nor is private reading', (tester) async {
      await read(tester, pages: 5, private: true);
      expect(asks, 0);
      expect(
          (await SharedPreferences.getInstance())
              .getStringList('review_reading_days'),
          hasLength(4));
      await disposeReader(tester);
    });
  });
}
