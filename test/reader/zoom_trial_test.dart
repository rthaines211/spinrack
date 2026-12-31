import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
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

  const used = ['a', 'b', 'd']; // three other issues: the trial is over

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
    expect((await SharedPreferences.getInstance()).getStringList(zoomTrialKey), ['c1']);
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
    expect((await SharedPreferences.getInstance()).getStringList(zoomTrialKey),
        ['another', 'c1']);
    expect(find.textContaining('free for this issue (2 of 3)'), findsOneWidget);
    expect(find.byType(ProSheet), findsNothing);
    await disposeReader(tester);
  });

  for (final (before, asked) in [(['a'], 0), (['a', 'b'], 1)]) {
    testWidgets('free issue ${before.length + 1} of 3: price asked for $asked times',
        (tester) async {
      final store = FakeProStore();
      await pumpReader(tester,
          server: server,
          tempDir: env,
          extraPrefs: {'zoom_trial_comics': before},
          extraOverrides: [
            proStoreProvider.overrideWithValue(store),
            wallCoversProvider.overrideWith((_) async => const []),
          ]);
      await settleImages(tester);
      expect(store.asked, asked);
      expect(find.byType(ProSheet), findsNothing);
      await disposeReader(tester);
    });
  }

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
        extraPrefs: {'zoom_trial_comics': used},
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
        extraPrefs: {'zoom_trial_comics': used},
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
        extraPrefs: {'zoom_trial_comics': used, 'zoom_trial_offer_shown': true},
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
        extraPrefs: {'zoom_trial_comics': used, 'pro_unlocked': true},
        extraOverrides: _overrides);
    await settleImages(tester);
    expect(zoomOf(tester, h), 'panels');
    await disposeReader(tester);
  });
}
