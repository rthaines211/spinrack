import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/connected_devices_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/widgets/end_card.dart';
import 'package:comic_reader_app/widgets/page_reader.dart';
import 'package:comic_reader_app/widgets/retry_page.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:comic_reader_app/widgets/spread_reader.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

class _NoDevices extends ConnectedDevicesNotifier {
  @override
  Future<void> refresh() async => state = const [];
}

/// Reading in the LCS window: the mouse wheel, a resized window, a page that
/// didn't load, the clock while hidden, quitting, and keys on the end page.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(5, portraitPage)
      ..comics['c2'] = List.filled(3, portraitPage)
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  const issues = [
    SeriesIssue(id: 'c1', name: 'c1.cbz', number: '1', coverUrl: '', status: 'unread'),
    SeriesIssue(id: 'c2', name: 'c2.cbz', number: '2', coverUrl: '', status: 'unread'),
  ];

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 2; i++) {
      await settleImages(tester, rounds: 6);
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Matrix4 zoom(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
      .transformationController!
      .value;

  Future<void> wheel(WidgetTester tester, double dy, {double dx = 0}) async {
    await tester.sendEventToBinding(PointerScrollEvent(
        position: tester.getCenter(find.byType(ReaderScreen).last),
        scrollDelta: Offset(dx, dy)));
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> pause(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 450));

  Future<void> toChannel(WidgetTester tester, String method, Object? args) =>
      binding.defaultBinaryMessenger.handlePlatformMessage(
          'app.spinrack/reader',
          const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
          (_) {});

  List<RecordedRequest> sessions() =>
      server.requestsWhere((r) => r.path == '/reading/sessions');

  group('the wheel', () {
    testWidgets('turns a page that fits, once for each turn', (tester) async {
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      // One notch of a smooth wheel is several events.
      for (var i = 0; i < 5; i++) {
        await wheel(tester, 20);
      }
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 1);
      expect(zoom(tester).isIdentity(), isTrue);
      await wheel(tester, -20);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 0);
      await wheel(tester, -20);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 0);
      await disposeReader(tester);
    });

    testWidgets('moves a page at full width, then turns it', (tester) async {
      server.settings = {'page_fit': 'fitWidth'};
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      final top = zoom(tester).clone(); // 800 wide, 1200 tall in 600
      expect(top.entry(0, 0), closeTo(2, 0.01));
      await wheel(tester, 100);
      expect(zoom(tester).entry(0, 0), top.entry(0, 0));
      expect(zoom(tester).entry(1, 3), closeTo(top.entry(1, 3) - 100, 0.1));
      // Rolling on stops at the bottom and doesn't turn.
      for (var i = 0; i < 30; i++) {
        await wheel(tester, 100);
      }
      expect(zoom(tester).entry(1, 3), closeTo(top.entry(1, 3) - 600, 0.1));
      expect(h.stateOf(tester).currentPage, 0);
      await pause(tester);
      await wheel(tester, 100);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 1);
      expect(zoom(tester).entry(1, 3), closeTo(top.entry(1, 3), 0.1));
      // Back: to the bottom of the page before.
      await wheel(tester, -100);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 0);
      expect(zoom(tester).entry(1, 3), closeTo(top.entry(1, 3) - 600, 0.1));
      await disposeReader(tester);
    });

    testWidgets('an arrow goes on from where the wheel left it', (tester) async {
      server.settings = {'page_fit': 'fitWidth'};
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      for (var i = 0; i < 8; i++) {
        await wheel(tester, 100);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 1);
      await disposeReader(tester);
    });

    testWidgets('turns two pages at a time', (tester) async {
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          extraPrefs: {'reader_page_layout': 'double'});
      await settle(tester);
      expect(find.byType(SpreadReader), findsOneWidget);
      await wheel(tester, 40);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 1);
      await wheel(tester, 40);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 4);
      await disposeReader(tester);
    });

    testWidgets('scrolls Continuous and zooms nothing', (tester) async {
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(tester, server: server, tempDir: env);
      await settle(tester);
      final pos = tester
          .state<ScrollableState>(find.descendant(
              of: find.byType(ScrollReader),
              matching: find.byType(Scrollable)).first)
          .position;
      expect(pos.pixels, 0);
      await wheel(tester, 120);
      expect(pos.pixels, 120);
      for (final v in tester.widgetList<InteractiveViewer>(
          find.byType(InteractiveViewer))) {
        expect(v.transformationController!.value.isIdentity(), isTrue);
      }
      await disposeReader(tester);
    });

    testWidgets('with ⌘ still zooms', (tester) async {
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await wheel(tester, -100);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(zoom(tester).entry(0, 0), greaterThan(1.3));
      expect(h.stateOf(tester).currentPage, 0);
      await disposeReader(tester);
    });

    testWidgets('goes back from the end page, never on to the next issue',
        (tester) async {
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 4,
          seriesIssues: issues,
          currentIssueIndex: 0);
      await settlePage(tester);
      await wheel(tester, 40);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 5);
      await wheel(tester, 40);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 5);
      await wheel(tester, -40);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 4);
      await disposeReader(tester);
    });

    testWidgets('an iPad with a mouse is as before', (tester) async {
      isMac = false;
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await wheel(tester, -100);
      expect(zoom(tester).entry(0, 0), greaterThan(1.3));
      await disposeReader(tester);
    });
  });

  group('a resized window', () {
    for (final fit in ['fitWidth', 'original']) {
      testWidgets('fits the page again ($fit)', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 700);
        addTearDown(tester.view.reset);
        server.settings = {'page_fit': fit};
        await pumpReader(tester, server: server, tempDir: env);
        await settlePage(tester);
        Future<void> check() async {
          await tester.pump();
          await tester.pump();
          final view = tester.getSize(find.byType(ReaderScreen));
          // The page's width on screen: 2:3, as tall as the window at 1x.
          final wide = view.height * 2 / 3 * zoom(tester).entry(0, 0);
          expect(wide, closeTo(fit == 'original'
              ? 1000 / tester.view.devicePixelRatio
              : view.width, 1));
        }

        await check();
        for (final size in const [Size(1000, 700), Size(1400, 900), Size(1100, 650)]) {
          tester.view.physicalSize = size;
          await check();
        }
        // Another screen: the same size in points, twice the pixels.
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = const Size(2200, 1300);
        await check();
        await disposeReader(tester);
      });
    }

    testWidgets('keeps the part being read', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 700);
      addTearDown(tester.view.reset);
      server.settings = {'page_fit': 'fitWidth'};
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      for (var i = 0; i < 20; i++) {
        await wheel(tester, 100); // the bottom
      }
      tester.view.physicalSize = const Size(1000, 700);
      await tester.pump();
      await tester.pump();
      // 1000 wide, 1500 tall in 700: the bottom is 800 down.
      final m = zoom(tester);
      expect(m.entry(1, 3), closeTo(-800, 1));
      expect(h.stateOf(tester).currentPage, 0);
      await disposeReader(tester);
    });
  });

  group("a page that didn't load", () {
    for (final layout in ['single', 'double', 'scroll']) {
      Future<ReaderHarness> open(WidgetTester tester) async {
        final report = FlutterError.onError;
        FlutterError.onError = (d) =>
            d.library == 'image resource service' ? null : report!(d);
        addTearDown(() => FlutterError.onError = report);
        if (layout == 'scroll') server.settings = {'reading_mode': 'scroll'};
        server.failPages = true;
        final h = await pumpReader(tester,
            server: server,
            tempDir: env,
            extraPrefs: {
              'reader_page_layout': layout == 'double' ? 'double' : 'single'
            });
        await settleUntil(
            tester, () => find.byType(BrokenPage).evaluate().isNotEmpty);
        expect(find.text("This page didn't load."), findsWidgets);
        return h;
      }

      testWidgets('Try Again loads it and turns nothing ($layout)',
          (tester) async {
        final h = await open(tester);
        server.failPages = false;
        if (layout == 'scroll') {
          await wheel(tester, 300); // the middle of a page taller than the window
        }
        final button = find.text('Try Again').hitTestable().first;
        await tester.tapAt(tester.getCenter(button), kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 300));
        await settle(tester);
        final view = tester.getRect(find.byType(ReaderScreen));
        expect(
            find.byType(BrokenPage).evaluate().where((e) => tester
                .getRect(find.byWidget(e.widget))
                .contains(view.center)),
            isEmpty);
        expect(h.stateOf(tester).currentPage, 0);
        await disposeReader(tester);
      });

      testWidgets('comes by itself once the server answers ($layout)',
          (tester) async {
        final h = await open(tester);
        await tester.pump(const Duration(seconds: 3));
        await settleImages(tester);
        expect(find.byType(BrokenPage), findsWidgets);
        server.failPages = false;
        server.answers = true;
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(seconds: 5));
          await settleImages(tester, rounds: 8);
        }
        expect(find.byType(BrokenPage), findsNothing);
        expect(h.stateOf(tester).currentPage, 0);
        await disposeReader(tester);
      });
    }

    testWidgets('is not asked for forever when it is the page itself',
        (tester) async {
      final report = FlutterError.onError;
      FlutterError.onError = (d) =>
          d.library == 'image resource service' ? null : report!(d);
      addTearDown(() => FlutterError.onError = report);
      server
        ..failPages = true
        ..answers = true;
      await pumpReader(tester, server: server, tempDir: env);
      await settleImages(tester);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(seconds: 30));
        await settleImages(tester, rounds: 3);
      }
      final asked = server
          .requestsWhere((r) => r.path == '/comics/c1/pages/0')
          .length;
      expect(asked, lessThanOrEqualTo(4));
      expect(find.text('Try Again'), findsWidgets);
      await disposeReader(tester);
    });

    testWidgets('keeps its icon on an iPad', (tester) async {
      isMac = false;
      final report = FlutterError.onError;
      FlutterError.onError = (d) =>
          d.library == 'image resource service' ? null : report!(d);
      addTearDown(() => FlutterError.onError = report);
      server.failPages = true;
      await pumpReader(tester, server: server, tempDir: env);
      await settleUntil(
          tester, () => find.byType(BrokenPage).evaluate().isNotEmpty);
      expect(find.text('Try Again'), findsNothing);
      expect(find.byIcon(Icons.broken_image), findsWidgets);
      await disposeReader(tester);
    });
  });

  group('out of sight', () {
    // The clock of a sitting is a real Stopwatch.
    Future<void> read(WidgetTester tester, {double seconds = 5.2}) =>
        tester.runAsync(() => Future<void>.delayed(
            Duration(milliseconds: (seconds * 1000).round())));

    for (final how in ['window', 'app']) {
      testWidgets('no time counts and the screen may sleep ($how)',
          (tester) async {
        Future<void> hide(bool hidden) async {
          if (how == 'window') {
            await toChannel(tester, 'visible', !hidden);
          } else {
            tester.binding.handleAppLifecycleStateChanged(
                hidden ? AppLifecycleState.hidden : AppLifecycleState.resumed);
          }
        }

        addTearDown(() => tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.resumed));
        await pumpReader(tester, server: server, tempDir: env);
        await settlePage(tester);
        await read(tester);
        await hide(true);
        await settleImages(tester, rounds: 5);
        expect(wakelockCalls.last, isFalse);
        expect(sessions(), hasLength(1));
        // Hidden for longer than a sitting needs to count.
        await read(tester);
        await hide(false);
        await settleImages(tester, rounds: 5);
        expect(wakelockCalls.last, isTrue);
        await disposeReader(tester);
        expect(sessions(), hasLength(1));
      });
    }

    testWidgets('a glance and then hidden records nothing', (tester) async {
      await pumpReader(tester, server: server, tempDir: env);
      await settleImages(tester, rounds: 5);
      await toChannel(tester, 'visible', false);
      await read(tester);
      await disposeReader(tester); // closed while hidden
      expect(sessions(), isEmpty);
    });

    testWidgets('quitting keeps the page and the sitting', (tester) async {
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await read(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.stateOf(tester).currentPage, 1);
      server.requests.clear();
      AppExitResponse? answer;
      tester.binding.handleRequestAppExit().then((a) => answer = a);
      for (var i = 0; i < 40 && answer == null; i++) {
        // Real time for the server, and too little of the test's to save alone.
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(answer, AppExitResponse.exit);
      // Before the two seconds a save waits, and with the comic still open.
      final row = await tester.runAsync(() => h.mirrorDb.progressForComic('c1'));
      expect(row!.currentPage, 1);
      expect(
          server
              .requestsWhere((r) => r.method == 'PUT' && r.path == '/reading/c1')
              .single
              .jsonBody!['current_page'],
          1);
      expect(sessions(), hasLength(1));
      await disposeReader(tester);
      expect(sessions(), hasLength(1));
    });
  });

  testWidgets('leaving the third finished comic tells of SpinRack',
      (tester) async {
    await pumpReader(tester,
        server: server,
        tempDir: env,
        initialPage: 4,
        seriesIssues: issues,
        currentIssueIndex: 0,
        overRoute: true,
        extraPrefs: {'review_finished_count': 2},
        extraOverrides: [
          connectedDevicesProvider.overrideWith(_NoDevices.new),
        ]);
    await settlePage(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    expect(find.byType(EndCard), findsOneWidget);
    tester.widget<EndCard>(find.byType(EndCard)).onBackToSeries();
    for (var i = 0; i < 4; i++) {
      await settle(tester);
    }
    expect(find.byType(ReaderScreen), findsNothing);
    expect(find.textContaining("You've finished three comics"), findsOneWidget);
    await disposeReader(tester);
  });

  group('keys on the end page', () {
    Future<ReaderHarness> openAtEnd(WidgetTester tester,
        {int index = 0, String comic = 'c1'}) async {
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          comicId: comic,
          comicPath: '/library/$comic.cbz',
          initialPage: comic == 'c1' ? 4 : 2,
          seriesIssues: issues,
          currentIssueIndex: index);
      await settlePage(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await settle(tester);
      expect(find.byType(EndCard), findsOneWidget);
      return h;
    }

    String open(WidgetTester tester) =>
        tester.widget<ReaderScreen>(find.byType(ReaderScreen).last).comicId;

    for (final (name, key, rtl) in [
      ('space', LogicalKeyboardKey.space, false),
      ('right', LogicalKeyboardKey.arrowRight, false),
      ('return', LogicalKeyboardKey.enter, false),
      ('left in a manga', LogicalKeyboardKey.arrowLeft, true),
    ]) {
      testWidgets('$name opens the next issue', (tester) async {
        if (rtl) {
          server.settings = {'page_fit': 'fitHeight', 'reading_direction': 'rtl'};
        }
        await openAtEnd(tester);
        await tester.sendKeyEvent(key);
        await settle(tester);
        expect(open(tester), 'c2');
        await disposeReader(tester);
      });

      testWidgets('$name does nothing after the last issue', (tester) async {
        if (rtl) {
          server.settings = {'page_fit': 'fitHeight', 'reading_direction': 'rtl'};
        }
        final h = await openAtEnd(tester, index: 1, comic: 'c2');
        await tester.sendKeyEvent(key);
        await settle(tester);
        expect(open(tester), 'c2');
        expect(h.stateOf(tester).currentPage, 3);
        expect(find.byType(EndCard), findsOneWidget);
        await disposeReader(tester);
      });
    }

    testWidgets('a held key stops there, and the way back still works',
        (tester) async {
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 4,
          seriesIssues: issues,
          currentIssueIndex: 0);
      await settlePage(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
      expect(open(tester), 'c1');
      expect(h.stateOf(tester).currentPage, 5);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 4);
      expect(find.byType(PageReader), findsOneWidget);
      await disposeReader(tester);
    });

    testWidgets('space in Continuous goes on too', (tester) async {
      server.settings = {'reading_mode': 'scroll'};
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          seriesIssues: issues,
          currentIssueIndex: 0);
      await settle(tester);
      for (var i = 0; i < 40 && h.stateOf(tester).currentPage < 5; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await settleImages(tester, rounds: 6);
      }
      expect(h.stateOf(tester).currentPage, 5);
      expect(open(tester), 'c1');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await settle(tester);
      expect(open(tester), 'c2');
      await disposeReader(tester);
    });
  });
}
