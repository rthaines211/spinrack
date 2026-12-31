import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:comic_reader_app/widgets/spread_reader.dart';

import '../providers/pro_provider_test.dart' show FakeProStore, purchase;
import 'fake_comic_server.dart';
import 'harness.dart';

/// A free user gets guided zoom in three issues: the first one opened, with
/// zoom turned on for them, then the next ones it is on in.
/// In both looks: the App Store app has look D since 1.2.
void main() {
  for (final look in [false, true]) {
    group(look ? 'look D:' : 'old look:', () {
      setUp(() => newLook = look);
      tearDown(() => newLook = false);
      _tests();
    });
  }
}

/// No covers to read from the device for the Pro page's wall.
List<dynamic> get _overrides => [
  proStoreProvider.overrideWithValue(FakeProStore()),
  wallCoversProvider.overrideWith((_) async => const []),
];

void _tests() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(4, portraitPage)
      ..settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'},
    (s) => server = s,
    () => server,
  );
  setUp(() => isStore = true);
  tearDown(() => isStore = false);

  String zoomOf(WidgetTester tester, ReaderHarness h) =>
      h.containerOf(tester).read(settingsProvider).value!.zoomMode;

  const over = ['a', 'b', 'd']; // three other issues: the trial is over

  /// The free issues used up so far.
  Future<List<String>?> used() async =>
      (await SharedPreferences.getInstance()).getStringList(zoomTrialKey);

  /// An iPad held upright or [sideways], with the App Store look's fonts.
  void iPad(WidgetTester t, {bool sideways = false}) {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize =
        sideways ? const Size(1180, 820) : const Size(820, 1180);
    addTearDown(t.view.reset);
  }

  Future<void> next(WidgetTester t) async {
    final size = t.view.physicalSize / t.view.devicePixelRatio;
    await t.tapAt(Offset(size.width * 0.9, size.height * 0.5));
    await t.pump(const Duration(milliseconds: 500));
    await settleImages(t, rounds: 5);
  }

  testWidgets('zoom stays on in a trial issue (kept from 1.0.6)', (tester) async {
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraPrefs: {'zoom_trial_comic': 'c1'},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'panels');
    await disposeReader(tester);
  });

  testWidgets('first issue opened starts the trial with zoom on', (tester) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'off'};
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'panels');
    expect(await used(), isNull);
    expect(find.textContaining('free for this issue (1 of 3)'), findsOneWidget);
    await disposeReader(tester);
  });

  testWidgets('zoom still on: the next issue is free too, and says so', (tester) async {
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraPrefs: {'zoom_trial_comic': 'another'},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'panels');
    expect(await used(), isNull); // 1.0.6's pref still says "another"
    expect(find.textContaining('free for this issue (2 of 3)'), findsOneWidget);
    expect(find.byType(ProSheet), findsNothing);
    await disposeReader(tester);
  });

  testWidgets('turned off in an earlier free issue: stays off', (tester) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'off'};
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraPrefs: {'zoom_trial_comics': ['a']},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'off');
    expect(find.byType(ProSheet), findsNothing);
    await disposeReader(tester);
  });

  testWidgets('trial used: zoom stays off, nothing shown', (tester) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'off'};
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraPrefs: {'zoom_trial_comics': over},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'off');
    expect(find.byType(ProSheet), findsNothing);
    await disposeReader(tester);
  });

  testWidgets('trial ends: zoom off, and the paywall shows once', (tester) async {
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraPrefs: {'zoom_trial_comics': over},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'off');
    expect(find.byType(ProSheet), findsOneWidget);
    expect(find.textContaining('free for 3 issues'), findsOneWidget);
    await disposeReader(tester);
  });

  testWidgets('trial ended before: only a note', (tester) async {
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraPrefs: {'zoom_trial_comics': over, 'zoom_trial_offer_shown': true},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'off');
    expect(find.byType(ProSheet), findsNothing);
    expect(find.textContaining('free for 3 issues'), findsOneWidget);
    await disposeReader(tester);
  });

  testWidgets('Pro keeps zoom everywhere', (tester) async {
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        extraPrefs: {'zoom_trial_comics': over, 'pro_unlocked': true},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'panels');
    await disposeReader(tester);
  });

  Future<ReaderHarness> open(WidgetTester t,
          {Map<String, Object> prefs = const {}, FakeProStore? store}) =>
      pumpReader(t,
          server: server,
          tempDir: env,
          extraPrefs: {'reader_zone_peek': false, ...prefs},
          extraOverrides: [
            proStoreProvider.overrideWithValue(store ?? FakeProStore()),
            wallCoversProvider.overrideWith((_) async => const []),
          ]);

  testWidgets('a peek is free; the fifth page turned uses up an issue', (t) async {
    server.comics['c1'] = List.filled(9, portraitPage);
    final h = await open(t);
    await settleImages(t);
    for (var turned = 1; turned < zoomTrialTurns; turned++) {
      await next(t);
      expect(h.stateOf(t).currentPage, turned);
      expect(await used(), isNull);
    }
    await next(t);
    expect(h.stateOf(t).currentPage, zoomTrialTurns);
    expect(await used(), ['c1']);
    expect(zoomOf(t, h), 'panels');
    await disposeReader(t);
  });

  testWidgets('pages turned with zoom off use up nothing', (t) async {
    server
      ..comics['c1'] = List.filled(9, portraitPage)
      ..settings = {'page_fit': 'fitHeight', 'zoom_mode': 'off'};
    final h = await open(t, prefs: {zoomStartedKey: true});
    await settleImages(t);
    for (var i = 0; i < 6; i++) {
      await next(t);
    }
    expect(h.stateOf(t).currentPage, 6);
    expect(await used(), isNull);
    expect(zoomOf(t, h), 'off');
    await disposeReader(t);
  });

  for (final trial in [<String>[], over]) {
    final what = trial.isEmpty ? 'uses up nothing' : 'offers nothing';
    testWidgets('scroll mode $what, and leaves zoom as it is', (t) async {
      server
        ..comics['c1'] = List.filled(9, portraitPage)
        ..settings = {'zoom_mode': 'panels', 'reading_mode': 'scroll'};
      final h = await open(t, prefs: {zoomTrialKey: trial});
      await settleImages(t);
      for (var i = 0; i < 8; i++) {
        await t.drag(find.byType(ScrollReader), const Offset(0, -900));
        await settleImages(t, rounds: 3);
      }
      expect(h.stateOf(t).currentPage, greaterThanOrEqualTo(zoomTrialTurns));
      expect(await used(), trial);
      expect(zoomOf(t, h), 'panels');
      expect(find.byType(ProSheet), findsNothing);
      expect(find.textContaining('Guided zoom'), findsNothing);
      await disposeReader(t);
    });

    testWidgets('two pages side by side $what, until upright', (t) async {
      iPad(t, sideways: true);
      server.comics['c1'] = List.filled(16, portraitPage);
      final h = await open(t,
          prefs: {zoomTrialKey: trial, 'reader_page_layout': 'double'});
      await settleImages(t);
      expect(find.byType(SpreadReader), findsOneWidget);
      for (var i = 0; i < 6; i++) {
        await next(t);
      }
      expect(h.stateOf(t).currentPage, greaterThan(zoomTrialTurns));
      expect(await used(), trial);
      expect(zoomOf(t, h), 'panels');
      expect(find.byType(ProSheet), findsNothing);

      iPad(t);
      await t.pump();
      await settleImages(t);
      expect(zoomOf(t, h), trial.isEmpty ? 'panels' : 'off');
      expect(find.byType(ProSheet), trial.isEmpty ? findsNothing : findsOneWidget);
      await disposeReader(t);
    });
  }

  testWidgets('scroll mode does not start the trial; single pages do', (t) async {
    server.settings = {'zoom_mode': 'off', 'reading_mode': 'scroll'};
    final h = await open(t);
    await settleImages(t);
    expect(zoomOf(t, h), 'off');
    final c = h.containerOf(t);
    unawaited(c.read(settingsProvider.notifier)
        .save(c.read(settingsProvider).value!.copyWith(readingMode: 'page')));
    await settleImages(t);
    expect(zoomOf(t, h), 'panels');
    await disposeReader(t);
  });

  testWidgets('bought from the zoom offer: zoom is back on', (t) async {
    final store = FakeProStore();
    final h = await open(t, prefs: {zoomTrialKey: over}, store: store);
    await settleImages(t);
    expect(zoomOf(t, h), 'off');
    expect(find.byType(ProSheet), findsOneWidget);
    store.controller.add([purchase(PurchaseStatus.purchased)]);
    await settleImages(t);
    await t.pump(const Duration(seconds: 1));
    await settleImages(t);
    expect(find.byType(ProSheet), findsNothing);
    expect(zoomOf(t, h), 'panels');
    await disposeReader(t);
  });

  testWidgets('bought later, elsewhere: the next comic has zoom on', (t) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'off'};
    final h = await open(t, prefs: {
      zoomTrialKey: over,
      zoomToRestoreKey: 'panels',
      'pro_unlocked': true,
    });
    await settleImages(t);
    expect(zoomOf(t, h), 'panels');
    expect((await SharedPreferences.getInstance()).getString(zoomToRestoreKey), isNull);
    await disposeReader(t);
  });

  testWidgets('turned off by hand: buying leaves it off', (t) async {
    server.settings = {'page_fit': 'fitHeight', 'zoom_mode': 'off'};
    final store = FakeProStore();
    final h = await open(t, prefs: {zoomTrialKey: over}, store: store);
    await settleImages(t);
    store.controller.add([purchase(PurchaseStatus.purchased)]);
    await settleImages(t);
    expect(zoomOf(t, h), 'off');
    await disposeReader(t);
  });

  testWidgets("bought from the one-hand menu's Panels: zoom turns on", (t) async {
    server.settings = {
      'page_fit': 'fitHeight', 'zoom_mode': 'off', 'tap_zone_layout': 'thumb'};
    final store = FakeProStore();
    final h = await open(t, prefs: {zoomTrialKey: over}, store: store);
    await settleImages(t);
    final g = await t.startGesture(const Offset(740, 300));
    await t.pump(const Duration(milliseconds: 600));
    await g.up();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byKey(const Key('oneHand.panels')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(ProSheet), findsOneWidget);
    store.controller.add([purchase(PurchaseStatus.purchased)]);
    await settleImages(t);
    await t.pump(const Duration(seconds: 1));
    await settleImages(t);
    expect(find.byType(ProSheet), findsNothing);
    expect(zoomOf(t, h), 'panels');
    await disposeReader(t);
  });
}
