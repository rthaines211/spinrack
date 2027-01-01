import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/reader_menu_provider.dart';
import 'package:comic_reader_app/providers/series_layout_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/reader_intents.dart';
import 'package:comic_reader_app/services/scrubber_geometry.dart';
import 'package:comic_reader_app/widgets/page_ahead.dart';
import 'package:comic_reader_app/widgets/page_grid_overlay.dart';
import 'package:comic_reader_app/widgets/page_reader.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:comic_reader_app/widgets/spread_reader.dart';
import 'package:comic_reader_app/widgets/tap_zone_onboarding.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

/// LCS's reader is quick to use: every key does what a Mac user expects, the
/// menus say what works now, a series keeps its layout, and pages are ready.
/// The iPad's own behavior is checked beside it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(50, portraitPage)
      ..comics['c2'] = List.filled(3, portraitPage)
      ..manifest = List.filled(50, const Size(1000, 1500))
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

  Future<void> settle(WidgetTester t) async {
    if (find.byType(ReaderScreen).evaluate().isNotEmpty) {
      await settleUntil(t, () => pageReady(t) || pageImages.evaluate().isNotEmpty && find.byType(ScrollReader).evaluate().isNotEmpty);
    }
    for (var i = 0; i < 2; i++) {
      await settleImages(t, rounds: 6);
      await t.pump(const Duration(milliseconds: 400));
    }
  }

  /// Also lets the sitting it saves on closing reach the server.
  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await settleImages(t, rounds: 4);
    await disposeReader(t);
  }

  void window(WidgetTester t, Size size) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey k,
      {bool meta = false, bool shift = false}) async {
    if (meta) await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (meta) await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  Future<void> native(WidgetTester t, String method, Object? args) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'app.spinrack/reader',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {});
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  Matrix4 zoomOf(WidgetTester t) => t
      .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
      .transformationController!
      .value;

  ScrollReaderState scroller(WidgetTester t) => t.state(find.byType(ScrollReader));
  ScrollPosition list(WidgetTester t) => t
      .state<ScrollableState>(find
          .descendant(of: find.byType(ScrollReader), matching: find.byType(Scrollable))
          .first)
      .position;

  ReaderMenu? menu(ReaderHarness h, WidgetTester t) =>
      h.containerOf(t).read(readerMenuProvider).value;

  group('keys', () {
    testWidgets('a single page', (t) async {
      window(t, const Size(800, 600));
      final h = await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      int page() => h.stateOf(t).currentPage;
      for (final (key, at) in [
        (LogicalKeyboardKey.pageDown, 1),
        (LogicalKeyboardKey.arrowDown, 2), // it fits, so there's nothing to move
        (LogicalKeyboardKey.arrowUp, 1),
        (LogicalKeyboardKey.end, 49),
        (LogicalKeyboardKey.pageUp, 48),
        (LogicalKeyboardKey.home, 0),
      ]) {
        await press(t, key);
        await settle(t);
        expect(page(), at, reason: key.keyLabel);
      }
      await close(t);
    });

    testWidgets('up and down move a page bigger than the window first',
        (t) async {
      window(t, const Size(1000, 600));
      server.settings = {'page_fit': 'fitWidth'};
      final h = await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      final top = zoomOf(t).entry(1, 3);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(top - zoomOf(t).entry(1, 3), closeTo(200, 1)); // a third
      await press(t, LogicalKeyboardKey.arrowUp);
      expect(zoomOf(t).entry(1, 3), closeTo(top, 1));
      // Two quick ones count as two.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 50));
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(top - zoomOf(t).entry(1, 3), closeTo(400, 1));
      // 900 to go in all: held down it stops at the edge, a new press turns.
      await t.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      for (var i = 0; i < 10; i++) {
        await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 500));
      expect(top - zoomOf(t).entry(1, 3), closeTo(900, 1));
      expect(h.stateOf(t).currentPage, 0);
      await press(t, LogicalKeyboardKey.arrowDown);
      await settle(t);
      expect(h.stateOf(t).currentPage, 1);
      await close(t);
    });

    testWidgets('two pages', (t) async {
      window(t, const Size(1200, 700));
      final h = await pumpReader(t,
          server: server, tempDir: env, extraPrefs: {'reader_page_layout': 'double'});
      await settle(t);
      expect(find.byType(SpreadReader), findsOneWidget);
      for (final (key, at) in [
        (LogicalKeyboardKey.pageDown, 1),
        (LogicalKeyboardKey.arrowDown, 3),
        (LogicalKeyboardKey.arrowUp, 1),
        (LogicalKeyboardKey.end, 49),
        (LogicalKeyboardKey.pageUp, 47),
        (LogicalKeyboardKey.home, 0),
      ]) {
        await press(t, key);
        await settle(t);
        expect(h.stateOf(t).currentPage, at, reason: key.keyLabel);
      }
      await close(t);
    });

    testWidgets('Continuous', (t) async {
      window(t, const Size(1000, 600));
      server.settings = {'reading_mode': 'scroll'};
      final h = await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      for (final (key, at) in [
        (LogicalKeyboardKey.pageDown, 540),
        (LogicalKeyboardKey.arrowDown, 1080),
        (LogicalKeyboardKey.arrowUp, 540),
        (LogicalKeyboardKey.pageUp, 0),
      ]) {
        await press(t, key);
        expect(list(t).pixels, closeTo(at, 1), reason: key.keyLabel);
      }
      await press(t, LogicalKeyboardKey.end);
      await settle(t);
      expect(h.stateOf(t).currentPage, 49);
      await press(t, LogicalKeyboardKey.home);
      await settle(t);
      expect(h.stateOf(t).currentPage, 0);
      expect(list(t).pixels, closeTo(0, 1));
      await close(t);
    });

    testWidgets('three quick Space presses are three steps in Continuous',
        (t) async {
      window(t, const Size(1000, 600));
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      for (var i = 0; i < 3; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.space);
        await t.pump(const Duration(milliseconds: 40));
      }
      await t.pump(const Duration(milliseconds: 500));
      expect(list(t).pixels, closeTo(3 * 0.9 * 600, 1));
      // The wheel in between starts afresh.
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump(const Duration(milliseconds: 40));
      list(t).jumpTo(100);
      await t.pump(const Duration(milliseconds: 40));
      await press(t, LogicalKeyboardKey.space);
      expect(list(t).pixels, closeTo(640, 1));
      await close(t);
    });

    testWidgets('F and the button fill the screen, and back', (t) async {
      window(t, const Size(1200, 700));
      final asked = <String>[];
      const channel = MethodChannel('app.spinrack/reader');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        asked.add(c.method);
        return c.method == 'isFullScreen' ? false : null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      await press(t, LogicalKeyboardKey.keyF);
      expect(asked, ['isFullScreen', 'toggleFullScreen']);
      t.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('Enter Full Screen'), findsOneWidget);
      await native(t, 'fullScreen', true);
      expect(find.bySemanticsLabel('Enter Full Screen'), findsNothing);
      await t.tap(find.bySemanticsLabel('Exit Full Screen'));
      expect(asked.where((m) => m == 'toggleFullScreen'), hasLength(2));
      await close(t);
    });
  });

  group('All Pages', () {
    testWidgets('by keyboard alone: open it, pick page 40, read there',
        (t) async {
      window(t, const Size(1000, 700));
      final h = await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      await press(t, LogicalKeyboardKey.keyG, meta: true, shift: true);
      await settle(t);
      expect(find.byType(PageGridOverlay), findsOneWidget);
      final columns = pageGridColumns(1000);
      await press(t, LogicalKeyboardKey.arrowDown);
      for (var i = columns; i < 39; i++) {
        await press(t, LogicalKeyboardKey.arrowRight);
      }
      expect(find.byKey(const Key('pageGrid.picked')).hitTestable(), findsOneWidget);
      expect(
          t.getRect(find.byKey(const Key('pageGrid.picked'))).bottom,
          lessThanOrEqualTo(701));
      await press(t, LogicalKeyboardKey.enter);
      await settle(t);
      expect(find.byType(PageGridOverlay), findsNothing);
      expect(h.stateOf(t).currentPage, 39);
      // The keys are the reader's again.
      await press(t, LogicalKeyboardKey.arrowRight);
      await settle(t);
      expect(h.stateOf(t).currentPage, 40);
      // Esc closes only the pages.
      await press(t, LogicalKeyboardKey.keyG, meta: true, shift: true);
      await press(t, LogicalKeyboardKey.home);
      await press(t, LogicalKeyboardKey.escape);
      expect(find.byType(PageGridOverlay), findsNothing);
      expect(find.byType(ReaderScreen), findsOneWidget);
      expect(h.stateOf(t).currentPage, 40);
      await close(t);
    });

    testWidgets('iPad: no ring for keys', (t) async {
      isMac = false;
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      Navigator.of(t.element(find.byType(ReaderScreen))).push(
          MaterialPageRoute<void>(
              builder: (_) => PageGridOverlay(
                  totalPages: 9,
                  currentPage: 2,
                  pageUrlBuilder: (p) => '${server.url}/comics/c1/pages/$p')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(PageGridOverlay), findsOneWidget);
      expect(find.byKey(const Key('pageGrid.picked')), findsNothing);
      await close(t);
    });
  });

  group('the menu bar', () {
    testWidgets('knows the comic, and what it chooses works', (t) async {
      window(t, const Size(1200, 700));
      final h = await pumpReader(t,
          server: server, tempDir: env, seriesId: 'saga',
          overRoute: true, seriesIssues: issues, currentIssueIndex: 0);
      await settle(t);
      expect(menu(h, t), (
        layout: 'single',
        guided: false,
        canGuide: true,
        canGoOn: true,
        canGoBack: false,
        hasNextIssue: true,
        onPage: true,
        bookmarked: false,
        rtl: false,
      ));
      Future<void> choose(Intent i) async {
        Actions.invoke(FocusManager.instance.primaryFocus!.context!, i);
        await settle(t);
      }

      await choose(const ReaderStepIntent(true));
      expect(h.stateOf(t).currentPage, 1);
      await choose(const BookmarkIntent());
      expect(menu(h, t)!.bookmarked, isTrue);
      expect(menu(h, t)!.canGoBack, isTrue);
      await choose(const GuidedViewIntent());
      expect(menu(h, t)!.guided, isTrue);
      await press(t, LogicalKeyboardKey.digit4, meta: true);
      expect(menu(h, t)!.guided, isFalse);

      // Something over the comic has the menus then.
      final nav = Navigator.of(t.element(find.byType(ReaderScreen)));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Text('over')));
      await t.pumpAndSettle();
      expect(menu(h, t), isNull);
      nav.pop();
      await settle(t);
      expect(menu(h, t), isNotNull);

      final container = h.containerOf(t);
      await choose(const CloseComicIntent());
      expect(find.byType(ReaderScreen), findsNothing);
      expect(container.read(readerMenuProvider).value, isNull);
      await close(t);
    });

    testWidgets('Next Issue part way leaves this one unfinished', (t) async {
      window(t, const Size(1200, 700));
      await pumpReader(t,
          server: server, tempDir: env, seriesId: 'saga', initialPage: 5,
          seriesIssues: issues, currentIssueIndex: 0);
      await settle(t);
      await press(t, LogicalKeyboardKey.arrowRight, meta: true);
      await settle(t);
      await settleUntil(t, () => find.byType(ReaderScreen).evaluate().length == 1);
      expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).comicId, 'c2');
      await close(t);
      final saved = server
          .requestsWhere((r) => r.method == 'PUT' && r.path == '/reading/c1')
          .map((r) => r.jsonBody)
          .toList();
      expect(saved.join(), isNot(contains('current_page: 50')));
      expect(saved.join(), contains('current_page: 5'));
    });
  });

  group('a series keeps its layout', () {
    testWidgets('two series, two layouts, also after a restart', (t) async {
      window(t, const Size(1200, 700));
      var h = await pumpReader(t, server: server, tempDir: env, seriesId: 'saga');
      await settle(t);
      await press(t, LogicalKeyboardKey.digit2, meta: true);
      expect(find.byType(SpreadReader), findsOneWidget);
      final c = h.containerOf(t);
      expect(c.read(settingsProvider).value!.pageLayout, 'single'); // Settings' own
      final kept = {
        'reader_series_layout':
            c.read(sharedPrefsProvider).getString('reader_series_layout')!,
      };
      await close(t);

      h = await pumpReader(t,
          server: server, tempDir: env, seriesId: 'monstress', extraPrefs: kept);
      await settle(t);
      expect(find.byType(PageReader), findsOneWidget);
      await press(t, LogicalKeyboardKey.digit3, meta: true);
      expect(find.byType(ScrollReader), findsOneWidget);
      final both = {
        'reader_series_layout': h
            .containerOf(t)
            .read(sharedPrefsProvider)
            .getString('reader_series_layout')!,
      };
      await close(t);

      for (final (series, reader) in [
        ('saga', SpreadReader), ('monstress', ScrollReader), ('other', PageReader), //
      ]) {
        await pumpReader(t,
            server: server, tempDir: env, seriesId: series, extraPrefs: both);
        await settle(t);
        expect(find.byType(reader), findsOneWidget, reason: series);
        await close(t);
      }
    });

    testWidgets('iPad: one layout for all, as before', (t) async {
      isMac = false;
      window(t, const Size(1200, 700));
      await pumpReader(t,
          server: server, tempDir: env, seriesId: 'saga',
          extraPrefs: {'reader_series_layout': '{"saga":"scroll"}'});
      await settle(t);
      expect(find.byType(PageReader), findsOneWidget);
      await close(t);
    });
  });

  group('strips', () {
    test('are told by their pages', () {
      const page = Size(1000, 1500), strip = Size(800, 6000);
      expect(isStripComic(List.filled(20, page)), isFalse);
      expect(isStripComic([page, ...List.filled(9, strip)]), isTrue); // a cover
      expect(isStripComic([...List.filled(9, page), strip]), isFalse);
      expect(isStripComic([null, null]), isFalse);
      expect(isStripComic(null), isFalse);
    });

    testWidgets('open in Continuous, until another layout is picked', (t) async {
      window(t, const Size(1200, 700));
      server.manifest = List.filled(50, const Size(800, 6000));
      final h = await pumpReader(t, server: server, tempDir: env, seriesId: 'toon');
      await settle(t);
      expect(find.byType(ScrollReader), findsOneWidget);
      expect(h.containerOf(t).read(settingsProvider).value!.readingMode, 'page');
      await press(t, LogicalKeyboardKey.digit1, meta: true);
      expect(find.byType(PageReader), findsOneWidget);
      expect(h.containerOf(t).read(seriesLayoutProvider), {'toon': 'single'});
      await close(t);
    });

    testWidgets('iPad: as set', (t) async {
      isMac = false;
      server.manifest = List.filled(50, const Size(800, 6000));
      await pumpReader(t, server: server, tempDir: env, seriesId: 'toon');
      await settle(t);
      expect(find.byType(PageReader), findsOneWidget);
      await close(t);
    });
  });

  group('zoom in Continuous', () {
    testWidgets('a pinch zooms all pages together, round the fingers', (t) async {
      window(t, const Size(1000, 600));
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      list(t).jumpTo(1200); // the end of page 1 and the start of page 2
      await t.pump();
      const at = Offset(700, 200);
      final pad = await t.createGesture(kind: PointerDeviceKind.trackpad);
      await pad.panZoomStart(at);
      await pad.panZoomUpdate(at, scale: 1.2);
      await t.pump();
      await pad.panZoomUpdate(at, scale: 2.4); // counted from where it began
      await t.pump();
      await pad.panZoomEnd();
      await t.pump(const Duration(milliseconds: 500));
      expect(scroller(t).zoom, closeTo(2, 0.01));
      final pages = [
        for (final e in pageImages.evaluate())
          t.getRect(find.byElementPredicate((x) => x == e))
      ]..sort((a, b) => a.top.compareTo(b.top));
      for (final r in pages) {
        expect(r.width, closeTo(2000, 1));
      }
      for (final (i, r) in pages.indexed.skip(1)) {
        expect(r.top, closeTo(pages[i - 1].bottom, 1)); // no gap, no overlap
      }
      // What was at (700, 1400) of the comic is still under the fingers.
      final first = pages.firstWhere((r) => r.contains(at));
      expect((at.dx - first.left) / 2, closeTo(700, 2));
      expect(list(t).pixels + at.dy / 2, closeTo(1400, 2));

      await press(t, LogicalKeyboardKey.digit0, meta: true);
      expect(scroller(t).zoom, 1);
      expect(t.getSize(pageImages.first).width, 1000);
      await close(t);
    });

    testWidgets('⌘ and the wheel zoom at the pointer, the wheel alone moves',
        (t) async {
      window(t, const Size(1000, 600));
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await t.sendEventToBinding(mouse.hover(const Offset(500, 300)));
      await t.sendEventToBinding(mouse.scroll(const Offset(0, 200)));
      await t.pump();
      expect(list(t).pixels, closeTo(200, 1)); // the list's own, as before
      expect(scroller(t).zoom, 1);

      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendEventToBinding(mouse.scroll(const Offset(0, -140)));
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pump();
      final z = scroller(t).zoom;
      expect(z, closeTo(2.01, 0.02));
      expect(list(t).pixels, closeTo(500 - 300 / z, 1));

      // On the screen it moves as far as the wheel says, sideways too.
      Offset page() => (pageImages.evaluate().first.renderObject! as RenderBox)
          .localToGlobal(Offset.zero);
      final before = page();
      await t.sendEventToBinding(mouse.scroll(const Offset(50, 60)));
      await t.pump();
      expect(before - page(), within(distance: 1, from: const Offset(50, 60)));
      await close(t);
    });

    testWidgets('⌘+ goes on past Full, ⌘- comes back the same way', (t) async {
      window(t, const Size(1000, 600));
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      await press(t, LogicalKeyboardKey.equal, meta: true);
      await press(t, LogicalKeyboardKey.equal, meta: true);
      expect(scroller(t).zoom, closeTo(1.5625, 0.01));
      await press(t, LogicalKeyboardKey.minus, meta: true);
      await press(t, LogicalKeyboardKey.minus, meta: true);
      expect(scroller(t).zoom, 1);
      expect(t.widget<ScrollReader>(find.byType(ScrollReader)).widthFactor, 1);
      await press(t, LogicalKeyboardKey.minus, meta: true);
      expect(t.widget<ScrollReader>(find.byType(ScrollReader)).widthFactor,
          lessThan(1));
      // Two fingers tapped twice: closer, and back.
      await native(t, 'smartZoom', {'x': 500.0, 'y': 300.0});
      expect(scroller(t).zoom, 2);
      await native(t, 'smartZoom', {'x': 500.0, 'y': 300.0});
      expect(scroller(t).zoom, 1);
      await close(t);
    });

    testWidgets('iPad: each page zooms by itself, as before', (t) async {
      isMac = false;
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      expect(
          find.descendant(
              of: find.byType(ScrollReader), matching: find.byType(InteractiveViewer)),
          findsWidgets);
      await close(t);
    });
  });

  testWidgets('a two-finger double tap zooms two pages, and back', (t) async {
    // Two pages of 400x600: 100% is 2.5 times that.
    window(t, const Size(800, 600));
    await pumpReader(t,
        server: server, tempDir: env, initialPage: 1,
        extraPrefs: {'reader_page_layout': 'double'});
    await settle(t);
    const tap = Offset(600, 200); // the right page
    Offset under() => MatrixUtils.transformPoint(Matrix4.inverted(zoomOf(t)), tap);
    final before = under();
    await native(t, 'smartZoom', {'x': tap.dx, 'y': tap.dy});
    expect(zoomOf(t).entry(0, 0), closeTo(2.5, 0.01));
    expect((under() - before).distance, lessThan(1));
    await native(t, 'smartZoom', {'x': tap.dx, 'y': tap.dy});
    expect(zoomOf(t).isIdentity(), isTrue);
    await close(t);
  });

  testWidgets('two fingers sideways turn the page from the left edge too',
      (t) async {
    final h = await pumpReader(t,
        server: server, tempDir: env, initialPage: 3, overRoute: true);
    await settle(t);
    expect(find.byKey(const Key('reader.edgeExit')), findsNothing);
    final pad = await t.createGesture(kind: PointerDeviceKind.trackpad);
    const at = Offset(8, 300);
    await pad.panZoomStart(at);
    for (var x = 10.0; x <= 500; x += 10) {
      await pad.panZoomUpdate(at, pan: Offset(x, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await pad.panZoomEnd();
    await settle(t);
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(h.stateOf(t).currentPage, 2);
    await close(t);
  });

  testWidgets('iPad: the left edge still leaves the comic', (t) async {
    isMac = false;
    await pumpReader(t, server: server, tempDir: env, overRoute: true);
    await settle(t);
    await t.fling(
        find.byKey(const Key('reader.edgeExit')), const Offset(300, 0), 1000);
    await settle(t);
    expect(find.byType(ReaderScreen), findsNothing);
    await close(t);
  });

  group('the first comic', () {
    testWidgets('says the keys and the clicks; the next ones open clean',
        (t) async {
      final h = await pumpReader(t,
          server: server, tempDir: env,
          extraPrefs: {'tap_zone_onboarding_v2_shown': false});
      await settle(t);
      expect(find.textContaining('Press → or click here'), findsOneWidget);
      expect(find.textContaining('Press ← or click here'), findsOneWidget);
      expect(find.textContaining('Space reads on, Esc closes'), findsOneWidget);
      // The key it asks for works at once, and it's gone for good.
      await press(t, LogicalKeyboardKey.arrowRight);
      await settle(t);
      expect(find.byType(TapZoneOnboarding), findsNothing);
      expect(h.stateOf(t).currentPage, 1);
      expect(
          h.containerOf(t).read(sharedPrefsProvider).getBool('tap_zone_onboarding_v2_shown'),
          isTrue);
      await close(t);

      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      expect(find.byType(TapZoneOnboarding), findsNothing);
      await close(t);
    });

    testWidgets('iPad: its own words', (t) async {
      isMac = false;
      await pumpReader(t,
          server: server, tempDir: env,
          extraPrefs: {'tap_zone_onboarding_v2_shown': false});
      await settle(t);
      expect(find.textContaining('Press'), findsNothing);
      expect(find.text('Swipe up for controls'), findsOneWidget);
      await close(t);
    });
  });

  testWidgets('VoiceOver hears the keys on the Mac, and taps on an iPad',
      (t) async {
    final handle = t.ensureSemantics();
    await pumpReader(t, server: server, tempDir: env);
    await settle(t);
    final said = t
        .getSemantics(find.bySemanticsLabel(RegExp('^Comic page')))
        .getSemanticsData();
    expect(said.label, contains('arrow keys turn pages'));
    expect(said.label, contains('Press to show the controls'));
    expect(said.hint, isEmpty);
    await close(t);

    isMac = false;
    await pumpReader(t, server: server, tempDir: env);
    await settle(t);
    final pad = t.getSemantics(find.bySemanticsLabel('Comic page')).getSemanticsData();
    expect(pad.hint, 'Double tap to show the controls');
    await close(t);
    handle.dispose();
  });

  group('pages are ready', () {
    Iterable<int> asked(String comic) => server.requests
        .map((r) => RegExp('^/comics/$comic/pages/(\\d+)\$').firstMatch(r.path))
        .nonNulls
        .map((m) => int.parse(m.group(1)!));

    testWidgets('the one before too, also when a comic opens part way',
        (t) async {
      final h = await pumpReader(t, server: server, tempDir: env, initialPage: 20);
      await settle(t);
      await settleUntil(t, () => asked('c1').contains(19));
      expect(asked('c1'), containsAll([19, 21]));
      expect(asked('c1'), isNot(contains(18)));
      await settle(t); // read and decoded
      // Turning back shows it, with nothing left to load: no network answers
      // between these frames.
      await press(t, LogicalKeyboardKey.arrowLeft);
      await t.pump();
      await t.pump();
      expect(h.stateOf(t).currentPage, 19);
      expect(pageReady(t), isTrue);
      await close(t);
    });

    testWidgets('iPad: only those after it', (t) async {
      isMac = false;
      final h = await pumpReader(t, server: server, tempDir: env, initialPage: 20);
      await settle(t);
      h.notifierOf(t).goToPage(22);
      await settle(t);
      expect(asked('c1'), isNot(contains(19)));
      await close(t);
    });

    testWidgets("Read's page is loaded while the series is on screen", (t) async {
      window(t, const Size(1200, 700));
      await pumpReader(t,
          server: server, tempDir: env, overRoute: true,
          below: const PageAhead(
              seriesId: 'saga', comicId: 'c2', page: 1, child: Text('series')));
      await settle(t);
      expect(asked('c2'), isEmpty); // the open comic comes first
      await press(t, LogicalKeyboardKey.escape);
      await settle(t);
      await settleUntil(t, () => asked('c2').isNotEmpty);
      expect(find.text('series'), findsOneWidget);
      expect(asked('c2'), [1]);
      expect(
          server.requests
              .firstWhere((r) => r.path == '/comics/c2/pages/1')
              .purpose,
          'prefetch');
      await close(t);
    });
  });
}
