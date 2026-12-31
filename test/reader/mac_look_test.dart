import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/reader_menu_provider.dart';
import 'package:comic_reader_app/providers/turned_pages_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/turned_page_image.dart';
import 'package:comic_reader_app/widgets/ambient_progress_rail.dart';
import 'package:comic_reader_app/widgets/desktop_series_detail.dart';
import 'package:comic_reader_app/widgets/filmstrip_scrubber.dart';
import 'package:comic_reader_app/widgets/issue_credits_sheet.dart';
import 'package:comic_reader_app/widgets/reader_toolbar.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:comic_reader_app/widgets/spread_reader.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart' show ShopLink;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

/// LCS's reader looks and draws like a Mac app: its bar, panels, pages turned
/// upright, gaps and sharp zoom. The iPad is checked beside it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(20, portraitPage)
      ..comics['c2'] = List.filled(3, portraitPage)
      ..manifest = List.filled(20, const Size(1000, 1500))
      ..infoProblem = {'series': 'Saga', 'number': '1'}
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
  const saga = SeriesDetail(
      id: 'saga',
      name: 'Saga',
      folderPath: '/lib/Saga',
      issueCount: 2,
      readCount: 0,
      coverUrl: '',
      writer: 'Brian K. Vaughan',
      issues: issues);

  Future<void> settle(WidgetTester t) async {
    bool loaded(Finder of) => t
        .widgetList<RawImage>(find.descendant(
            of: of, matching: find.byType(RawImage)))
        .any((i) => i.image != null);
    await settleUntil(
        t,
        maxRounds: 60,
        () =>
            find.byType(ReaderScreen).evaluate().isEmpty ||
            pageReady(t) ||
            loaded(find.byType(ScrollReader)));
    for (var i = 0; i < 2; i++) {
      await settleImages(t, rounds: 6);
      await t.pump(const Duration(milliseconds: 400));
    }
  }

  void window(WidgetTester t, [Size size = const Size(960, 640)]) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  Future<void> bar(WidgetTester t) async {
    t.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> few(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> more(WidgetTester t, String item) async {
    await bar(t);
    await t.tap(find.bySemanticsLabel('More'));
    await few(t);
    await t.tap(find.text(item));
    await few(t);
  }

  Future<void> rotate(WidgetTester t, Offset at) async {
    await t.tapAt(at, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await few(t);
    await t.tap(find.text('Rotate Page'));
    await t.pump();
    await settle(t);
  }

  Rect pageRect(WidgetTester t) => t.getRect(find.byType(RawImage).first);

  /// Where the picture of [image] lands inside its box.
  Size painted(WidgetTester t, Finder image) {
    final raw = t.widget<RawImage>(
        find.descendant(of: image, matching: find.byType(RawImage)).first);
    return Size(raw.image!.width.toDouble(), raw.image!.height.toDouble());
  }

  group('the bar', () {
    testWidgets('across the top, and nothing overlaps at 960 by 640', (t) async {
      window(t);
      await pumpReader(t,
          server: server,
          tempDir: env,
          seriesId: 'saga',
          seriesIssues: issues,
          currentIssueIndex: 0);
      await settle(t);
      await bar(t);
      final at = t.getRect(find.byKey(const Key('reader.macBar')));
      expect(at, const Rect.fromLTWH(0, 0, 960, ReaderTopBar.macHeight));
      final parts = [
        for (final k in ['back', 'bookmark', 'aa', 'fullScreen', 'more'])
          t.getRect(find.byKey(Key('reader.$k'))),
      ];
      for (final (i, a) in parts.indexed) {
        expect(at.contains(a.topLeft) && at.contains(a.bottomRight - const Offset(1, 1)),
            isTrue, reason: '$i is in the bar');
        for (final b in parts.skip(i + 1)) {
          expect(a.overlaps(b), isFalse);
        }
      }
      // The menu hangs under it, by its button.
      await t.tap(find.byKey(const Key('reader.more')));
      await few(t);
      final item = t.getRect(find.text('All Pages…').evaluate().isEmpty
          ? find.text('Credits')
          : find.text('All Pages…'));
      expect(item.top, greaterThan(at.bottom));
      expect(item.right, greaterThan(600));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await few(t);
      await t.tap(find.byKey(const Key('reader.aa')));
      await few(t);
      await settle(t);
      expect(t.takeException(), isNull);
      await disposeReader(t);
    });

    testWidgets('iPad: the rail', (t) async {
      isMac = false;
      window(t, const Size(1180, 820));
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      await bar(t);
      expect(find.byKey(const Key('reader.macBar')), findsNothing);
      expect(t.widget<ReaderTopBar>(find.byType(ReaderTopBar)).rail, isTrue);
      await disposeReader(t);
    });
  });

  group('panels beside the page', () {
    testWidgets('chapters and credits, and Esc closes only them', (t) async {
      window(t);
      await pumpReader(t,
          server: server, tempDir: env, overRoute: true, seriesId: 'saga');
      await settle(t);
      for (final (item, title) in [('Credits', 'Credits'), ('Chapters', 'Chapters')]) {
        await more(t, item);
        await settle(t);
        final panel = find.byKey(const Key('reader.sidePanel'));
        expect(t.getRect(panel), const Rect.fromLTWH(620, 0, 340, 640));
        expect(find.descendant(of: panel, matching: find.text(title)),
            findsOneWidget);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await few(t);
        expect(panel, findsNothing);
        expect(find.byType(ReaderScreen), findsOneWidget);
      }
      await disposeReader(t);
    });

    testWidgets('iPad: a sheet from the bottom', (t) async {
      isMac = false;
      window(t, const Size(1180, 820));
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      await more(t, 'Credits');
      expect(find.byType(IssueCreditsSheet), findsOneWidget);
      await settle(t);
      expect(find.byKey(const Key('reader.sidePanel')), findsNothing);
      await disposeReader(t);
    });
  });

  group("a click on the comic's name", () {
    final over = [
      seriesDetailProvider.overrideWith((ref, id) => Stream.value(saga)),
    ];
    Future<ReaderHarness> open(WidgetTester t) async {
      window(t, const Size(1200, 800));
      final h = await pumpReader(t,
          server: server,
          tempDir: env,
          overRoute: true,
          seriesId: 'saga',
          seriesIssues: issues,
          currentIssueIndex: 0,
          initialPage: 3,
          extraOverrides: over);
      await settle(t);
      await bar(t);
      await t.tap(find.descendant(
          of: find.byKey(const Key('reader.macBar')),
          matching: find.textContaining('#1')));
      await settle(t);
      expect(find.byType(DesktopSeriesDetail), findsOneWidget);
      return h;
    }

    testWidgets("opens LCS's series page, and Back returns to the page",
        (t) async {
      final h = await open(t);
      await t.tap(find.byTooltip(RegExp('Back to .*#1')));
      await settle(t);
      expect(find.byType(DesktopSeriesDetail), findsNothing);
      expect(h.stateOf(t).currentPage, 3);
      // Esc too.
      await bar(t);
      await t.tap(find.descendant(
          of: find.byKey(const Key('reader.macBar')),
          matching: find.textContaining('#1')));
      await settle(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(find.byType(DesktopSeriesDetail), findsNothing);
      expect(find.byType(ReaderScreen), findsOneWidget);
      await disposeReader(t);
    });

    testWidgets('another comic opened there takes the place of this one',
        (t) async {
      await open(t);
      openSeriesIssue(t.element(find.descendant(
          of: find.byType(DesktopSeriesDetail),
          matching: find.byType(Column)).first), saga, issues[1]).ignore();
      await settle(t);
      await t.pump(const Duration(seconds: 1));
      final readers = t.widgetList<ReaderScreen>(
          find.byType(ReaderScreen, skipOffstage: false));
      expect([for (final r in readers) r.comicId], ['c2']);
      await disposeReader(t);
    });

    testWidgets('a name there leads to the shelves', (t) async {
      final h = await open(t);
      final c = h.containerOf(t);
      await t.tap(find.widgetWithText(ShopLink, 'Brian K. Vaughan').first);
      await settle(t);
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(ReaderScreen, skipOffstage: false), findsNothing);
      expect(find.text('below'), findsOneWidget);
      expect(c.read(desktopSeriesProvider), isNull);
      await disposeReader(t);
    });
  });

  group('the row of small pages', () {
    double at(WidgetTester t) => t
        .state<ScrollableState>(find.descendant(
            of: find.byType(FilmstripScrubber),
            matching: find.byType(Scrollable)))
        .position
        .pixels;
    for (final dir in ['ltr', 'rtl']) {
      testWidgets('wheel and drag move it, $dir', (t) async {
        window(t);
        server.settings = {'page_fit': 'fitHeight', 'reading_direction': dir};
        await pumpReader(t, server: server, tempDir: env);
        await settle(t);
        await bar(t);
        await settle(t);
        final row = t.getCenter(find.descendant(
            of: find.byType(FilmstripScrubber),
            matching: find.byType(ListView)));
        expect(at(t), 0);
        await t.sendEventToBinding(
            PointerScrollEvent(position: row, scrollDelta: const Offset(0, 120)));
        await t.pump();
        expect(at(t), closeTo(120, 1));
        final mouse = await t.startGesture(row, kind: PointerDeviceKind.mouse);
        final on = dir == 'rtl' ? 1.0 : -1.0;
        await mouse.moveBy(Offset(on * 30, 0));
        await mouse.moveBy(Offset(on * 100, 0));
        await mouse.up();
        await t.pump();
        expect(at(t), greaterThan(180));
        await disposeReader(t);
      });
    }
  });

  group('Reduce Motion', () {
    void still(WidgetTester t) {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    }

    for (final layout in ['single', 'double']) {
      testWidgets('no frame between two pages, $layout', (t) async {
        window(t);
        still(t);
        final h = await pumpReader(t,
            server: server,
            tempDir: env,
            initialPage: 1,
            extraPrefs: {'reader_page_layout': layout});
        await settle(t);
        final from = h.stateOf(t).currentPage;
        await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await t.pump();
        expect(h.stateOf(t).currentPage, greaterThan(from));
        final views = find.byType(PageView);
        final c = t.widget<PageView>(views.first).controller!;
        expect(c.page, c.page!.roundToDouble());
        expect(t.hasRunningAnimations && c.position.isScrollingNotifier.value,
            isFalse);
        // A swipe turns it at once too.
        await t.fling(find.byType(ReaderScreen), const Offset(-300, 0), 1500);
        await t.pump();
        expect(c.page, c.page!.roundToDouble());
        await settle(t);
        expect(h.stateOf(t).currentPage, greaterThan(from + 1));
        await disposeReader(t);
      });
    }

    testWidgets('zoom steps change at once', (t) async {
      window(t);
      still(t);
      server.settings = {'page_fit': 'fitWidth'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      final m = t
          .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
          .transformationController!;
      final before = m.value.clone();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      final after = m.value.clone();
      expect(after, isNot(before));
      await t.pump(const Duration(milliseconds: 170));
      expect(m.value, after);
      await disposeReader(t);
    });

    testWidgets('Continuous jumps a screen', (t) async {
      window(t);
      still(t);
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      final p = t
          .state<ScrollableState>(find
              .descendant(
                  of: find.byType(ScrollReader), matching: find.byType(Scrollable))
              .first)
          .position;
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(p.pixels, closeTo(576, 1));
      await disposeReader(t);
    });
  });

  testWidgets('the window has the comic\'s name and color while it is open',
      (t) async {
    window(t);
    server.settings = {'page_fit': 'fitHeight', 'theme': 'sepia'};
    final h = await pumpReader(t,
        server: server,
        tempDir: env,
        overRoute: true,
        seriesId: 'saga',
        seriesIssues: issues,
        currentIssueIndex: 0);
    await settle(t);
    final w = h.containerOf(t).read(readerWindowProvider);
    expect(w.value!.title, contains('#1'));
    expect(w.value!.background, const Color(0xFFF4ECD8));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(ReaderScreen), findsNothing);
    expect(w.value, isNull);
    await disposeReader(t);
  });

  group('Rotate Page', () {
    testWidgets('four turns on a single page, and kept', (t) async {
      window(t);
      final h = await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      final page = pageImages.first;
      final c = h.containerOf(t);
      expect(painted(t, page), const Size(1000, 1500));
      for (final (turns, size) in [
        (1, const Size(1500, 1000)),
        (2, const Size(1000, 1500)),
        (3, const Size(1500, 1000)),
        (null, const Size(1000, 1500)),
      ]) {
        await rotate(t, const Offset(480, 320));
        expect(c.read(turnedPagesProvider)['c1']?[0], turns);
        expect(painted(t, page), size, reason: '$turns turns');
      }
      await rotate(t, const Offset(480, 320));
      c.invalidate(turnedPagesProvider);
      expect(c.read(turnedPagesProvider), {
        'c1': {0: 1}
      });
      await disposeReader(t);
    });

    testWidgets('in two pages the turned page stands alone', (t) async {
      window(t);
      final h = await pumpReader(t,
          server: server,
          tempDir: env,
          initialPage: 1,
          extraPrefs: {'reader_page_layout': 'double'});
      await settle(t);
      List<List<int>> units() =>
          t.widget<SpreadReader>(find.byType(SpreadReader)).units;
      expect(units()[1], [1, 2]);
      await rotate(t, const Offset(300, 320));
      expect(h.containerOf(t).read(turnedPagesProvider), {
        'c1': {1: 1}
      });
      expect(units().take(3), [
        [0],
        [1],
        [2, 3]
      ]);
      expect(h.stateOf(t).currentPage, 1);
      await disposeReader(t);
    });

    testWidgets('in Continuous too', (t) async {
      window(t);
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      final page = find
          .descendant(of: find.byType(ScrollReader), matching: find.byType(Image))
          .first;
      expect(t.getSize(page).height, closeTo(1440, 1));
      await rotate(t, const Offset(480, 320));
      expect(t.getSize(page).height, closeTo(640, 1));
      await disposeReader(t);
    });

    testWidgets('a quarter to the right: the left edge comes on top',
        (t) async {
      await t.runAsync(() async {
        final image = await createTestImage(width: 2, height: 3);
        final turned = await TurnedPageImage.turned(image, 1);
        expect((turned.width, turned.height), (3, 2));
      });
    });

    testWidgets('iPad: a page turned on this Mac is as it was', (t) async {
      isMac = false;
      window(t, const Size(1180, 820));
      await pumpReader(t,
          server: server,
          tempDir: env,
          extraPrefs: {'reader_turned_pages': '{"c1":{"0":1}}'});
      await settle(t);
      expect(painted(t, pageImages.first),
          const Size(1000, 1500));
      await disposeReader(t);
    });
  });

  group('a PDF zoomed in', () {
    setUp(() => server.larger = true);
    final sharp = find.byKey(const Key('reader.sharpPage'));
    Future<void> drawn(WidgetTester t, int many) => settleUntil(
        t, maxRounds: 60, () => sharp.evaluate().length >= many);

    Future<void> zoomIn(WidgetTester t, int times) async {
      for (var i = 0; i < times; i++) {
        await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.equal);
        await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await few(t);
      }
      await settle(t);
    }

    for (final (layout, prefs) in [
      ('single', const <String, Object>{}),
      ('double', const <String, Object>{'reader_page_layout': 'double'}),
    ]) {
      testWidgets('is drawn sharper, in the same place, $layout', (t) async {
        window(t);
        await pumpReader(t,
            server: server, tempDir: env, initialPage: 1, extraPrefs: prefs);
        await settle(t);
        expect(server.largerAsked, isEmpty);
        expect(sharp, findsNothing);
        await zoomIn(t, 6);
        await drawn(t, layout == 'single' ? 1 : 2);
        expect(server.largerAsked.toSet(),
            layout == 'single' ? {1} : {1, 2});
        expect(sharp, findsNWidgets(layout == 'single' ? 1 : 2));
        expect(t.getRect(sharp.first), pageRect(t));
        // The next page comes as fast as ever.
        server.largerAsked.clear();
        await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.digit0);
        await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await settle(t);
        await disposeReader(t);
      });
    }

    testWidgets('in Continuous', (t) async {
      window(t, const Size(1300, 700));
      server.settings = {'reading_mode': 'scroll'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      await t.pump(const Duration(milliseconds: 300));
      await settle(t);
      // As wide as the window is already more than it came with.
      await zoomIn(t, 1);
      await drawn(t, 1);
      expect(server.largerAsked, contains(0));
      expect(server.largerAsked, isNot(contains(5)));
      expect(sharp, findsWidgets);
      await disposeReader(t);
    });

    testWidgets('a scan has nothing sharper to give', (t) async {
      server.larger = false;
      window(t);
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      await zoomIn(t, 6);
      expect(sharp, findsNothing);
      await disposeReader(t);
    });

    testWidgets('iPad: as before', (t) async {
      isMac = false;
      window(t, const Size(1180, 820));
      server.settings = {'page_fit': 'fitWidth'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      expect(server.largerAsked, isEmpty);
      await disposeReader(t);
    });
  });

  for (final mac in [true, false]) {
    testWidgets(
        'the thin line fills from the right in a comic read that way, ${mac ? 'Mac' : 'iPad'}',
        (t) async {
      isMac = mac;
      window(t);
      server.settings = {'page_fit': 'fitHeight', 'reading_direction': 'rtl'};
      await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      expect(
          t.widget<AmbientProgressRail>(find.byType(AmbientProgressRail)).rtl,
          isTrue);
      await disposeReader(t);
    });
  }

  group('the space between pages in Continuous', () {
    setUp(() => server.settings = {'reading_mode': 'scroll'});
    (int, double) top(WidgetTester t) {
      final page = t
          .state<ScrollReaderState>(find.byType(ScrollReader))
          .pageAt(1)!;
      final box = t
          .widgetList<Image>(find.descendant(
              of: find.byType(ScrollReader), matching: find.byType(Image)))
          .map((i) => t.getRect(find.byWidget(i)))
          .firstWhere((r) => r.top <= 1 && r.bottom > 1);
      return (page, -box.top);
    }

    testWidgets('none, thin and wide, and the place stays', (t) async {
      window(t, const Size(1000, 640));
      final h = await pumpReader(t, server: server, tempDir: env);
      await settle(t);
      t.state<ScrollReaderState>(find.byType(ScrollReader)).jumpToPage(6);
      await settle(t);
      await t.sendEventToBinding(const PointerScrollEvent(
          position: Offset(500, 300), scrollDelta: Offset(0, 500)));
      await settle(t);
      final (page, down) = top(t);
      expect(page, 6);
      await bar(t);
      await t.tap(find.byKey(const Key('reader.aa')));
      await few(t);
      await settle(t);
      for (final (name, gap) in [('Wide', 40.0), ('Thin', 8.0), ('None', 0.0)]) {
        await t.ensureVisible(find.text(name).last);
        await few(t);
        await t.tap(find.text(name).last);
        await settle(t);
        expect(t.widget<ScrollReader>(find.byType(ScrollReader)).gap, gap);
        expect(top(t).$1, 6, reason: name);
        expect(top(t).$2, closeTo(down, 1), reason: name);
      }
      await disposeReader(t);
      expect(h, isNotNull);
    });

    testWidgets('is there, but not above the first page', (t) async {
      window(t, const Size(300, 640));
      await pumpReader(t,
          server: server, tempDir: env, extraPrefs: {'reader_scroll_gap': 'wide'});
      await settle(t);
      final rects = t
          .widgetList<Image>(find.descendant(
              of: find.byType(ScrollReader), matching: find.byType(Image)))
          .map((i) => t.getRect(find.byWidget(i)))
          .toList()
        ..sort((a, b) => a.top.compareTo(b.top));
      expect(rects[0].top, 0);
      expect(rects[1].top - rects[0].bottom, closeTo(40, .5));
      await disposeReader(t);
    });
  });
}
