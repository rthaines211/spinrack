import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/app.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/new_look_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/rate_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scheme_provider.dart';
import 'package:comic_reader_app/screens/more_screen.dart';
import 'package:comic_reader_app/screens/onboarding_screen.dart';
import 'package:comic_reader_app/screens/servers_screen.dart';
import 'package:comic_reader_app/screens/settings_screen.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/import_sheet.dart';
import 'package:comic_reader_app/widgets/look_nav.dart';
import 'package:comic_reader_app/widgets/look_setup.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers/pro_provider_test.dart' show FakeProStore;

/// The App Store app as it ships since 1.2: look D, for everyone, with the
/// store's own rules. (`flutter_test_config.dart` turns both off.)

const _phone = Size(440, 956), _pad = Size(1032, 1376);

const _server = ServerSource(
    id: 'one',
    name: 'My Server',
    // An LCS server: what the personal build unlocks its own features on.
    type: SourceType.custom,
    baseUrl: 'https://one.example',
    authType: AuthType.none,
    isDefault: true);

/// What only the personal build has.
const _personalOnly = [
  'Creators', 'Review', 'Arcs', 'Story arcs', 'Remote', 'API key', //
  'Testing', 'Label pages', 'Connection logs', 'Claude', 'Old look',
];

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

Future<ProviderContainer> _pump(WidgetTester t, Widget home,
    {Size size = _phone,
    List<ServerSource> sources = const [_server],
    Map<String, Object> prefs = const {},
    Future<void> Function()? onReview}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({
    'server_sources': jsonEncode([for (final s in sources) s.toJson()]),
    'active_source_id': sources.first.id,
    ...prefs,
  });
  final saved = await SharedPreferences.getInstance();
  final db = MirrorDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(saved),
    mirrorDbProvider.overrideWithValue(db),
    connectivityProvider.overrideWith(_Online.new),
    proStoreProvider.overrideWithValue(FakeProStore()),
    docsDirProvider.overrideWith((_) async => Directory.systemTemp.path),
    wallCoversProvider.overrideWith((_) async => const []),
    if (onReview != null) reviewPageProvider.overrideWithValue(onReview),
  ]);
  addTearDown(c.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
      container: c, child: MaterialApp(home: Scaffold(body: home))));
  await t.pump();
  return c;
}

/// Screens leave timers behind; drain them inside the test.
Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await t.pump(const Duration(seconds: 31));
}

