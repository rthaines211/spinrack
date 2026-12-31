import 'dart:async';
import 'dart:io';

import 'package:comic_reader_app/app.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/free_shelf.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/free_shelf_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/free_shelf_screen.dart';
import 'package:comic_reader_app/screens/onboarding_screen.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/purchase_intent_service.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'providers/pro_provider_test.dart' show FakeProStore, purchase;
import 'services/purchase_intent_service_test.dart' show channel, intent;

class _Offline extends ConnectivityNotifier {
  @override
  bool build() => false;
}

/// The app as a new user opens it: no server saved.
Future<void> _firstLaunch(WidgetTester t,
    [List<dynamic> overrides = const []]) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await AppLogger.init(logDirFactory: () async => null);
  final tmp =
      (await t.runAsync(() => Directory.systemTemp.createTemp('first_')))!;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(paths, (_) async => tmp.path);
  addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
  t.view.physicalSize = const Size(900, 1200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);

  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(_Offline.new),
      freeShelfProvider.overrideWith((ref) async => const FreeShelfFeed(
          schema: 1, title: 'Free classics', sections: [])),
      ...overrides,
    ],
    child: const ComicReaderApp(),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
}

/// The real screens leave timers behind; drain them inside the test.
Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await t.pump(const Duration(seconds: 31));
}

void main() {
  for (final look in [false, true]) {
    testWidgets('Pro bought on the App Store page: over the welcome screen, '
        'which is still there after (${look ? 'look D' : 'old look'})', (t) async {
      isStore = true;
      newLook = look;
      addTearDown(() => isStore = newLook = false);
      final store = FakeProStore();
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel, (call) async => call.method == 'start' ? intent() : null);
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      await _firstLaunch(t, [
        proStoreProvider.overrideWithValue(store),
        wallCoversProvider.overrideWith((_) async => const []),
      ]);
      unawaited(PurchaseIntentService(ProviderScope.containerOf(
              t.element(find.byType(ComicReaderApp))))
          .start());
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(store.buys, 1);
      expect(find.byType(ProSheet), findsOneWidget);
      store.controller.add([purchase(PurchaseStatus.purchased)]);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ProSheet), findsNothing);
      expect(find.byType(OnboardingScreen), findsOneWidget);
      await _close(t);
    });
  }

  testWidgets('a first launch opens on server setup while the shelf is off',
      (t) async {
    await _firstLaunch(t);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.byType(FreeShelfScreen), findsNothing);
    expect(find.text('Try a sample comic'), findsOneWidget);
    await _close(t);
  });

  testWidgets('and on the shelf once its books are ready', (t) async {
    freeShelfReady = true;
    addTearDown(() => freeShelfReady = false);
    await _firstLaunch(t);
    expect(find.byType(FreeShelfScreen), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
    await _close(t);
  });
}
