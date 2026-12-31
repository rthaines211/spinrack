import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/widgets/end_card.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/widgets/filmstrip_scrubber.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(12, portraitPage)
      ..settings = {'reading_mode': 'scroll'},
    (s) => server = s,
    () => server,
  );

  testWidgets('scroll mode renders ScrollReader and scrolls through pages',
      (tester) async {
    await pumpReader(tester, server: server, tempDir: env);
    await settleImages(tester);
    expect(find.byType(ScrollReader), findsOneWidget);

    final scrollable = tester.state<ScrollableState>(find.descendant(
        of: find.byType(ScrollReader), matching: find.byType(Scrollable)));
    final before = scrollable.position.pixels;

    await tester.drag(find.byType(ScrollReader), const Offset(0, -2000));
    await settleImages(tester);

    // Scrolling must actually move the viewport, not just survive.
    expect(scrollable.position.pixels, greaterThan(before),
        reason: 'drag must advance scroll offset');
    // ListView must still be alive.
    expect(find.byType(ScrollReader), findsOneWidget);
    await disposeReader(tester);
  });

  testWidgets('scrolling triggers prefetch of upcoming pages', (tester) async {
    await pumpReader(tester, server: server, tempDir: env);
    await settleImages(tester);
    final before = server
        .requestsWhere((r) => r.path.startsWith('/comics/c1/pages/'))
        .length;

    await tester.drag(find.byType(ScrollReader), const Offset(0, -3000));
    await settleImages(tester);

    final after = server
        .requestsWhere((r) => r.path.startsWith('/comics/c1/pages/'))
        .length;
    expect(after, greaterThan(before),
        reason: 'prefetcher must request pages as the viewport moves');
    await disposeReader(tester);
  });

  testWidgets('scrolling advances reading progress', (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settleImages(tester);

    await tester.drag(find.byType(ScrollReader), const Offset(0, -4000));
    await settleImages(tester);

    // onPageChanged wires into goToPage — currentPage must have advanced.
    expect(h.stateOf(tester).currentPage, greaterThan(0));

    // saveProgressNow flushes the debounce and issues the PUT.
    await tester.runAsync(
        () => h.notifierOf(tester).saveProgressNow());
    await settleImages(tester);

    final puts = server.requestsWhere(
        (r) => r.method == 'PUT' && r.path.startsWith('/reading/'));
    expect(puts, isNotEmpty);
    expect(puts.last.jsonBody!['current_page'] as int, greaterThan(0),
        reason: 'scroll progress must reach the server, not just local state');
    await disposeReader(tester);
  });

  // GitHub issue 92: the page grid, the scrubber and chapters all jump so.
  testWidgets('a jump moves the view, and what is saved is the page on screen',
      (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settleImages(tester);
    tester.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await tester.pump(const Duration(milliseconds: 300));
    tester
        .widget<FilmstripScrubber>(find.byType(FilmstripScrubber))
        .onPageSelected(9);
    await tester.pump();
    await settleImages(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.stateOf(tester).currentPage, 9);
    final view = tester.getRect(find.byType(ScrollReader));
    final page = tester.getRect(find.byWidgetPredicate((w) =>
        pageImages.evaluate().any((e) => e.widget == w) &&
        pageUrlOf(w).endsWith('/pages/9')));
    expect(page.top, lessThanOrEqualTo(view.top + 1));
    expect(page.bottom, greaterThan(view.top + 1));
    await disposeReader(tester);
  });

  testWidgets('scroll mode resumes at saved page', (tester) async {
    // Pump with initialPage: 8 in a 12-page comic.
    final h = await pumpReader(tester,
        server: server, tempDir: env, initialPage: 8);
    await settleImages(tester);

    // The heuristic (offset = initialPage * viewportHeight) is approximate;
    // allow ±1 tolerance for rounding at the floor boundary.
    expect(h.stateOf(tester).currentPage, greaterThanOrEqualTo(7));

    // The fake server must have received a request for page 8 (or nearby),
    // confirming the viewport actually jumped and triggered prefetch/render.
    final pageRequests = server.requestsWhere(
        (r) => r.path.startsWith('/comics/c1/pages/'));
    final requestedIndices = pageRequests
        .map((r) => int.tryParse(r.path.split('/').last) ?? -1)
        .toList();
    expect(requestedIndices.any((i) => i >= 7),
        isTrue,
        reason: 'server should have received requests for pages near 8');
    await disposeReader(tester);
  });

  testWidgets('end card renders after last page when series context exists',
      (tester) async {
    const issues = [
      SeriesIssue(id: 'c1', name: 'Issue 1', coverUrl: '', status: 'reading'),
      SeriesIssue(id: 'c2', name: 'Issue 2', coverUrl: '', status: 'unread'),
    ];
    await pumpReader(tester,
        server: server,
        tempDir: env,
        seriesIssues: issues,
        currentIssueIndex: 0);
    await settleImages(tester);

    // Scroll the ListView to its maximum extent so the end-card virtual item
    // (index pageCount) is built. scrollUntilVisible drives the Scrollable
    // incrementally until the target is in the viewport.
    await tester.scrollUntilVisible(
      find.byKey(const Key('endcard.next')),
      500.0,
      scrollable: find.descendant(
          of: find.byType(ScrollReader), matching: find.byType(Scrollable)),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const Key('endcard.next')), findsOneWidget,
        reason: 'end card virtual page must render at list end');
    await disposeReader(tester);
  });

  group('finished, then scrolled back up a little', () {
    const issues = [
      SeriesIssue(id: 'c1', name: 'Issue 1', coverUrl: '', status: 'reading'),
      SeriesIssue(id: 'c2', name: 'Issue 2', coverUrl: '', status: 'unread'),
    ];

    Future<ReaderHarness> toTheEndAndBack(
        WidgetTester tester, double back) async {
      server.comics['c2'] = List.filled(3, portraitPage);
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 11,
          seriesIssues: issues,
          currentIssueIndex: 0);
      await settleImages(tester);
      final list = tester.state<ScrollableState>(find.descendant(
          of: find.byType(ScrollReader), matching: find.byType(Scrollable)));
      list.position.jumpTo(list.position.maxScrollExtent);
      await settleImages(tester);
      expect(h.stateOf(tester).currentPage, 12);
      list.position.jumpTo(list.position.maxScrollExtent - back);
      await settleImages(tester);
      await tester.pump(const Duration(seconds: 3)); // the save
      await settleImages(tester, rounds: 5);
      return h;
    }

    Future<int?> saved(WidgetTester tester, ReaderHarness h) async =>
        (await tester.runAsync(() => h.mirrorDb.progressForComic('c1')))
            ?.currentPage;

    testWidgets('it stays finished', (tester) async {
      final h = await toTheEndAndBack(tester, 40);
      final at = await saved(tester, h);
      await disposeReader(tester);
      expect(at, 12);
    });

    testWidgets('further back, Next still finishes it', (tester) async {
      final h = await toTheEndAndBack(tester, 330);
      expect(await saved(tester, h), 11);
      tester.widget<EndCard>(find.byType(EndCard)).onNext();
      await settleImages(tester);
      await tester.pump(const Duration(seconds: 3));
      await settleImages(tester, rounds: 5);
      final at = await saved(tester, h);
      await disposeReader(tester);
      expect(at, 12);
    });
  });
}
