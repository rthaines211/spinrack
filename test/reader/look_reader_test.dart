import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/chapter_candidate.dart';
import 'package:comic_reader_app/models/reading_progress.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/chapter_merge.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:comic_reader_app/widgets/bedtime_card.dart';
import 'package:comic_reader_app/widgets/chapter_list_sheet.dart';
import 'package:comic_reader_app/widgets/chapter_review_sheet.dart';
import 'package:comic_reader_app/widgets/end_card.dart';
import 'package:comic_reader_app/widgets/filmstrip_scrubber.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/look_parts.dart';
import 'package:comic_reader_app/widgets/look_reader.dart';
import 'package:comic_reader_app/widgets/reader_toolbar.dart';
import 'package:comic_reader_app/widgets/sleep_warning_overlay.dart';
import 'package:comic_reader_app/widgets/tap_zone_onboarding.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/providers/providers.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

const _phone = Size(390, 844), _ipad = Size(1194, 834);

/// Look D's reader: its bars, menus and end page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  setUp(() => newLook = true);
  tearDown(() => newLook = false);
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(10, portraitPage)
      ..comics['c2'] = List.filled(10, portraitPage)
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );

  void size(WidgetTester t, Size size) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  SeriesIssue issue(String id, int n, {bool read = false}) => SeriesIssue(
      id: id,
      name: 'Moth Season 00$n.cbz',
      number: '$n',
      coverUrl: '/comics/$id/cover',
      status: read ? 'completed' : 'unread',
      currentPage: read ? 10 : null,
      totalPages: 10);

  Future<ReaderScreenState> open(WidgetTester t,
      {Size on = _phone,
      int page = 4,
      List<SeriesIssue>? issues,
      int? at,
      Map<String, Object> prefs = const {}}) async {
    size(t, on);
    await pumpReader(t,
        server: server,
        tempDir: env,
        initialPage: page,
        seriesId: 's1',
        seriesIssues: issues,
        currentIssueIndex: at,
        overRoute: true,
        extraPrefs: {'reader_zone_peek': false, ...prefs},
        extraOverrides: [
          coverColorProvider.overrideWith((ref, id) => CoverColor.none),
          endPicksProvider.overrideWith((ref, id) => Stream.value(const [
                ReadingProgress(
                    comicId: 'c2',
                    currentPage: 3,
                    totalPages: 10,
                    issueName: 'Other 001.cbz'),
              ])),
        ]);
    await settlePage(t);
    return t.state<ReaderScreenState>(find.byType(ReaderScreen));
  }

  testWidgets('phone: the bars, and More as a sheet with the sleep timer',
      (t) async {
    final reader = await open(t);
    expect(find.byType(LookReaderTitle), findsNothing);
    reader.showChrome();
    await settleImages(t, rounds: 8);

    expect(find.byType(LookReaderTitle), findsOneWidget);
    expect(find.text('Page 5 of 10'), findsOneWidget);
    expect(find.textContaining('min left'), findsOneWidget);
    // The bars reach both edges.
    expect(t.getSize(find.byType(ReaderTopBar)).width, 390);
    expect(t.getRect(find.byType(FilmstripScrubber)).bottom, 844);
    // The moon waits in More until the timer runs.
    expect(find.byKey(const Key('reader.sleep')), findsNothing);
    await t.tap(find.byKey(const Key('reader.more')));
    await settleImages(t, rounds: 8);
    expect(find.byType(LookSheet), findsOneWidget);
    await t.tap(find.text('Sleep timer'));
    await settleImages(t, rounds: 8);
    expect(find.byType(LookSheet), findsNothing);
    expect(find.byKey(const Key('reader.sleep')), findsOneWidget);

    // A page turn from the volume keys or a remote closes the sheet too.
    await t.tap(find.byKey(const Key('reader.more')));
    await settleImages(t, rounds: 8);
    expect(find.byType(LookSheet), findsOneWidget);
    reader.hideChrome();
    await settleImages(t, rounds: 12);
    expect(find.byType(LookSheet), findsNothing);
    expect(find.byType(ReaderTopBar), findsNothing);
    await disposeReader(t);
  });

  testWidgets('the end of the name that is never cut', (t) async {
    const annual = SeriesIssue(
        id: 'c1',
        name: 'Test Series Annual 2.cbz',
        number: '2',
        coverUrl: '/comics/c1/cover',
        status: 'unread',
        annual: true);
    final reader = await open(t, issues: const [annual], at: 0);
    reader.showChrome();
    await settleImages(t, rounds: 8);
    final tag = t.widget<LookReaderTitle>(find.byType(LookReaderTitle));
    expect(tag.issue, 'Annual 2');
    expect(tag.title, endsWith(' Annual 2'));
    await disposeReader(t);
  });

  testWidgets('VoiceOver: the page opens the controls, and they answer',
      (t) async {
    final reader = await open(t);
    final page = find.semantics.byLabel('Comic page');
    expect(find.byType(ReaderTopBar), findsNothing);
    t.semantics.tap(page);
    await settleImages(t, rounds: 8);
    expect(find.byType(ReaderTopBar), findsOneWidget);
    for (final name in ['Close', 'Bookmark', 'Reader settings', 'More']) {
      expect(t.getSemantics(find.bySemanticsLabel(name)),
          isSemantics(isButton: true, hasTapAction: true),
          reason: name);
    }
    reader.hideChrome();
    await settleImages(t, rounds: 8);
    await settlePage(t);
    t.semantics.increase(page);
    await settleUntil(
        t, () => find.semantics.byValue('Page 6 of 10').evaluate().isNotEmpty,
        maxRounds: 60);
    expect(t.getSemantics(find.bySemanticsLabel('Comic page')),
        isSemantics(value: 'Page 6 of 10'));
    await disposeReader(t);
  });

  testWidgets('VoiceOver: turning a page in scroll mode moves the view',
      (t) async {
    server.settings = {'page_fit': 'fitWidth', 'reading_mode': 'scroll'};
    await open(t);
    double top() => t
        .state<ScrollableState>(find
            .descendant(
                of: find.byType(ScrollReader), matching: find.byType(Scrollable))
            .first)
        .position
        .pixels;
    final before = top();
    t.semantics.increase(find.semantics.byLabel('Comic page'));
    await settleUntil(
        t, () => find.semantics.byValue('Page 6 of 10').evaluate().isNotEmpty,
        maxRounds: 60);
    expect(t.getSemantics(find.bySemanticsLabel('Comic page')),
        isSemantics(value: 'Page 6 of 10'));
    expect(top(), greaterThan(before));
    // Let the saved page reach the server before it stops.
    await t.pump(const Duration(seconds: 3));
    await settleImages(t, rounds: 10);
    await disposeReader(t);
  });

  testWidgets('phone: typing a page, and the way back', (t) async {
    final reader = await open(t);
    reader.showChrome();
    await settleImages(t, rounds: 8);
    await t.tap(find.byKey(const Key('pageJumpPill.pill')));
    await t.pump();
    await t.enterText(find.byKey(const Key('pageJumpPill.field')), '9');
    await t.tap(find.byKey(const Key('pageJumpPill.go')));
    await settleImages(t);
    expect(find.textContaining('9 of 10'), findsOneWidget);
    expect(find.text('Back to page 5'), findsOneWidget);
    await disposeReader(t);
  });

  testWidgets('iPad: the rail stays by the thumb and Close across from it',
      (t) async {
    final reader = await open(t, on: _ipad);
    reader.showChrome();
    await settleImages(t, rounds: 8);
    final aa = t.getCenter(find.byKey(const Key('reader.aa')));
    expect(aa.dx, greaterThan(1194 - 60));
    expect(aa.dy, greaterThan(ReaderTopBar.railTop));
    expect(t.getCenter(find.byKey(const Key('reader.back'))).dx, lessThan(60));
    expect(find.byKey(const Key('reader.sleep')), findsOneWidget);

    await t.tap(find.byKey(const Key('reader.aa')));
    await settleImages(t, rounds: 12);
    expect(find.text('Page view'), findsOneWidget);
    expect(find.text('Direction'), findsOneWidget);
    await disposeReader(t);
  });

  testWidgets('a big phone on its side has the bar, not a rail it cannot fit',
      (t) async {
    final reader = await open(t, on: const Size(932, 430));
    reader.showChrome();
    await settleImages(t, rounds: 8);
    expect(t.getCenter(find.byKey(const Key('reader.aa'))).dy, lessThan(60));
    await t.tap(find.byKey(const Key('reader.aa')));
    await settleImages(t, rounds: 12);
    expect(find.text('Page view'), findsOneWidget);
    await disposeReader(t);
  });

  testWidgets('Reduce Motion: the bars fade in where they are', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final reader = await open(t);
    reader.showChrome();
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(t.getTopLeft(find.byType(ReaderTopBar)), Offset.zero);
    await settleImages(t, rounds: 6);
    await disposeReader(t);
  });

  testWidgets('end of an issue: the next one, with no page count over it',
      (t) async {
    await open(t,
        page: 10, issues: [issue('c1', 4), issue('c2', 5)], at: 0);
    expect(find.textContaining('Up next:'), findsOneWidget);
    expect(find.text('1 of 2 read'), findsOneWidget);
    expect(find.text('1 to go'), findsOneWidget);
    expect(find.text('11 of 10'), findsNothing);
    await t.tap(find.byKey(const Key('endcard.next')));
    await settleImages(t);
    expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).comicId, 'c2');
    await disposeReader(t);
  });

  group('annuals', () {
    SeriesIssue annual(String id, {bool read = false}) => SeriesIssue(
        id: id,
        name: 'Moth Season Annual 001.cbz',
        number: '1',
        coverUrl: '',
        annual: true,
        annualName: 'Annual 1',
        status: read ? 'completed' : 'unread',
        currentPage: read ? 10 : null,
        totalPages: 10);

    testWidgets('are named at the end of the issue before, and counted',
        (t) async {
      await open(t,
          page: 10, issues: [issue('c1', 4), annual('c2'), issue('c3', 5)], at: 0);
      expect(find.bySemanticsLabel(RegExp('Annual 1')), findsWidgets);
      expect(find.text('1 of 3 read'), findsOneWidget);
      await t.tap(find.byKey(const Key('endcard.next')));
      await settleImages(t);
      expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).comicId, 'c2');
      await disposeReader(t);
    });

    testWidgets('are left out of the count when Settings says so', (t) async {
      await open(t,
          page: 10,
          issues: [issue('c1', 4), annual('c2'), issue('c3', 5)],
          at: 0,
          prefs: {'count_annuals': false});
      expect(find.text('1 of 2 read'), findsOneWidget);
      await disposeReader(t);
    });

    testWidgets('finishing one is not finishing an issue then', (t) async {
      await open(t,
          page: 10,
          issues: [issue('c0', 4), annual('c1'), issue('c2', 5)],
          at: 1,
          prefs: {'count_annuals': false});
      expect(find.textContaining('Annual 1 complete.'), findsOneWidget);
      expect(find.text('0 of 2 read'), findsOneWidget);
      await disposeReader(t);
    });
  });

  testWidgets('end of a series: another comic opens where it was left',
      (t) async {
    await open(t,
        page: 10,
        issues: [issue('c0', 3, read: true), issue('c1', 4)],
        at: 1);
    expect(find.text('All caught up'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Other 001'));
    await settleImages(t);
    final next = t.widget<ReaderScreen>(find.byType(ReaderScreen));
    expect((next.comicId, next.initialPage), ('c2', 3));
    await disposeReader(t);
  });

  /// [child] on a page of its own, at the largest text the parts must fit.
  Future<void> show(WidgetTester t, Widget child,
      {Size on = const Size(320, 568), double text = 2.4}) async {
    size(t, on);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        coverColorProvider.overrideWith((ref, id) => CoverColor.none),
        endPicksProvider.overrideWith((ref, id) => Stream.value(const [])),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!),
        home: Scaffold(body: child),
      ),
    ));
    await t.pumpAndSettle();
  }

  EndCard end({SeriesIssue? next, String? note, int read = 4}) => EndCard(
      currentIssueTitle: 'x',
      currentSeriesName: 'The Unbelievably Long Tales of the Northlight',
      currentCoverUrl: '',
      readCount: read,
      totalCount: 12,
      nextIssue: next,
      offlineNote: note,
      currentIssueName: 'Issue #4',
      onNext: () {},
      onBackToSeries: () {},
      onClose: () {},
      onPick: (_) {});

  const noCover = SeriesIssue(
      id: 'n', name: 'n.cbz', number: '6', coverUrl: '', status: 'unread');

  for (final on in const [Size(320, 568), Size(568, 320), _ipad]) {
    testWidgets('end page fits ${on.width.toInt()} wide with large text',
        (t) async {
      await show(t, end(next: noCover, note: "#5 isn't on this iPhone"),
          on: on);
      expect(find.textContaining("#5 isn't on this iPhone. Next on this"),
          findsOneWidget);
      await show(t, end(note: "#5 isn't on this iPhone"), on: on);
      expect(find.textContaining("You're offline"), findsOneWidget);
      await show(t, end(), on: on);
      expect(find.text("That's the last issue"), findsOneWidget);
      await show(t, end(read: 12), on: on);
      expect(find.text('All caught up'), findsOneWidget);
    });
  }

  testWidgets('the cards over a page fit a small phone with large text',
      (t) async {
    var done = '';
    await show(
        t,
        BedtimeCard(
            minutes: 30,
            accent: Colors.amber,
            onStart: () => done = 'start',
            onDismiss: () {},
            onSnooze: () {}));
    await t.ensureVisible(find.text('Start 30 minutes'));
    await t.tap(find.text('Start 30 minutes'));
    await t.pumpAndSettle();
    expect(done, 'start');

    await show(
        t,
        TapZoneOnboarding(
            onDismiss: () {}, layout: 'edge', accent: Colors.amber));
    expect(find.text('Back'), findsOneWidget);
    expect(find.text('Got it'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider
              .overrideWithValue(await SharedPreferences.getInstance())
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SleepWarningOverlay(
                remaining: () => const Duration(seconds: 28),
                lead: const Duration(seconds: 60),
                accent: Colors.amber,
                onExtend: () => done = 'extend',
                onRestart: () {},
                onCancel: () {},
                onDismiss: () {}),
          ),
        )));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('0:28'), findsOneWidget);
    await t.tap(find.byKey(const Key('sleep.extend')));
    expect(done, 'extend');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('chapters: the one being read is marked, and a tap jumps',
      (t) async {
    int? jumped;
    await show(
        t,
        Builder(
            builder: (context) => TextButton(
                onPressed: () => showChapterListSheet(context,
                    chapters: const [
                      ReaderChapter(
                          pageNum: 0, title: 'What June counts', editable: false),
                      ReaderChapter(
                          pageNum: 8,
                          title: 'The one extra',
                          editable: true,
                          id: 'x'),
                    ],
                    currentPage: 9,
                    onJump: (p) => jumped = p,
                    onAdd: (_, _) {},
                    onRename: (_, _) {},
                    onDelete: (_) {},
                    onDetect: () {}),
                child: const Text('open'))),
        on: _phone,
        text: 1.6);
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    final rows = t.widgetList<LookRow>(find.byType(LookRow)).toList();
    expect([for (final r in rows) r.selected], [false, true]);
    await t.tap(find.text('What June counts'));
    await t.pumpAndSettle();
    expect(jumped, 0);
    expect(find.byType(LookSheet), findsNothing);
  });

  testWidgets('found chapters: an unticked one is left out', (t) async {
    List<ChapterCandidate>? kept;
    await show(
        t,
        Builder(
            builder: (context) => TextButton(
                onPressed: () async => kept = await showChapterReviewSheet(
                        context,
                        candidates: const [
                          ChapterCandidate(
                              page: 0,
                              title: 'One',
                              source: 'text',
                              confidence: 'high'),
                          ChapterCandidate(
                              page: 7,
                              title: 'Two',
                              source: 'text',
                              confidence: 'low'),
                        ]),
                child: const Text('open'))),
        on: _phone,
        text: 1);
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Add 2 chapters'), findsOneWidget);
    await t.tap(find.text('Two'));
    await t.pumpAndSettle();
    await t.tap(find.text('Add 1 chapter'));
    await t.pumpAndSettle();
    expect([for (final c in kept!) c.title], ['One']);
  });

  testWidgets('a comic that will not open: why, try again, or back',
      (t) async {
    var tries = 0, back = 0;
    await show(
        t,
        LookDeadEnd(
            title: "This comic won't open",
            line: "Couldn't open this comic. Check your connection.",
            onRetry: () => tries++,
            onBack: () => back++));
    await t.ensureVisible(find.text('Try again'));
    await t.tap(find.text('Try again'));
    await t.ensureVisible(find.text('Back'));
    await t.tap(find.text('Back'));
    expect((tries, back), (1, 1));
    expect(find.byType(LookButton), findsOneWidget);
  });
}
