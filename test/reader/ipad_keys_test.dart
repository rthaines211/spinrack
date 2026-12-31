import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/device_lock.dart';
import 'package:comic_reader_app/widgets/filmstrip_scrubber.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:comic_reader_app/widgets/spread_reader.dart';

import '../privacy/privacy_fakes.dart';
import 'fake_comic_server.dart';
import 'harness.dart';

/// A keyboard on an iPad: the Mac reader's keys, and the ones only it has.
/// The Mac's own are in reader_keys_test.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(5, portraitPage)
      ..comics['c2'] = List.filled(5, portraitPage)
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await settleImages(tester, rounds: 10);
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k,
      {bool meta = false, bool shift = false}) async {
    if (meta) await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(k);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (meta) await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 600));
    await settle(tester);
  }

  testWidgets('arrows, space, Page Down and Up turn the page', (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    int page() => h.stateOf(tester).currentPage;
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(page(), 1);
    await key(tester, LogicalKeyboardKey.space);
    expect(page(), 2);
    await key(tester, LogicalKeyboardKey.pageDown);
    expect(page(), 3);
    await key(tester, LogicalKeyboardKey.pageUp);
    expect(page(), 2);
    await key(tester, LogicalKeyboardKey.space, shift: true);
    expect(page(), 1);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(page(), 0);
    await disposeReader(tester);
  });

  testWidgets('right to left: the left arrow reads on', (tester) async {
    server.settings = {'page_fit': 'fitHeight', 'reading_direction': 'rtl'};
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.arrowLeft);
    expect(h.stateOf(tester).currentPage, 1);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.stateOf(tester).currentPage, 0);
    await disposeReader(tester);
  });

  testWidgets('End and Home go to the last and first page', (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.end);
    expect(h.stateOf(tester).currentPage, 4);
    await key(tester, LogicalKeyboardKey.home);
    expect(h.stateOf(tester).currentPage, 0);
    await disposeReader(tester);
  });

  testWidgets('up shows the controls, down hides them', (tester) async {
    await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    expect(find.byType(FilmstripScrubber), findsNothing);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(find.byType(FilmstripScrubber), findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byType(FilmstripScrubber), findsNothing);
    await disposeReader(tester);
  });

  testWidgets('cmd D bookmarks the page, again takes it off', (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.keyD, meta: true);
    expect(h.notifierOf(tester).isBookmarked(0), isTrue);
    await key(tester, LogicalKeyboardKey.keyD, meta: true);
    expect(h.notifierOf(tester).isBookmarked(0), isFalse);
    await disposeReader(tester);
  });

  testWidgets('cmd G: typing a page number goes there, and turns nothing',
      (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.keyG, meta: true);
    final field = find.byKey(const Key('pageJumpPill.field'));
    expect(field, findsOneWidget);
    await key(tester, LogicalKeyboardKey.arrowRight);
    await key(tester, LogicalKeyboardKey.end);
    expect(h.stateOf(tester).currentPage, 0);
    await tester.enterText(field, '4');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(h.stateOf(tester).currentPage, 3);
    // The keys work again.
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.stateOf(tester).currentPage, 4);
    await disposeReader(tester);
  });

  for (final (name, k, meta) in [
    ('Esc', LogicalKeyboardKey.escape, false),
    ('cmd period', LogicalKeyboardKey.period, true),
  ]) {
    testWidgets('$name closes the reader', (tester) async {
      await pumpReader(tester, server: server, tempDir: env, overRoute: true);
      await settle(tester);
      await key(tester, k, meta: meta);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(ReaderScreen), findsNothing);
      await disposeReader(tester);
    });
  }

  testWidgets('two quick Escs close the reader only', (tester) async {
    await pumpReader(tester, server: server, tempDir: env, overRoute: true);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(ReaderScreen), findsNothing);
    expect(find.text('below'), findsOneWidget);
    await disposeReader(tester);
  });

  testWidgets('cmd 2 sideways shows two pages and leaves zoom on',
      (tester) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'};
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.digit2, meta: true);
    expect(find.byType(SpreadReader), findsOneWidget);
    expect(h.containerOf(tester).read(settingsProvider).value!.zoomMode, 'panels');
    await key(tester, LogicalKeyboardKey.digit3, meta: true);
    expect(find.byType(ScrollReader), findsOneWidget);
    await key(tester, LogicalKeyboardKey.digit1, meta: true);
    expect(find.byType(ScrollReader), findsNothing);
    expect(find.byType(SpreadReader), findsNothing);
    await disposeReader(tester);
  });

  testWidgets('cmd 2 upright says when two pages show; on a phone it does nothing',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1100);
    addTearDown(tester.view.reset);
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    String layout() =>
        h.containerOf(tester).read(settingsProvider).value!.pageLayout;
    tester.view.physicalSize = const Size(400, 800);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.digit2, meta: true);
    expect(layout(), 'single');
    tester.view.physicalSize = const Size(800, 1100);
    await settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('sideways'), findsOneWidget);
    expect(layout(), 'double');
    await settle(tester);
    await disposeReader(tester);
  });

  testWidgets('scroll: the arrows and End move the pages', (tester) async {
    server.settings = {'reading_mode': 'scroll'};
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settle(tester);
    final list = find.descendant(
        of: find.byType(ScrollReader), matching: find.byType(Scrollable));
    double offset() =>
        tester.state<ScrollableState>(list.first).position.pixels;
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(offset(), greaterThan(0));
    expect(find.byType(FilmstripScrubber), findsNothing);
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(offset(), moreOrLessEquals(0, epsilon: 1));
    await key(tester, LogicalKeyboardKey.end);
    expect(h.stateOf(tester).currentPage, 4);
    await key(tester, LogicalKeyboardKey.home);
    expect(offset(), moreOrLessEquals(0, epsilon: 1));
    await disposeReader(tester);
  });

  testWidgets('the keys work again once Face ID lifts the cover', (tester) async {
    final covered = ValueNotifier(false);
    addTearDown(covered.dispose);
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        // What LockKeeper does while its cover is up.
        builder: (_, child) => ValueListenableBuilder(
            valueListenable: covered,
            builder: (_, on, _) => ExcludeFocus(excluding: on, child: child!)),
        extraOverrides: [deviceLockProvider.overrideWithValue(FakeLock())]);
    await settle(tester);
    covered.value = true;
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.stateOf(tester).currentPage, 0);
    covered.value = false;
    await h.containerOf(tester).read(locksOpenProvider.notifier).open('x');
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.stateOf(tester).currentPage, 1);
    await disposeReader(tester);
  });

  testWidgets('Return on the end page opens the next issue', (tester) async {
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        seriesId: 'S',
        initialPage: 4,
        currentIssueIndex: 0,
        seriesIssues: [
          for (final id in ['c1', 'c2'])
            SeriesIssue(id: id, name: '$id.cbz', number: id.substring(1), coverUrl: '', status: 'unread'),
        ]);
    await settle(tester);
    await key(tester, LogicalKeyboardKey.enter);
    expect(h.stateOf(tester).currentPage, 4, reason: 'only on the end page');
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(h.stateOf(tester).currentPage, 5);
    await key(tester, LogicalKeyboardKey.enter);
    await settle(tester);
    expect(tester.widget<ReaderScreen>(find.byType(ReaderScreen)).comicId, 'c2');
    await disposeReader(tester);
  });
}