void _nothingPersonal() {
  for (final word in _personalOnly) {
    expect(find.text(word, skipOffstage: false), findsNothing, reason: word);
  }
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    return AppLogger.init(logDirFactory: () async => null);
  });
  setUp(() {
    isStore = newLook = true;
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() => isStore = newLook = false);

  test('look D is on in a build with no switches, and stays on', () async {
    // The constant itself: the test config changes the variable.
    expect(File('lib/config/flavor.dart').readAsStringSync(),
        contains('\nbool newLook = true;'));
    // An "Old look" saved by some other build doesn't bring it back.
    SharedPreferences.setMockInitialValues({'old_look': true});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    expect(NewLookNotifier.offersOldLook, isFalse);
    expect(c.read(newLookProvider), isTrue);
    expect(c.read(appSchemesProvider).light, Scheme.whitePaper);
  });

  // SpinRack is in English only, so it stays left to right on a device set to
  // Arabic: a page turned halfway round would be worse.
  for (final (size, name, locale) in [
    (_phone, 'iPhone', const Locale('en')),
    (_pad, 'iPad', const Locale('en')),
    (_phone, 'iPhone in Arabic', const Locale('ar', 'EG')),
  ]) {
    testWidgets('$name: a first launch opens on the welcome', (t) async {
      t.platformDispatcher.localesTestValue = [locale];
      addTearDown(t.platformDispatcher.clearAllTestValues);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final tmp =
          (await t.runAsync(() => Directory.systemTemp.createTemp('first_')))!;
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(paths, (_) async => tmp.path);
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          connectivityProvider.overrideWith(_Online.new),
          proStoreProvider.overrideWithValue(FakeProStore()),
        ],
        child: const ComicReaderApp(),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(LookWelcomePage), findsOneWidget);
      for (final way in [
        'Connect a server',
        'Import comics from Files',
        'Try a sample comic',
      ]) {
        expect(find.text(way), findsOneWidget);
      }
      expect(Directionality.of(t.element(find.text('Connect a server'))),
          TextDirection.ltr);
      // This build has no key for Dropbox, so no button that would do nothing.
      expect(find.textContaining('Dropbox'), findsNothing);
      expect(t.takeException(), isNull);
      await _close(t);
    });
  }

  for (final (size, name) in [(_phone, 'iPhone'), (_pad, 'iPad')]) {
    testWidgets('$name: Settings has Pro, and nothing personal', (t) async {
      await _pump(t, const SettingsScreen(), size: size);
      await t.pump(const Duration(milliseconds: 100));
      _nothingPersonal();
      await t.scrollUntilVisible(find.text('SpinRack Pro'), 300,
          scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.text('SpinRack Pro'));
      await t.pump();
      _nothingPersonal();
      expect(find.text('Rate SpinRack'), findsOneWidget);
      await t.tap(find.text('SpinRack Pro'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(ProSheet), findsOneWidget);
      expect(find.text(r'Unlock for $12.99'), findsOneWidget);
      await _close(t);
    });
  }

  testWidgets('More has Pro, and nothing personal', (t) async {
    await _pump(t, const MoreScreen());
    _nothingPersonal();
    expect(find.text('Queues'), findsOneWidget);
    await t.tap(find.text('SpinRack Pro'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(ProSheet), findsOneWidget);
    await _close(t);
  });

  testWidgets('Rate SpinRack: in More, thanks after a visit, then gone',
      (t) async {
    var opened = 0;
    await _pump(t, const MoreScreen(), onReview: () async => opened++);
    final row = find.text('Rate SpinRack');
    await t.scrollUntilVisible(row, 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(row);
    await t.pump();
    expect(opened, 1);
    // A notification pulled down isn't a visit.
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    expect(row, findsOneWidget);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(row, findsNothing);
    expect(find.text('Thank you for supporting SpinRack.'), findsOneWidget);
    await _close(t);
  });

  testWidgets('Rate SpinRack stays away in the version it was visited in',
      (t) async {
    for (final (visited, rows) in [('', findsNothing), ('0.1', findsOneWidget)]) {
      // No package info in tests: this version is ''.
      await _pump(t, const MoreScreen(),
          prefs: {'review_page_version': visited});
      for (var i = 0; i < 5; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }
      expect(find.text('Rate SpinRack', skipOffstage: false), rows);
      await _close(t);
    }
  });

  testWidgets('the rail has five places and Settings', (t) async {
    await _pump(t, const Row(children: [LookRail()]), size: _pad);
    _nothingPersonal();
    for (final d in [
      'Read', 'Library', 'Downloads', 'Queues', 'Stats', 'Settings', //
    ]) {
      expect(find.text(d), findsOneWidget);
    }
    await _close(t);
  });

  testWidgets('a second server is Pro, the first beside own comics is free',
      (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, const ServersScreen());
    await t.tap(find.bySemanticsLabel('Add server'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(ProSheet), findsOneWidget);
    await _close(t);

    await _pump(t, const ServersScreen(),
        sources: [ServerSource.local(id: 'loc')]);
    await t.tap(find.bySemanticsLabel('Add server'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(ProSheet), findsNothing);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    await _close(t);
    handle.dispose();
  });

  // An iPad has no More.
  for (final (size, way) in [(_phone, 'More'), (_pad, 'Settings')]) {
    testWidgets('importing beside a server says the way back is $way',
        (t) async {
      await _pump(t, const ImportSheet(look: true, leaves: true), size: size);
      expect(find.textContaining('open $way, then Servers'), findsOneWidget);
    });
  }
}
