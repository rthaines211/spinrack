import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart' show sharedPrefsProvider;
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/providers/shifted_pairs_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/bedtime_card.dart';
import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/end_card.dart';
import 'package:comic_reader_app/widgets/get_spinrack.dart';
import 'package:comic_reader_app/widgets/page_grid_overlay.dart';
import 'package:comic_reader_app/widgets/reader_aa_panel.dart';
import 'package:comic_reader_app/widgets/reader_settings_form.dart';
import 'package:comic_reader_app/widgets/reader_toolbar.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:comic_reader_app/widgets/spread_reader.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens/mac_first_run_fakes.dart';
import 'fake_comic_server.dart';
import 'harness.dart';

/// The reader in the LCS window does what a Mac app does: zoom keys, a menu
/// under a right click, page widths, pairs that fit and shift, and none of the
/// iPad's own choices. Each group ends with the iPad as it was.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(7, portraitPage)
      ..comics['c2'] = List.filled(3, portraitPage)
      ..comics['empty'] = const []
      ..manifest = List.filled(7, const Size(1000, 1500))
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  const double2 = {'reader_page_layout': 'double'};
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

  void window(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Matrix4 zoom(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
      .transformationController!
      .value;

  double scale(WidgetTester tester) => zoom(tester).entry(0, 0);

  Set<int> shown(WidgetTester tester) => {
        for (final i in tester.widgetList<Image>(find.descendant(
            of: find.byType(SpreadReader), matching: find.byType(Image))))
          if (tester.getRect(find.byWidget(i)).overlaps(
              tester.getRect(find.byType(SpreadReader)).deflate(1)))
            int.parse(RegExp(r'pages/(\d+)')
                .firstMatch(imageUrlOf(i.image)!)!
                .group(1)!),
      };

  Future<void> meta(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> arrow(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
  }

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    await tester.tapAt(at,
        buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> choose(WidgetTester tester, String item) async {
    await tester.tap(find.text(item));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openAa(WidgetTester tester) async {
    tester.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const Key('reader.aa')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await settleImages(tester, rounds: 4);
  }

  Future<void> openMore(WidgetTester tester) async {
    tester.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.bySemanticsLabel('More'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('All Pages', () {
    Future<Set<String>> asked(WidgetTester tester) async {
      window(tester, const Size(1200, 800));
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await openMore(tester);
      await tester.tap(find.text('All pages'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final urls = {
        for (final i in tester.widgetList<Image>(find.descendant(
            of: find.byType(PageGridOverlay), matching: find.byType(Image))))
          if (imageUrlOf(i.image) case final url?) Uri.parse(url).path,
      };
      await settleImages(tester, rounds: 6);
      Navigator.of(tester.element(find.byType(PageGridOverlay))).pop();
      await settle(tester);
      await disposeReader(tester);
      return urls;
    }

    testWidgets("shows the server's small pictures", (tester) async {
      final urls = await asked(tester);
      expect(urls, hasLength(7));
      expect(urls, everyElement(endsWith('/thumbnail')));
    });

    testWidgets('the iPad asks for what it always has', (tester) async {
      isMac = false;
      final urls = await asked(tester);
      expect(urls, hasLength(7));
      expect(urls, everyElement(isNot(contains('thumbnail'))));
    });
  });

  group('zoom keys', () {
    testWidgets('zoom in, out and to 100% on a single page', (tester) async {
      window(tester, const Size(800, 600));
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      expect(scale(tester), 1);
      await meta(tester, LogicalKeyboardKey.equal);
      expect(scale(tester), closeTo(1.25, .01));
      await meta(tester, LogicalKeyboardKey.numpadAdd);
      expect(scale(tester), closeTo(1.5625, .01));
      await meta(tester, LogicalKeyboardKey.minus);
      expect(scale(tester), closeTo(1.25, .01));
      // 1000 pixels wide, shown 400 wide.
      await meta(tester, LogicalKeyboardKey.digit0);
      expect(scale(tester), closeTo(2.5, .01));
      for (var i = 0; i < 8; i++) {
        await meta(tester, LogicalKeyboardKey.minus);
      }
      expect(scale(tester), closeTo(1, .001));
      expect(h.stateOf(tester).currentPage, 0);
      await disposeReader(tester);
    });

    testWidgets('pressed quickly, each press counts', (tester) async {
      window(tester, const Size(800, 600));
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.equal);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump(const Duration(milliseconds: 600));
      expect(scale(tester), closeTo(1.953, .01));
      await disposeReader(tester);
    });

    testWidgets('and on two pages', (tester) async {
      window(tester, const Size(800, 600));
      await pumpReader(tester,
          server: server, tempDir: env, initialPage: 1, extraPrefs: double2);
      await settle(tester);
      await meta(tester, LogicalKeyboardKey.equal);
      expect(scale(tester), closeTo(1.25, .01));
      await meta(tester, LogicalKeyboardKey.digit0);
      expect(scale(tester), closeTo(2.5, .01));
      await meta(tester, LogicalKeyboardKey.minus);
      expect(scale(tester), closeTo(2, .01));
      expect(shown(tester), isNotEmpty);
      await disposeReader(tester);
    });

    testWidgets('in Continuous they change the page width', (tester) async {
      window(tester, const Size(1000, 600));
      server.settings = {'reading_mode': 'scroll'};
      final h = await pumpReader(tester, server: server, tempDir: env);
      await settle(tester);
      String width() => h
          .containerOf(tester)
          .read(settingsProvider)
          .value!
          .scrollWidth;
      expect(width(), 'full');
      await meta(tester, LogicalKeyboardKey.minus);
      expect(width(), 'medium');
      await meta(tester, LogicalKeyboardKey.minus);
      await meta(tester, LogicalKeyboardKey.minus);
      expect(width(), 'narrow');
      await meta(tester, LogicalKeyboardKey.equal);
      expect(width(), 'medium');
      await settle(tester);
      await disposeReader(tester);
    });

    testWidgets('iPad: they do nothing', (tester) async {
      isMac = false;
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      final before = zoom(tester).clone();
      await meta(tester, LogicalKeyboardKey.equal);
      expect(zoom(tester), before);
      await disposeReader(tester);
    });
  });

  group('the menu under a right click', () {
    testWidgets('bookmarks the page and never turns it', (tester) async {
      final h = await pumpReader(tester,
          server: server, tempDir: env, initialPage: 1);
      await settlePage(tester);
      await rightClick(tester, const Offset(750, 300));
      expect(find.text('Bookmark Page 2'), findsOneWidget);
      expect(find.byType(ReaderTopBar), findsNothing);
      await choose(tester, 'Bookmark Page 2');
      await settle(tester);
      expect(h.stateOf(tester).currentPage, 1);
      expect(h.notifierOf(tester).isBookmarked(1), isTrue);
      await rightClick(tester, const Offset(50, 300));
      await choose(tester, 'Remove Bookmark');
      expect(h.notifierOf(tester).isBookmarked(1), isFalse);
      expect(h.stateOf(tester).currentPage, 1);
      await disposeReader(tester);
    });

    testWidgets('two pages: it is about the page under the mouse',
        (tester) async {
      window(tester, const Size(800, 600));
      final h = await pumpReader(tester,
          server: server, tempDir: env, initialPage: 1, extraPrefs: double2);
      await settle(tester);
      await rightClick(tester, const Offset(600, 300));
      await choose(tester, 'Bookmark Page 3');
      expect(h.notifierOf(tester).isBookmarked(2), isTrue);
      await disposeReader(tester);
    });

    testWidgets('copies and saves the page under the mouse', (tester) async {
      const channel = MethodChannel('app.spinrack/reader');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      Object? answer = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isFullScreen') return false;
        calls.add(call);
        return answer;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final h = await pumpReader(tester,
          server: server, tempDir: env, initialPage: 1);
      await settlePage(tester);
      await rightClick(tester, const Offset(750, 300));
      await choose(tester, 'Copy Page');
      await settle(tester);
      expect(calls.single.method, 'copyPage');
      expect(find.text('Page copied.'), findsOneWidget);
      await rightClick(tester, const Offset(750, 300));
      await choose(tester, 'Save Page…');
      await settle(tester);
      expect(calls.last.method, 'savePage');
      final args = calls.last.arguments as Map;
      expect(args['name'], 'Test Comic page 2.png');
      expect((args['bytes'] as Uint8List).sublist(1, 4), 'PNG'.codeUnits);
      expect(find.text('Page saved.'), findsOneWidget);
      // Cancelled: nothing to say.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      answer = false;
      await rightClick(tester, const Offset(750, 300));
      await choose(tester, 'Save Page…');
      await settle(tester);
      expect(find.byType(SnackBar), findsNothing);
      expect(h.stateOf(tester).currentPage, 1);
      await disposeReader(tester);
    });

    testWidgets('Control-Return opens it, Escape closes only the menu',
        (tester) async {
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Bookmark Page 1'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Bookmark Page 1'), findsNothing);
      expect(find.byType(ReaderScreen), findsOneWidget);
      await disposeReader(tester);
    });

    testWidgets('iPad: no such menu', (tester) async {
      isMac = false;
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await rightClick(tester, const Offset(400, 300));
      expect(find.textContaining('Bookmark Page'), findsNothing);
      await disposeReader(tester);
    });
  });

  group('the bar\'s buttons', () {
    testWidgets('say their name under the mouse', (tester) async {
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      tester.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      for (final (label, name) in [
        ('Close', 'Close'),
        ('Bookmark', 'Bookmark'),
        ('More', 'More'),
      ]) {
        await mouse.moveTo(tester.getCenter(find.bySemanticsLabel(label)));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.text(name), findsOneWidget, reason: name);
      }
      await disposeReader(tester);
    });

    testWidgets('Tab reaches each and Return presses it', (tester) async {
      final h = await pumpReader(tester,
          server: server, tempDir: env, overRoute: true);
      await settlePage(tester);
      expect(find.byType(ReaderTopBar), findsNothing);
      Future<void> tab() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      /// Tabs until [label] has the keyboard.
      Future<void> to(String label) async {
        for (var i = 0; i < 12; i++) {
          final at = FocusManager.instance.primaryFocus!.context!;
          final button = find.bySemanticsLabel(label);
          if (button.evaluate().isNotEmpty &&
              find
                  .descendant(
                      of: button,
                      matching: find.byElementPredicate((e) => e == at),
                      matchRoot: true)
                  .evaluate()
                  .isNotEmpty) {
            return;
          }
          await tab();
        }
        fail('Tab never reached $label');
      }

      await tab(); // brings the bar
      expect(find.byType(ReaderTopBar), findsOneWidget);
      await to('Bookmark');
      // It stays while the keyboard is on it.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ReaderTopBar), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 400));
      expect(h.notifierOf(tester).isBookmarked(0), isTrue);
      await to('More');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Read on iPad…'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      await to('Close');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('below'), findsOneWidget);
      await disposeReader(tester);
    });
  });

  group('Continuous', () {
    setUp(() => server.settings = {'reading_mode': 'scroll'});

    /// The page across the top of the window, and how far down it that is.
    (int, double) top(WidgetTester tester) {
      final s = tester.state<ScrollReaderState>(find.byType(ScrollReader));
      final page = s.pageAt(1)!;
      final box = tester
          .widgetList<Image>(find.descendant(
              of: find.byType(ScrollReader), matching: find.byType(Image)))
          .map((i) => tester.getRect(find.byWidget(i)))
          .firstWhere((r) => r.top <= 1 && r.bottom > 1);
      return (page, -box.top / box.height);
    }

    testWidgets('each width, in the middle of the window, and kept',
        (tester) async {
      window(tester, const Size(1000, 600));
      final h = await pumpReader(tester,
          server: server, tempDir: env, extraPrefs: {'reader_scroll_width': 'medium'});
      await settle(tester);
      Rect page() => tester.getRect(find
          .descendant(of: find.byType(ScrollReader), matching: find.byType(Image))
          .first);
      expect(page().width, closeTo(700, 1));
      expect(page().center.dx, closeTo(500, 1));
      await openAa(tester);
      expect(find.text('PAGE WIDTH'), findsOneWidget);
      await tester.ensureVisible(find.text('Narrow'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Narrow'));
      await settle(tester);
      expect(page().width, closeTo(450, 1));
      expect(
          h.containerOf(tester).read(sharedPrefsProvider).getString('reader_scroll_width'),
          'narrow');
      await disposeReader(tester);
    });

    testWidgets('half the window, the same place on the same page',
        (tester) async {
      window(tester, const Size(1200, 600));
      await pumpReader(tester,
          server: server, tempDir: env, seriesIssues: issues, currentIssueIndex: 0);
      await settle(tester);
      final list = tester.state<ScrollReaderState>(find.byType(ScrollReader));
      list.jumpToPage(4);
      await settle(tester);
      await tester.sendEventToBinding(const PointerScrollEvent(
          position: Offset(600, 300), scrollDelta: Offset(0, 700)));
      await settle(tester);
      final (page, down) = top(tester);
      expect(page, 4);
      expect(down, greaterThan(.2));
      tester.view.physicalSize = const Size(600, 600);
      await settle(tester);
      expect(top(tester).$1, 4);
      expect(top(tester).$2, closeTo(down, .02));
      tester.view.physicalSize = const Size(1200, 600);
      await settle(tester);
      expect(top(tester).$1, 4);
      expect(top(tester).$2, closeTo(down, .02));
      await disposeReader(tester);
    });

    testWidgets('iPad: the whole width, and no choice', (tester) async {
      isMac = false;
      window(tester, const Size(1000, 700));
      await pumpReader(tester,
          server: server, tempDir: env, extraPrefs: {'reader_scroll_width': 'narrow'});
      await settle(tester);
      expect(
          tester
              .getRect(find
                  .descendant(
                      of: find.byType(ScrollReader), matching: find.byType(Image))
                  .first)
              .width,
          1000);
      await openAa(tester);
      expect(find.text('PAGE WIDTH'), findsNothing);
      await disposeReader(tester);
    });
  });

  group('Fit with two pages', () {
    Future<ReaderHarness> open(WidgetTester tester, String fit, {int page = 1}) async {
      window(tester, const Size(1200, 600));
      server.settings = {'page_fit': fit};
      final h = await pumpReader(tester,
          server: server, tempDir: env, initialPage: page, extraPrefs: double2);
      await settle(tester);
      return h;
    }

    testWidgets('Height shows both whole', (tester) async {
      final h = await open(tester, 'fitHeight');
      expect(zoom(tester).isIdentity(), isTrue);
      await arrow(tester);
      expect(h.stateOf(tester).currentPage, 3);
      await disposeReader(tester);
    });

    testWidgets('Width fills the window and steps down', (tester) async {
      final h = await open(tester, 'fitWidth');
      // Together 800 wide, in 1200.
      expect(scale(tester), closeTo(1.5, .01));
      expect(zoom(tester).entry(1, 3), closeTo(0, .5));
      await arrow(tester);
      expect(h.stateOf(tester).currentPage, 1);
      expect(zoom(tester).entry(1, 3), closeTo(-300, .5));
      await arrow(tester);
      expect(h.stateOf(tester).currentPage, 3);
      expect(shown(tester), {3, 4});
      expect(scale(tester), closeTo(1.5, .01));
      expect(zoom(tester).entry(1, 3), closeTo(0, .5));
      // Back to the bottom of the pair before.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester);
      expect(shown(tester), {1, 2});
      expect(zoom(tester).entry(1, 3), closeTo(-300, .5));
      await disposeReader(tester);
    });

    testWidgets('Original shows them at 100%, down one, then the other',
        (tester) async {
      final h = await open(tester, 'original');
      expect(scale(tester), closeTo(2.5, .01));
      final left = zoom(tester).entry(0, 3);
      var steps = 0;
      while (h.stateOf(tester).currentPage == 1 && steps < 20) {
        await arrow(tester);
        if (h.stateOf(tester).currentPage == 1) {
          expect(zoom(tester).entry(0, 3), lessThanOrEqualTo(left + .5));
        }
        steps++;
      }
      expect(steps, greaterThan(3));
      expect(h.stateOf(tester).currentPage, 3);
      await disposeReader(tester);
    });

    testWidgets('a new Fit applies at once', (tester) async {
      final h = await open(tester, 'fitHeight');
      final settings = h.containerOf(tester).read(settingsProvider).value!;
      h
          .containerOf(tester)
          .read(settingsProvider.notifier)
          .save(settings.copyWith(pageFit: 'fitWidth'))
          .ignore();
      await settle(tester);
      expect(scale(tester), closeTo(1.5, .01));
      await disposeReader(tester);
    });

    testWidgets('iPad: two pages stay whole', (tester) async {
      isMac = false;
      window(tester, const Size(1200, 700));
      server.settings = {'page_fit': 'fitWidth'};
      await pumpReader(tester,
          server: server, tempDir: env, initialPage: 1, extraPrefs: double2);
      await settle(tester);
      expect(find.byType(SpreadReader), findsOneWidget);
      expect(zoom(tester).isIdentity(), isTrue);
      await disposeReader(tester);
    });
  });

  group('shifted pairs', () {
    testWidgets('from the menu, for this comic, and kept', (tester) async {
      window(tester, const Size(1200, 600));
      final h = await pumpReader(tester,
          server: server, tempDir: env, initialPage: 3, extraPrefs: double2);
      await settle(tester);
      expect(shown(tester), {3, 4});
      await rightClick(tester, const Offset(500, 300));
      await choose(tester, 'Shift Pairs by One Page');
      await settle(tester);
      expect(shown(tester), {2, 3});
      expect(h.containerOf(tester).read(shiftedPairsProvider).keys, ['c1']);
      final kept = h.containerOf(tester).read(sharedPrefsProvider).getString('reader_shifted_pairs')!;
      await disposeReader(tester);

      await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 4,
          extraPrefs: {...double2, 'reader_shifted_pairs': kept});
      await settle(tester);
      expect(shown(tester), {4, 5});
      await openAa(tester);
      await tester.ensureVisible(find.text('Shift pairs by one page'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.descendant(
          of: find.ancestor(
              of: find.text('Shift pairs by one page'),
              matching: find.byType(SettingsToggleRow)),
          matching: find.byType(Switch)));
      await settle(tester);
      expect(shown(tester), {3, 4});
      await disposeReader(tester);
    });

    testWidgets('iPad: no such switch, and the pairs stay', (tester) async {
      isMac = false;
      window(tester, const Size(1200, 700));
      await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 3,
          extraPrefs: {...double2, 'reader_shifted_pairs': '{"c1":[1]}'});
      await settle(tester);
      expect(shown(tester), {3, 4});
      await openAa(tester);
      expect(find.text('Shift pairs by one page'), findsNothing);
      await disposeReader(tester);
    });
  });

  group('nothing for a device in the hand', () {
    for (final mac in [true, false]) {
      testWidgets(mac ? 'Mac: no brightness, moon or bedtime card' : 'iPad: all there',
          (tester) async {
        isMac = mac;
        await pumpReader(tester, server: server, tempDir: env, extraPrefs: {
          'bedtime_reminder_on': true,
          // From 4 AM to 4 AM: always.
          'bedtime_reminder_start_min': 4 * 60,
        });
        await settlePage(tester);
        await settle(tester);
        expect(find.byType(BedtimeCard), mac ? findsNothing : findsOneWidget);
        if (!mac) {
          tester.widget<BedtimeCard>(find.byType(BedtimeCard)).onDismiss();
          await tester.pump(const Duration(milliseconds: 500));
        }
        await openAa(tester);
        expect(find.byType(ReaderAaPanel), findsOneWidget);
        expect(find.text('BRIGHTNESS'), mac ? findsNothing : findsOneWidget);
        expect(
            tester.widget<ReaderTopBar>(find.byType(ReaderTopBar)).onSleepTimer,
            mac ? isNull : isNotNull);
        await disposeReader(tester);
      });
    }
  });

  group('Bubbles in Aa', () {
    testWidgets('only for a comic the server has balloons for', (tester) async {
      server.bubbles['c1'] = {
        1: {
          'v': 1,
          'w': 1000,
          'h': 1500,
          'bubbles': [
            {
              'r': [100, 100, 300, 150],
              'label': 1,
            },
          ],
        },
      };
      window(tester, const Size(900, 900));
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await openAa(tester);
      await settle(tester);
      expect(find.text('Bubbles'), findsOneWidget);
      await disposeReader(tester);
    });

    testWidgets('else not', (tester) async {
      window(tester, const Size(900, 900));
      await pumpReader(tester, server: server, tempDir: env);
      await settlePage(tester);
      await openAa(tester);
      await settle(tester);
      expect(find.text('Panels'), findsOneWidget);
      expect(find.text('Bubbles'), findsNothing);
      await disposeReader(tester);
    });
  });

  group('Clip a panel', () {
    for (final mac in [true, false]) {
      testWidgets(
          mac ? 'Mac: finds the panels itself, zoom off' : 'iPad: asks the server only',
          (tester) async {
        isMac = mac;
        const channel = MethodChannel('app.comic_reader/panels');
        final messenger = tester.binding.defaultBinaryMessenger;
        var asked = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          asked++;
          return Float32List.fromList([
            230.7, 101.2, 409.8, 202.4, .98, .98, //
            229.2, 318.5, 412.1, 191.2, .98, .98,
            229.2, 529.5, 412.9, 192.4, .98, .98,
          ]);
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await pumpReader(tester, server: server, tempDir: env, initialPage: 1);
        await settlePage(tester);
        await openMore(tester);
        await tester.tap(find.text('Clip a panel'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tapAt(const Offset(400, 300));
        await tester.pump(const Duration(milliseconds: 400));
        await settle(tester);
        expect(asked, mac ? 1 : 0);
        expect(find.textContaining('No panels'), mac ? findsNothing : findsOneWidget);
        await disposeReader(tester);
      });
    }
  });

  group('reading on an iPad', () {
    testWidgets('More shows the scan code and where the iPad starts',
        (tester) async {
      final mac = FakeMacServer(macStatus(
          state: 'running', urls: const ['http://192.168.1.4:18081']));
      final h = await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 2,
          extraOverrides: [macServerClientProvider.overrideWithValue(mac)]);
      await settlePage(tester);
      await openMore(tester);
      await tester.tap(find.text('Read on iPad…'));
      await settle(tester);
      expect(find.byType(ConnectDevice), findsOneWidget);
      expect(find.textContaining('it starts at the page you have open'),
          findsOneWidget);
      expect(h.stateOf(tester).currentPage, 2);
      await tester.ensureVisible(find.text('Close'));
      await choose(tester, 'Close');
      expect(find.byType(ConnectDevice), findsNothing);
      await disposeReader(tester);
    });

    testWidgets('with the server off it says so', (tester) async {
      final mac = FakeMacServer(macStatus(
          folders: const [_comics]));
      await pumpReader(tester,
          server: server,
          tempDir: env,
          extraOverrides: [macServerClientProvider.overrideWithValue(mac)]);
      await settlePage(tester);
      await openMore(tester);
      await tester.tap(find.text('Read on iPad…'));
      await settle(tester);
      expect(find.byType(ConnectDevice), findsOneWidget);
      expect(find.text('Start Server'), findsOneWidget);
      await tester.ensureVisible(find.text('Close'));
      await choose(tester, 'Close');
      expect(find.byType(ConnectDevice), findsNothing);
      await disposeReader(tester);
    });

    testWidgets('the end page has one line that opens Get SpinRack',
        (tester) async {
      await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 6,
          seriesIssues: issues,
          currentIssueIndex: 0);
      await settlePage(tester);
      await arrow(tester);
      expect(find.byType(EndCard), findsOneWidget);
      await tester.tap(find.text('Or read it on an iPad with SpinRack'));
      await settle(tester);
      expect(find.byType(GetSpinRack), findsOneWidget);
      await disposeReader(tester);
    });

    testWidgets('iPad: neither', (tester) async {
      isMac = false;
      await pumpReader(tester,
          server: server,
          tempDir: env,
          initialPage: 6,
          seriesIssues: issues,
          currentIssueIndex: 0);
      await settlePage(tester);
      await openMore(tester);
      expect(find.text('Read on iPad…'), findsNothing);
      await tester.tapAt(const Offset(400, 100));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tapAt(const Offset(700, 300));
      await tester.pump(const Duration(milliseconds: 260));
      await settle(tester);
      expect(find.textContaining('on an iPad with SpinRack'), findsNothing);
      await disposeReader(tester);
    });
  });

  group('a comic that won\'t open', () {
    Future<FakeMacServer> open(WidgetTester tester, MacServerStatusArgs s,
        {String id = 'empty'}) async {
      final mac = FakeMacServer(
          macStatus(state: s.state, problem: s.problem, folders: const [_comics]));
      await pumpReader(tester,
          server: server,
          tempDir: env,
          comicId: id,
          extraOverrides: [macServerClientProvider.overrideWithValue(mac)]);
      await settle(tester);
      return mac;
    }

    testWidgets('its drive is away, then comes back', (tester) async {
      server.infoProblem = {'code': 'drive_away', 'error': 'x', 'page_count': 0};
      await open(tester, (state: 'running', problem: null), id: 'c1');
      expect(find.textContaining("The drive this comic is on isn't connected"),
          findsOneWidget);
      server.infoProblem = const {};
      await tester.tap(find.text('Try Again'));
      await settle(tester);
      await settlePage(tester);
      expect(find.text('Try Again'), findsNothing);
      expect(pageImages, findsWidgets);
      await disposeReader(tester);
    });

    testWidgets("it isn't there: no word of an iPad or a connection",
        (tester) async {
      server.infoProblem = {'code': 'odd', 'error': 'x', 'page_count': 0};
      await open(tester, (state: 'running', problem: null), id: 'nope');
      expect(find.text('Try Again'), findsOneWidget);
      final words = [
        for (final w in tester.widgetList<RichText>(find.byType(RichText)))
          w.text.toPlainText()
      ].join(' | ');
      expect(words, isNot(matches(RegExp('iPad|connection|offline'))));
      await disposeReader(tester);
    });

    testWidgets('its file is empty', (tester) async {
      await open(tester, (state: 'running', problem: null));
      expect(find.text("There are no pages in this comic's file."), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
      await disposeReader(tester);
    });

    testWidgets('the server is stopped: start it, and the comic opens',
        (tester) async {
      server.infoProblem = {'page_count': 0};
      final mac = await open(tester, (state: 'stopped', problem: null), id: 'c1');
      expect(find.textContaining('The server is stopped'), findsOneWidget);
      await tester.tap(find.text('Start Server'));
      expect(mac.calls, ['start']);
      server.infoProblem = const {};
      mac.push(macStatus(state: 'running'));
      await settle(tester);
      await settlePage(tester);
      expect(find.textContaining('The server is stopped'), findsNothing);
      expect(pageImages, findsWidgets);
      await disposeReader(tester);
    });

    testWidgets('every folder is on a drive that is away', (tester) async {
      final mac = await open(tester, (state: 'stopped', problem: 'offline'));
      expect(find.textContaining("The drive your comics are on isn't connected"),
          findsOneWidget);
      await tester.tap(find.text('Try Again'));
      expect(mac.calls, ['retry']);
      await settle(tester);
      await disposeReader(tester);
    });

    testWidgets('iPad: as it was', (tester) async {
      isMac = false;
      server.infoProblem = {'code': 'drive_away', 'error': 'x', 'page_count': 0};
      await pumpReader(tester, server: server, tempDir: env);
      await settle(tester);
      expect(find.textContaining('to this Mac'), findsNothing);
      expect(find.text('Try Again'), findsNothing);
      await disposeReader(tester);
    });
  });
}

const _comics =
    MacFolder(path: '/Users/me/Comics', online: true, hasComics: true);

typedef MacServerStatusArgs = ({String state, String? problem});
