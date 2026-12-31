import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
import 'fake_comic_server.dart';
import 'harness.dart';

/// Pinching again and again on a phone: guided zoom is suggested, once for
/// each comic.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  setUp(() => isStore = newLook = true);
  tearDown(() => isStore = newLook = false);
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(12, portraitPage)
      ..settings = {'page_fit': 'fitScreen', 'zoom_mode': 'off'},
    (s) => server = s,
    () => server,
  );

  final hint = find.textContaining('Small lettering?');
  const started = {zoomStartedKey: true};

  Future<ReaderHarness> open(WidgetTester t,
      {Map<String, Object> prefs = started,
      Size size = const Size(390, 844),
      bool private = false}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final h = await pumpReader(t,
        server: server,
        tempDir: env,
        private: private,
        extraPrefs: {'reader_zone_peek': false, ...prefs},
        extraOverrides: [
          proStoreProvider.overrideWithValue(FakeProStore()),
          wallCoversProvider.overrideWith((_) async => const []),
        ]);
    await settleImages(t);
    return h;
  }

  Future<void> spread(WidgetTester t, double from, double to) async {
    final at = t.view.physicalSize.center(Offset.zero);
    final a = await t.startGesture(at - Offset(from, 0));
    final b = await t.startGesture(at + Offset(from, 0));
    for (var i = 1; i <= 6; i++) {
      final x = from + (to - from) * i / 6;
      await a.moveTo(at - Offset(x, 0));
      await b.moveTo(at + Offset(x, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await t.pump(const Duration(milliseconds: 400));
  }

  /// Zooms in and back out by hand.
  Future<void> pinch(WidgetTester t) async {
    await spread(t, 30, 110);
    await spread(t, 150, 15);
    await settleImages(t, rounds: 3);
  }

  Future<void> next(WidgetTester t, ReaderHarness h) async {
    final before = h.stateOf(t).currentPage;
    final s = t.view.physicalSize;
    await t.tapAt(Offset(s.width * 0.93, s.height / 2));
    await t.pump(const Duration(milliseconds: 500));
    await settleImages(t, rounds: 5);
    await t.pump(const Duration(seconds: 1)); // the page has come to rest
    expect(h.stateOf(t).currentPage, before + 1);
  }

  Future<void> pinchThrice(WidgetTester t, ReaderHarness h) async {
    for (var i = 0; i < 3; i++) {
      await pinch(t);
    }
    expect(hint, findsNothing, reason: 'not while the page is being read');
    await next(t, h);
  }

  testWidgets('after three, on the next page, and never again', (t) async {
    final h = await open(t);
    await pinch(t);
    await next(t, h);
    await pinch(t);
    await next(t, h);
    expect(hint, findsNothing);
    await pinch(t);
    await next(t, h);
    expect(hint, findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    await t.pump(const Duration(seconds: 1));
    expect(hint, findsNothing, reason: 'it goes by itself');
    await pinchThrice(t, h);
    expect(hint, findsNothing);
    await disposeReader(t);
  });

  testWidgets('Turn on turns guided zoom on', (t) async {
    final h = await open(t);
    await pinchThrice(t, h);
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Turn on'));
    await settleImages(t);
    expect(h.containerOf(t).read(settingsProvider).value!.zoomMode, 'panels');
    await disposeReader(t);
  });

  for (final (why, prefs, size, private) in [
    ('told in an earlier opening',
        {...started, 'zoom_hint_comics': ['c1']}, const Size(390, 844), false),
    ('the free issues are used up',
        {zoomTrialKey: ['a', 'b', 'd']}, const Size(390, 844), false),
    ('an iPad', started, const Size(820, 1180), false),
    ('private reading', started, const Size(390, 844), true),
  ]) {
    testWidgets('nothing: $why', (t) async {
      final h = await open(t, prefs: prefs, size: size, private: private);
      await pinchThrice(t, h);
      expect(hint, findsNothing);
      await disposeReader(t);
    });
  }
}
