import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/shop_colors.dart';
import 'package:comic_reader_app/config/shop_theme.dart';
import 'package:comic_reader_app/models/seen_device.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/providers/scheme_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/mac_first_run_screen.dart';
import 'package:comic_reader_app/screens/mac_server_screen.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_sample.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/drawn_steps.dart';
import 'package:comic_reader_app/widgets/get_spinrack.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_comicvine.dart';
import 'mac_first_run_fakes.dart';

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'mac');
  List<SeenDevice> devices = [];
  @override
  Future<List<SeenDevice>> fetchSeenDevices() async => devices;
  @override
  Future<Never> requestJson(String method, String path,
          {Object? body, Duration timeout = Duration.zero}) async =>
      throw ApiException(404, 'no');
}

const _comics = MacFolder(path: '/Users/me/Comics', online: true, hasComics: true);
const _lan = 'http://192.168.1.20:18081';
const _key = '0123456789abcdef0123456789abcdef01234567';

List<Series> _library(int n) => [
      for (var i = 0; i < n; i++)
        Series.fromJson({
          'id': '$i',
          'name': 'Series $i',
          'cover_url': '',
          'issue_count': 3,
          'created_at': '2026-01-01T00:00:00Z',
        })
    ];

/// The whole of setup, from an empty Mac to a connected iPad.
void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);
  late _Api api;
  late FakeComicVine vine;
  setUp(() {
    api = _Api();
    vine = FakeComicVine();
  });

  /// The window as app.dart has it: setup, then the Server page.
  Future<(FakeMacServer, ProviderContainer)> pump(WidgetTester t,
      {MacServerStatus? status,
      Map<String, Object> saved = const {},
      Size size = const Size(1280, 800),
      double text = 1,
      int series = 0}) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    final mac = FakeMacServer(status ?? macStatus());
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        macServerClientProvider.overrideWithValue(mac),
        vine.override,
        apiClientProvider.overrideWithValue(api),
        macSampleProvider.overrideWithValue(() async => '/data/Sample Comic'),
        libraryProvider.overrideWith((ref) => Stream.value(_library(series))),
        allSeriesProvider.overrideWithValue(_library(series)),
        syncEngineProvider.overrideWithValue(null),
        coversDirProvider.overrideWithValue(null),
        continueProvider.overrideWith((ref) => Stream.value(null)),
        newIssuesProvider.overrideWith((ref) => Stream.value(const {})),
        reviewCountProvider.overrideWithValue(0),
        libraryFeaturesProvider.overrideWithValue(true),
        issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
        activeSourceProvider.overrideWithValue(const ServerSource(
          id: 'mac',
          name: 'This Mac',
          type: SourceType.custom,
          baseUrl: 'http://127.0.0.1:18081',
          authType: AuthType.basic,
        )),
      ],
      child: Consumer(builder: (_, ref, _) {
        final s = ref.watch(appSchemesProvider);
        return MaterialApp(
          theme: AppTheme.themeData(s.light),
          darkTheme: AppTheme.themeData(s.dark),
          themeMode: s.mode,
          builder: (context, child) => Theme(
              data: lcsTheme(Theme.of(context), ShopColors.watch(ref, context)),
              child: child!),
          home: switch (ref.watch(macFirstRunProvider)) {
            null => const Scaffold(),
            true => const MacFirstRunScreen(),
            false => const MacServerScreen(),
          },
        );
      }),
    ));
    await t.pump();
    await t.pump();
    await t.pump();
    return (mac, ProviderScope.containerOf(t.element(find.byType(MaterialApp))));
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text));
    await t.pump();
    await t.tap(find.text(text));
    await t.pump();
    await t.pump();
  }

  Future<void> push(WidgetTester t, FakeMacServer mac, MacServerStatus s) async {
    mac.push(s);
    await t.pump();
    await t.pump();
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
  }

  testWidgets('from an empty Mac to a connected iPad', (t) async {
    final (mac, c) = await pump(t, series: 8);
    // What it does, for whom and what it costs.
    for (final word in ['this Mac', 'iPad', 'free']) {
      expect(find.textContaining(word), findsWidgets);
    }
    expect(find.textContaining('Step'), findsNothing);
    await tap(t, 'Get Started');

    expect(find.text('Step 1 of 4'), findsOneWidget);
    expect(find.text(folderPromise), findsOneWidget);
    mac.nextFolder = _comics;
    await tap(t, 'Add Folder…');
    await tap(t, 'Continue');

    expect(find.text('Step 2 of 4'), findsOneWidget);
    await push(t, mac, macStatus(state: 'scanning', folders: [_comics], scanned: 2, total: 8));
    expect(find.text('Looking for your comics'), findsOneWidget);
    expect(find.text('Found 2 of about 8 series.'), findsOneWidget);
    await push(t, mac,
        macStatus(state: 'running', folders: [_comics], urls: [_lan], scanned: 8, total: 8));
    expect(find.text('Your comics are in'), findsOneWidget);
    expect(find.text('LCS found 8 series.'), findsOneWidget);
    await tap(t, 'Continue');

    expect(find.text('Step 3 of 4'), findsOneWidget);
    await tap(t, 'Yes, connect it');
    expect(find.byType(ScanSteps), findsOneWidget);
    await tap(t, 'Show Code');
    expect(find.bySemanticsLabel('QR code to connect a device'), findsOneWidget);
    api.devices = [SeenDevice(id: 'a', name: 'iPad', lastSeen: DateTime.now())];
    await t.pump(ConnectDevice.askEvery);
    await t.pump();
    expect(find.text('Connected'), findsOneWidget);
    await tap(t, 'Continue');

    expect(find.text('Step 4 of 4'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Your API key: $_key ');
    await t.pump();
    await tap(t, 'Save');
    await t.pumpAndSettle();
    expect(mac.keys, [_key]);
    expect(find.text("You're ready"), findsOneWidget);
    expect(find.textContaining('Step'), findsNothing);
    await tap(t, 'Start Reading');
    expect(c.read(macFirstRunProvider), isFalse);
    expect(find.byType(MacServerScreen), findsOneWidget);
    expect(find.bySemanticsLabel('Server running'), findsOneWidget);
    expect(find.text('iPad  Connected just now'), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('by keyboard alone, with Return', (t) async {
    final (mac, _) = await pump(t,
        status: macStatus(state: 'running', folders: [_comics], urls: [_lan], scanned: 3, total: 3),
        saved: {macFirstRunStepPref: 'welcome'},
        series: 3);
    Future<void> enter() async {
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
    }

    for (final title in [
      'Choose your comics folders', 'Your comics are in', 'Read on your iPad or iPhone', //
      'Who made your comics?',
    ]) {
      await enter();
      expect(find.text(title), findsOneWidget);
    }
    // The field has the keyboard, for ⌘V at once; Return saves.
    t.testTextInput.updateEditingValue(const TextEditingValue(text: 'x $_key'));
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(mac.keys, [_key]);
    expect(find.text("You're ready"), findsOneWidget);

    // A button with the keyboard keeps its Return: Tab reaches Back first.
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    await enter();
    expect(find.text('Who made your comics?'), findsOneWidget);
    // Held down, it doesn't run on; nor while a page can't go on.
    await close(t);
  });

  testWidgets('Return waits for a folder, and leaves boxes alone', (t) async {
    final (mac, _) = await pump(t, saved: {macFirstRunStepPref: 'folders'});
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(find.text('Choose your comics folders'), findsOneWidget);
    mac.nextFolder = _comics;
    await tap(t, 'Add Folder…');
    await tap(t, 'Show Me How');
    await t.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.text('Choose your comics folders'), findsOneWidget);
    await close(t);
  });

  testWidgets('Back loses nothing', (t) async {
    final (_, c) = await pump(t,
        status: macStatus(state: 'running', folders: [_comics], urls: [_lan], scanned: 3, total: 3),
        saved: {macFirstRunStepPref: 'ipad'},
        series: 3);
    await tap(t, 'Yes, connect it');
    await tap(t, 'Continue');
    await t.enterText(find.byType(TextField), 'half a key');
    await t.tap(find.text('Start LCS when I log in'));
    await t.pump();
    await tap(t, 'Back');
    expect(find.text('Connect your iPad or iPhone'), findsOneWidget); // the answer stands
    await tap(t, 'Back'); // to the question
    expect(find.text('Yes, connect it'), findsOneWidget);
    await tap(t, 'Back');
    expect(find.text('Your comics are in'), findsOneWidget);
    await tap(t, 'Back');
    expect(find.text('/Users/me/Comics'), findsOneWidget);
    await tap(t, 'Back');
    expect(find.text('Get Started'), findsOneWidget);
    expect(find.text('Back'), findsNothing);
    await tap(t, 'Get Started');
    for (var i = 0; i < 3; i++) {
      await tap(t, 'Continue');
    }
    expect(find.text('half a key'), findsOneWidget);
    expect(t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);
    await tap(t, 'Skip');
    await t.pumpAndSettle();
    await tap(t, 'Back');
    expect(find.text('half a key'), findsOneWidget);
    // It was done all the same.
    expect(c.read(sharedPrefsProvider).getBool(macFirstRunDonePref), isTrue);
    await close(t);
  });

  testWidgets('one click adds the sample and goes on', (t) async {
    final (mac, _) = await pump(t, saved: {macFirstRunStepPref: 'folders'});
    expect(find.textContaining('David Revoy, CC BY 4.0'), findsOneWidget);
    await tap(t, 'Add a Sample Comic');
    expect(mac.calls, ['add /data/Sample Comic']);
    expect(find.text('Step 2 of 4'), findsOneWidget);
    // Back and again: it's there, so no second one and no box about it.
    await tap(t, 'Back');
    await tap(t, 'Add a Sample Comic');
    expect(mac.calls, hasLength(1));
    expect(find.text('Step 2 of 4'), findsOneWidget);
    await close(t);
  });

  for (final done in [false, true]) {
    testWidgets('dropped on ${done ? 'the Server page' : 'setup'}: folders are '
        'added, files get an answer', (t) async {
      final (mac, _) = await pump(t,
          saved: done ? {macFirstRunDonePref: true} : {macFirstRunStepPref: 'folders'},
          status: macStatus(state: 'running', folders: [_comics]));
      expect(mac.takesDrops, isTrue);
      Future<void> drag(MacDrag d) async {
        mac.dragging.add(d);
        await t.pump();
        await t.pump();
      }

      await drag((over: true, folders: const [], files: const []));
      expect(find.text('Drop your comics folder here'), findsOneWidget);
      await drag((over: false, folders: const ['/New/A', '/New/B'], files: const []));
      expect(find.text('Drop your comics folder here'), findsNothing);
      expect(mac.calls, ['add /New/A, /New/B']);

      await drag((over: false, folders: const [], files: const ['/New/Saga 001.cbz']));
      await t.pumpAndSettle();
      expect(find.text("That's a file, not a folder"), findsOneWidget);
      expect(find.textContaining('Drop the folder “Saga 001.cbz” is in.'), findsOneWidget);
      // Nothing is taken under a box.
      expect(mac.takesDrops, isFalse);
      await drag((over: false, folders: const ['/New/C'], files: const []));
      expect(mac.calls, hasLength(1));
      await tap(t, 'OK');
      await t.pumpAndSettle();
      expect(mac.takesDrops, isTrue);
      await t.pumpWidget(const SizedBox());
      expect(mac.takesDrops, isFalse);
      await close(t);
    });
  }

  testWidgets('a NAS: three steps, Finder, then the folder', (t) async {
    final (mac, _) = await pump(t, saved: {macFirstRunStepPref: 'folders'});
    await tap(t, 'Show Me How');
    await t.pumpAndSettle();
    expect(find.byType(DrawnSteps), findsOneWidget);
    await tap(t, 'Open Network');
    expect(mac.calls, ['network']);
    expect(find.textContaining('Connect to Server'), findsOneWidget);
    // A macOS without that window.
    mac.network = false;
    await tap(t, 'Open Network');
    expect(find.textContaining('choose Go, then Network'), findsOneWidget);
    mac.nextFolder = const MacFolder(path: '/Volumes/nas/Comics', online: true, hasComics: true);
    await t.tap(find.text('Add Folder…').last);
    await t.pumpAndSettle();
    expect(find.byType(DrawnSteps), findsNothing);
    expect(find.text('/Volumes/nas/Comics'), findsOneWidget);
    await close(t);
  });

  testWidgets('scanning, done and stopped each say so, with a count and a time',
      (t) async {
    final (mac, _) = await pump(t,
        status: macStatus(state: 'scanning', folders: [_comics], total: 900),
        saved: {macFirstRunStepPref: 'scan'});
    await t.pump(const Duration(milliseconds: 3100));
    await push(t, mac, macStatus(state: 'scanning', folders: [_comics], scanned: 9, total: 900));
    expect(find.textContaining('Found 9 of about 900 series. About 5 minutes left.'), findsOneWidget);
    expect(find.text('You can go on. LCS keeps looking.'), findsOneWidget);
    // Not each count is read out.
    expect(find.bySemanticsLabel(RegExp('^Found 9 of')), findsNothing);
    await push(t, mac, macStatus(folders: [_comics], scanned: 9));
    expect(find.text("The server isn't running"), findsOneWidget);
    expect(find.textContaining('LCS found 9 series so far.'), findsOneWidget);
    await push(t, mac, macStatus(state: 'running', folders: [_comics], scanned: 900, total: 900));
    expect(find.text('LCS found 900 series.'), findsOneWidget);
    expect(find.textContaining('left'), findsNothing);
    await close(t);
  });

  testWidgets('a SpinRack that is too old gets the App Store code', (t) async {
    await pump(t,
        status: macStatus(state: 'running', folders: [_comics], urls: [_lan], scanned: 3),
        saved: {macFirstRunStepPref: 'ipad'});
    await tap(t, 'Yes, connect it');
    expect(find.textContaining('older than 1.2'), findsOneWidget);
    await tap(t, 'Update SpinRack');
    expect(find.text('Update SpinRack on your device'), findsOneWidget);
    expect(find.text(spinRackReasons.first.$2), findsNothing);
    expect(find.bySemanticsLabel('QR code for SpinRack in the App Store'), findsOneWidget);
    await tap(t, 'Back to My Code');
    expect(find.byType(ScanSteps), findsOneWidget);
    await close(t);
  });

  testWidgets('Run Setup Again keeps the folders and the key', (t) async {
    final (mac, c) = await pump(t,
        saved: {macFirstRunDonePref: true},
        status: macStatus(state: 'running', folders: [_comics], urls: [_lan], scanned: 3),
        series: 3);
    mac.keys.add(_key);
    c.invalidate(macHasKeyProvider);
    Navigator.of(t.element(find.byType(MacServerScreen))).push(macSettingsRoute());
    await t.pumpAndSettle();
    await tap(t, 'Run Setup Again');
    await t.pumpAndSettle();
    expect(find.text('Step 1 of 4'), findsOneWidget);
    expect(find.text('/Users/me/Comics'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tap(t, 'Continue');
    }
    await t.pump();
    expect(find.textContaining('LCS has your code'), findsOneWidget);
    // As it is now, not ticked as the first time.
    expect(t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isFalse);
    // Quitting in the middle doesn't bring it back.
    expect(c.read(sharedPrefsProvider).getBool(macFirstRunDonePref), isTrue);
    await tap(t, 'Continue');
    await t.pumpAndSettle();
    await tap(t, 'Start Reading');
    expect(find.byType(MacServerScreen), findsOneWidget);
    expect(mac.keys, [_key]);
    expect(mac.removed, isEmpty);
    await close(t);
  });

  testWidgets('every step has a heading, its number and a line that is read out',
      (t) async {
    final handle = t.ensureSemantics();
    for (final step in MacFirstRunStep.values) {
      final said = <String>[];
      t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
          SystemChannels.accessibility, (m) async {
        final map = m as Map;
        if (map['type'] == 'announce') said.add(map['data']['message'] as String);
        return null;
      });
      await pump(t,
          status: macStatus(state: 'running', folders: [_comics], urls: [_lan], scanned: 3),
          saved: {macFirstRunStepPref: step.name},
          series: 3);
      bool has(bool Function(dynamic) test) => find
          .semantics
          .byPredicate((n) => test(n.flagsCollection))
          .evaluate()
          .isNotEmpty;
      expect(has((f) => f.isHeader as bool), isTrue, reason: step.name);
      expect(has((f) => f.isLiveRegion as bool), isTrue, reason: step.name);
      final n = step.index;
      if (n >= 1 && n <= 4) {
        expect(find.bySemanticsLabel('Step $n of 4'), findsOneWidget);
        expect(said.single, startsWith('Step $n of 4. '));
      }
      await close(t);
    }
    t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
        SystemChannels.accessibility, null);
    handle.dispose();
  });

  const long = 'Every comic I have scanned, bought or been given since 1987, sorted by publisher';
  for (final theme in ['sepiaPaper', 'oledBlack']) {
    for (final (name, size, text) in [
      ('the smallest window', const Size(960, 640), 1.0),
      ('a large window', const Size(1728, 1080), 1.0),
      ('large text in the smallest window', const Size(960, 640), 1.5),
    ]) {
      testWidgets('$theme, $name: every step fits, with long names', (t) async {
        for (final step in MacFirstRunStep.values) {
          await pump(t,
              size: size,
              text: text,
              series: 9,
              status: macStatus(state: 'running', urls: [_lan], scanned: 9, folders: const [
                MacFolder(path: '/Volumes/$long/$long', online: true, hasComics: true, writable: false),
                MacFolder(path: '/Users/me/$long', online: true, hasComics: false),
                MacFolder(path: '/Volumes/Away/$long', online: false),
              ]),
              saved: {macFirstRunStepPref: step.name, 'theme_scheme': theme});
          await t.pump(const Duration(seconds: 1));
          expect(t.takeException(), isNull, reason: step.name);
          final main = find.byType(FilledButton);
          expect(main.hitTestable(), findsOneWidget, reason: step.name);
          expect(find.byType(ShopHeading).hitTestable(), findsWidgets);
          if (step == MacFirstRunStep.ipad) {
            for (final answer in ['Not yet', 'I Have It Now']) {
              await tap(t, answer);
              expect(t.takeException(), isNull, reason: answer);
            }
            if (text == 1) {
              // The three steps are in sight whole.
              expect(t.getBottomLeft(find.byType(ScanSteps)).dy,
                  lessThan(t.getTopLeft(main).dy));
            }
          }
          await close(t);
        }
      });
    }
  }
}
