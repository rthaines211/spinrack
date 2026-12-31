import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/series_direction_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/widgets/filmstrip_scrubber.dart';
import 'package:comic_reader_app/widgets/page_reader.dart';
import 'package:comic_reader_app/widgets/reader_aa_panel.dart';
import 'package:comic_reader_app/widgets/spread_reader.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

/// Two pages on an iPad: side by side while it's sideways, one while it's
/// upright, and turning it never loses the page. The Mac's version is in
/// spread_reader_test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  const sideways = Size(1180, 820), upright = Size(820, 1180);
  const doublePref = {'reader_page_layout': 'double'};
  const portrait = Size(1000, 1500);

  setUpAll(() async => env = await initReaderTestEnv());
  // Units: [0] [1,2] [3] [4,5] [6,7].
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = const [
        portraitPage,
        portraitPage,
        portraitPage,
        landscapeSpread,
        portraitPage,
        portraitPage,
        portraitPage,
        portraitPage,
      ]
      ..manifest = [
        for (var i = 0; i < 8; i++) i == 3 ? const Size(2400, 1500) : portrait,
      ],
    (s) => server = s,
    () => server,
  );

  void hold(WidgetTester tester, Size size) {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await settleImages(tester, rounds: 8);
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> turnTo(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pump();
    await settle(tester);
  }

  /// Page index -> on-screen rect of every page image in view, either layout.
  Map<int, Rect> shown(WidgetTester tester) {
    final view = tester.getRect(find.byType(ReaderScreen));
    final inPages = find.descendant(
        of: find.byWidgetPredicate((w) => w is SpreadReader || w is PageReader),
        matching: find.byType(Image));
    final out = <int, Rect>{};
    for (final e in inPages.evaluate()) {
      final url = imageUrlOf((e.widget as Image).image);
      if (url == null) continue;
      final r = tester.getRect(find.byWidget(e.widget)).intersect(view);
      if (r.width > 1 && r.height > 1) {
        out[int.parse(RegExp(r'pages/(\d+)').firstMatch(url)!.group(1)!)] = r;
      }
    }
    return out;
  }

  Set<int> pages(WidgetTester tester) => shown(tester).keys.toSet();

  Future<void> tapAt(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
  }

  double zoomOf(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
      .transformationController!
      .value
      .entry(0, 0);

  Future<void> openAa(WidgetTester tester) async {
    tester.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.bySemanticsLabel('Reader settings'));
    await tester.pump(); // the pop starts
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// These run long enough to record a reading session, whose POST may still
  /// be in flight when the reader is gone: let the server finish it.
  Future<void> close(WidgetTester tester) async {
    await disposeReader(tester);
    await settleImages(tester, rounds: 10);
    await tester.pump(const Duration(seconds: 31)); // its keep-alive timer
  }

  Finder inAa(String label) =>
      find.descendant(of: find.byType(ReaderAaPanel), matching: find.text(label));

  testWidgets('single pages stay the default, sideways too', (tester) async {
    hold(tester, sideways);
    await pumpReader(tester, server: server, tempDir: env, initialPage: 1);
    await settle(tester);
    expect(find.byType(SpreadReader), findsNothing);
    expect(pages(tester), {1});
    await close(tester);
  });

  testWidgets('turning the iPad keeps the page', (tester) async {
    hold(tester, upright);
    final h = await pumpReader(tester,
        server: server, tempDir: env, initialPage: 2, extraPrefs: doublePref);
    await settle(tester);
    expect(find.byType(SpreadReader), findsNothing);
    expect(pages(tester), {2});

    // The right-hand page of its pair: still the page it comes back to.
    await turnTo(tester, sideways);
    final pair = shown(tester);
    expect(pair.keys.toSet(), {1, 2});
    expect(pair[1]!.left, lessThan(pair[2]!.left));
    expect(h.stateOf(tester).currentPage, 2);
    await turnTo(tester, upright);
    expect(pages(tester), {2});
    expect(h.stateOf(tester).currentPage, 2);

    // Reading on while sideways comes back upright at the pair's first page.
    await turnTo(tester, sideways);
    await tapAt(tester, const Offset(1000, 400));
    expect(pages(tester), {3}, reason: 'a page that is a spread shows alone');
    await tapAt(tester, const Offset(1000, 400));
    expect(pages(tester), {4, 5});
    await turnTo(tester, upright);
    expect(pages(tester), {4});
    expect(h.stateOf(tester).currentPage, 4);
    await close(tester);
  });

  testWidgets('the last pair: finished when turned to, no page skipped upright',
      (tester) async {
    hold(tester, sideways);
    final h = await pumpReader(tester,
        server: server, tempDir: env, initialPage: 4, extraPrefs: doublePref);
    await settle(tester);
    await tapAt(tester, const Offset(1000, 400));
    expect(pages(tester), {6, 7});
    expect(h.stateOf(tester).currentPage, 7);
    await turnTo(tester, upright);
    expect(pages(tester), {6});
    expect(h.stateOf(tester).currentPage, 6);

    // Already on the last page upright: there and back stays on it.
    await tapAt(tester, const Offset(700, 600));
    expect(pages(tester), {7});
    await turnTo(tester, sideways);
    expect(pages(tester), {6, 7});
    await turnTo(tester, upright);
    expect(pages(tester), {7});
    await close(tester);
  });

  testWidgets('leaving from the last pair saves the comic as finished',
      (tester) async {
    hold(tester, sideways);
    await pumpReader(tester,
        server: server,
        tempDir: env,
        initialPage: 6,
        overRoute: true,
        extraPrefs: doublePref);
    await settle(tester);
    expect(pages(tester), {6, 7});
    await tester.dragFrom(const Offset(5, 400), const Offset(300, 0));
    await settle(tester);
    expect(find.text('below'), findsOneWidget);
    await close(tester);
    final put = server
        .requestsWhere((r) => r.method == 'PUT' && r.path == '/reading/c1')
        .last;
    expect(put.jsonBody!['current_page'], 8);
  });

  testWidgets('right to left: the lower page is on the right, a swipe right reads on',
      (tester) async {
    hold(tester, sideways);
    server.settings = {'reading_direction': 'rtl'};
    await pumpReader(tester,
        server: server, tempDir: env, initialPage: 1, extraPrefs: doublePref);
    await settle(tester);
    final pair = shown(tester);
    expect(pair.keys.toSet(), {1, 2});
    expect(pair[1]!.left, greaterThan(pair[2]!.left));
    await tester.fling(find.byType(SpreadReader), const Offset(500, 0), 1500);
    await settle(tester);
    expect(pages(tester), {3});
    await close(tester);
  });

  testWidgets('a right-to-left book turns that way with the setting on left to right, '
      'and Aa changes only its series', (tester) async {
    hold(tester, sideways);
    server
      ..settings = {'reading_direction': 'ltr'}
      ..bookDirection = 'rtl';
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        seriesId: 'S',
        initialPage: 1,
        extraPrefs: doublePref);
    await settle(tester);
    final c = h.containerOf(tester);
    var pair = shown(tester);
    expect(pair[1]!.left, greaterThan(pair[2]!.left));
    expect(c.read(seriesDirectionProvider), {'S': 'rtl'}); // for reading offline

    await openAa(tester);
    await tester.tap(inAa('LTR'));
    await settle(tester);
    pair = shown(tester);
    expect(pair[1]!.left, lessThan(pair[2]!.left));
    expect(c.read(seriesDirectionProvider), {'S': 'ltr'});
    await tester.tap(inAa('RTL'));
    await settle(tester);
    expect(c.read(seriesDirectionProvider), {'S': 'rtl'});
    expect(c.read(settingsProvider).value!.readingDirection, 'ltr');
    await close(tester);
  });

  testWidgets('another book leaves the direction to the setting', (tester) async {
    hold(tester, sideways);
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        seriesId: 'S',
        initialPage: 1,
        extraPrefs: doublePref);
    await settle(tester);
    final c = h.containerOf(tester);
    await openAa(tester);
    await tester.tap(inAa('RTL'));
    await settle(tester);
    expect(c.read(seriesDirectionProvider), isEmpty);
    expect(c.read(settingsProvider).value!.readingDirection, 'rtl');
    await close(tester);
  });

  testWidgets('a phone held sideways keeps one page and has no setting for two',
      (tester) async {
    hold(tester, const Size(932, 430));
    await pumpReader(tester,
        server: server, tempDir: env, initialPage: 1, extraPrefs: doublePref);
    await settle(tester);
    expect(find.byType(SpreadReader), findsNothing);
    await openAa(tester);
    expect(inAa('Two Pages'), findsNothing);
    await close(tester);
  });

  testWidgets('Aa: Two Pages and back, and the zoomed single page returns with its steps',
      (tester) async {
    hold(tester, sideways);
    final h = await pumpReader(tester, server: server, tempDir: env, initialPage: 1);
    await settle(tester);
    // Fit Screen, sideways: a single page starts zoomed to the width.
    expect(zoomOf(tester), greaterThan(1.3));
    await openAa(tester);
    await tester.tap(inAa('Two Pages'));
    await settle(tester);
    expect(pages(tester), {1, 2});
    expect(zoomOf(tester), 1);
    await tester.tap(inAa('Single'));
    await settle(tester);
    expect(find.byType(SpreadReader), findsNothing);
    expect(zoomOf(tester), greaterThan(1.3));
    expect(h.stateOf(tester).currentPage, 1);
    await close(tester);
  });

  testWidgets('guided zoom stays on for upright; picking it sideways goes to single pages',
      (tester) async {
    hold(tester, sideways);
    server.settings = {'zoom_mode': 'panels'};
    final h = await pumpReader(tester,
        server: server, tempDir: env, initialPage: 1, extraPrefs: doublePref);
    await settle(tester);
    expect(pages(tester), {1, 2});
    final c = h.containerOf(tester);
    await turnTo(tester, upright);
    expect(pages(tester), {1});
    expect(c.read(settingsProvider).value!.zoomMode, 'panels');
    await turnTo(tester, sideways);
    expect(pages(tester), {1, 2});

    await openAa(tester);
    await tester.tap(inAa('Panels'));
    await settle(tester);
    expect(find.byType(SpreadReader), findsNothing);
    final s = c.read(settingsProvider).value!;
    expect((s.pageLayout, s.zoomMode), ('single', 'panels'));
    await close(tester);
  });

  testWidgets('double tap zooms the pair; a drag then pans it, a turn ends it',
      (tester) async {
    hold(tester, sideways);
    final h = await pumpReader(tester,
        server: server, tempDir: env, initialPage: 1, extraPrefs: doublePref);
    await settle(tester);
    Future<void> doubleTap() async {
      await tester.tapAt(const Offset(700, 400));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(700, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
    }

    await doubleTap();
    expect(zoomOf(tester), closeTo(2.5, 0.01));
    final before = shown(tester)[2]!.left;
    await tester.drag(find.byType(SpreadReader), const Offset(-200, 0));
    await settle(tester);
    expect(h.stateOf(tester).currentPage, 1, reason: 'panned, not turned');
    expect(shown(tester)[2]!.left, lessThan(before));

    // Upright starts clean, and so does the next sideways pair.
    await turnTo(tester, upright);
    expect(zoomOf(tester), closeTo(1, 0.01));
    await turnTo(tester, sideways);
    expect(zoomOf(tester), 1);
    await doubleTap();
    await doubleTap(); // in and back out
    expect(zoomOf(tester), 1);
    await tester.fling(find.byType(SpreadReader), const Offset(-500, 0), 1500);
    await settle(tester);
    expect(pages(tester), {3});
    await close(tester);
  });

  for (final turn in ['curl', 'fade', 'none']) {
    testWidgets('page turn $turn: taps and swipes still turn the pair',
        (tester) async {
      hold(tester, sideways);
      server.settings = {'page_animation': turn};
      final h = await pumpReader(tester,
          server: server, tempDir: env, initialPage: 1, extraPrefs: doublePref);
      await settle(tester);
      expect(find.byKey(const Key('reader.curlDrag')), findsNothing);
      await tapAt(tester, const Offset(1000, 400));
      expect(pages(tester), {3});
      await tester.fling(find.byType(SpreadReader), const Offset(-500, 0), 1500);
      await settle(tester);
      expect(pages(tester), {4, 5});
      await turnTo(tester, upright);
      expect(pages(tester), {4});
      expect(h.stateOf(tester).currentPage, 4);
      await close(tester);
    });
  }

  testWidgets('no page sizes from the server: pages seen upright pair right at once',
      (tester) async {
    hold(tester, upright);
    server.manifest = const [];
    await pumpReader(tester,
        server: server, tempDir: env, initialPage: 3, extraPrefs: doublePref);
    await settle(tester);
    expect(pages(tester), {3});
    await turnTo(tester, sideways);
    expect(pages(tester), {3}, reason: 'known to be a spread, so alone');
    await close(tester);
  });

  testWidgets('the page strip marks both pages', (tester) async {
    hold(tester, sideways);
    await pumpReader(tester,
        server: server,
        tempDir: env,
        initialPage: 1,
        seriesIssues: const [
          SeriesIssue(id: 'c1', name: 'Issue 1', coverUrl: '', status: 'reading'),
        ],
        currentIssueIndex: 0,
        extraPrefs: doublePref);
    await settle(tester);
    tester.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.widget<FilmstripScrubber>(find.byType(FilmstripScrubber)).highlightPages,
        {1, 2});
    await close(tester);
  });
}
