import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/widgets/guided_zoom_preview.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';

import '../providers/pro_provider_test.dart' show FakeProStore, purchase;

Future<FakeProStore> pumpHost(WidgetTester t, void Function(BuildContext, WidgetRef) onTap) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final store = FakeProStore();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      proStoreProvider.overrideWithValue(store),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Consumer(
          builder: (context, ref, _) => TextButton(
              onPressed: () => onTap(context, ref), child: const Text('go')),
        ),
      ),
    ),
  ));
  return store;
}

/// `Restore Purchases` in the old look.
final _restore = find.textContaining(RegExp('^restore purchases\$', caseSensitive: false));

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

void _tests() {
  tearDown(() => isStore = false);

  testWidgets('store: sheet shows the price, Restore works, and it closes on unlock',
      (t) async {
    isStore = true;
    final store = await pumpHost(t, (c, _) => showProSheet(c, reason: 'Downloads are part of Pro.'));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Downloads are part of Pro.'), findsOneWidget);
    expect(find.textContaining(r'$12.99'), findsOneWidget);
    await t.ensureVisible(_restore);
    store.ownsPro = true;
    await t.tap(_restore);
    await t.pump();
    expect(store.restores, 2, reason: 'one at launch, one for the tap');
    store.controller.add([purchase(PurchaseStatus.restored)]);
    await t.pumpAndSettle();
    expect(_restore, findsNothing);
    await t.pump(const Duration(seconds: 6)); // let the restore check finish
    expect(find.text('No purchase to restore.'), findsNothing);
    expect(store.syncs, 0, reason: 'found without asking for a sign-in');
  });

  testWidgets('Restore asks the App Store before it says there is nothing',
      (t) async {
    isStore = true;
    final store = await pumpHost(t, (c, _) => showProSheet(c));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.ensureVisible(_restore);
    await t.tap(_restore);
    await t.pump(const Duration(milliseconds: 1100));
    expect(store.syncs, 1);
    expect(find.text('Checking your purchases…'), findsOneWidget);
    expect(find.text('No purchase to restore.'), findsNothing);
    for (var i = 0; i < 7; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.text('No purchase to restore.'), findsOneWidget);
    await t.pumpAndSettle();
  });

  testWidgets('Restore: a purchase that reaches the device late still counts',
      (t) async {
    isStore = true;
    final store = await pumpHost(t, (c, _) => showProSheet(c));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.ensureVisible(_restore);
    await t.tap(_restore);
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.text('No purchase to restore.'), findsNothing);
    store.ownsPro = true; // nothing on the purchase stream
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text('SpinRack Pro is unlocked.'), findsOneWidget);
    expect(find.byType(ProSheet), findsNothing);
    await t.pump(restoreWait);
    expect(find.text('No purchase to restore.'), findsNothing);
    expect(find.text('Checking your purchases…'), findsNothing);
  });

  testWidgets('bought on another device a moment ago: unlocks, buys nothing',
      (t) async {
    isStore = true;
    final store = await pumpHost(t, (c, _) => showProSheet(c));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    store.ownsPro = true;
    final buy = find.textContaining(RegExp(r'unlock for|\$12\.99', caseSensitive: false));
    await t.ensureVisible(buy);
    await t.tap(buy);
    await t.pumpAndSettle();
    expect(store.buys, 0);
    expect(find.text('SpinRack Pro is unlocked.'), findsOneWidget);
    expect(find.byType(ProSheet), findsNothing);
  });

  testWidgets('a price fetched early is there as the page opens', (t) async {
    isStore = true;
    final store = await pumpHost(t, (c, ref) =>
            ref.read(proProvider.notifier).knownProduct == null
        ? ref.read(proProvider.notifier).fetchPriceEarly()
        : showProSheet(c));
    await t.tap(find.text('go')); // fetches
    await t.pump();
    final answer = Completer<void>();
    store.slow = answer.future;
    await t.tap(find.text('go')); // opens
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining(r'$12.99'), findsOneWidget);
    // No answer in the end: it says so, as always.
    store.offline = true;
    answer.complete();
    await t.pumpAndSettle();
    expect(find.textContaining(r'$12.99'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('no connection: says so, and Try again gets the price', (t) async {
    isStore = true;
    final store = await pumpHost(t, (c, _) => showProSheet(c));
    store.offline = true;
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.textContaining(r'$12.99'), findsNothing);
    store.offline = false;
    await t.ensureVisible(find.text('Try again'));
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.textContaining(r'$12.99'), findsOneWidget);
    // Lost again between the price and the tap.
    store.offline = true;
    await t.tap(find.textContaining(r'$12.99'));
    await t.pump();
    await t.pump();
    expect(find.textContaining("Couldn't reach the App Store"), findsOneWidget);
    await t.pumpAndSettle();
  });

  testWidgets('Ask to Buy: says it waits, then unlocks when approved', (t) async {
    isStore = true;
    final store = await pumpHost(t, (c, _) => showProSheet(c));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text(proWaiting), findsNothing);
    store.controller.add([purchase(PurchaseStatus.pending)]);
    await t.pumpAndSettle();
    expect(find.text(proWaiting), findsOneWidget);
    store.controller.add([purchase(PurchaseStatus.purchased, pending: true)]);
    await t.pumpAndSettle();
    expect(find.text('SpinRack Pro is unlocked.'), findsOneWidget);
    expect(_restore, findsNothing);
    expect(find.text('go'), findsOneWidget);
  });

  testWidgets('requirePro: personal build passes without a sheet', (t) async {
    bool? result;
    await pumpHost(t, (c, ref) => result = requirePro(c, ref, reason: 'x'));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(result, isTrue);
    expect(_restore, findsNothing);
  });

  testWidgets('requirePro: locked store build opens the sheet', (t) async {
    isStore = true;
    bool? result;
    await pumpHost(t, (c, ref) => result = requirePro(c, ref, reason: 'x'));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(result, isFalse);
    expect(_restore, findsOneWidget);
  });

  testWidgets('already unlocked: the sheet says so instead of selling', (t) async {
    await pumpHost(t, (c, _) => showProSheet(c));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Unlocked'), findsOneWidget);
    expect(find.textContaining('Unlock for'), findsNothing);
  });

  testWidgets('store: Restore with nothing to restore says so', (t) async {
    isStore = true;
    await pumpHost(t, (c, _) => showProSheet(c));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.ensureVisible(_restore);
    await t.tap(_restore);
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.text('No purchase to restore.'), findsOneWidget);
  });

  testWidgets('the sheet shows guided zoom as a picture', (t) async {
    isStore = true;
    await pumpHost(t, (c, _) => showProSheet(c));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.byType(GuidedZoomPreview), findsOneWidget);
    await t.pump(const Duration(seconds: 2)); // steps to the next panel
    expect(t.takeException(), isNull);
  });

  group('free downloads', () {
    setUp(() => isStore = true);

    Future<void> download(WidgetTester t, WidgetRef ref, BuildContext c,
        List<bool> results, String key) async {
      results.add(requireProDownloads(c, ref, [key]));
    }

    testWidgets('two say how many are left, the third opens the sheet after it',
        (t) async {
      final results = <bool>[];
      var n = 0;
      await pumpHost(t, (c, ref) => download(t, ref, c, results, 's/${++n}'));
      await t.tap(find.text('go'));
      await t.pump();
      expect(find.text('Downloading. 2 free downloads left.'), findsOneWidget);
      await t.tap(find.text('go'));
      await t.pump();
      expect(find.text('Downloading. 1 free download left.'), findsOneWidget);
      expect(find.text('Downloading. 2 free downloads left.'), findsNothing);
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(results, [true, true, true]);
      expect(find.textContaining('last free download'), findsOneWidget);
      expect(_restore, findsOneWidget);
    });

    testWidgets('none left: the sheet instead, and no download', (t) async {
      final results = <bool>[];
      await pumpHost(t, (c, ref) {
        final prefs = ref.read(sharedPrefsProvider);
        prefs.setStringList(freeDownloadsKey, ['s/1', 's/2', 's/3']);
        download(t, ref, c, results, 's/4');
      });
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(results, [false]);
      expect(find.text(freeDownloadsUsed), findsOneWidget);
    });

    for (final (used, left) in [
      (<String>[], '3 free downloads'),
      (['s/a', 's/b'], '1 free download'),
    ]) {
      testWidgets('a series bigger than the $left left says why, and uses none',
          (t) async {
        bool? result;
        late SharedPreferences prefs;
        await pumpHost(t, (c, ref) {
          prefs = ref.read(sharedPrefsProvider);
          prefs.setStringList(freeDownloadsKey, used);
          result = requireProDownloads(
              c, ref, [for (var i = 1; i <= 24; i++) 's/$i']);
        });
        await t.tap(find.text('go'));
        await t.pumpAndSettle();
        expect(result, isFalse);
        expect(
            find.text('This download has 24 issues, and you have $left left. '
                'Get Pro to download them all, or download issues one at a '
                'time from the list.'),
            findsOneWidget);
        expect(prefs.getStringList(freeDownloadsKey), used);
      });
    }

    testWidgets('Pro downloads without counting', (t) async {
      final results = <bool>[];
      await pumpHost(t, (c, ref) {
        ref.read(sharedPrefsProvider).setBool('pro_unlocked', true);
        ref.invalidate(proProvider);
        download(t, ref, c, results, 's/1');
      });
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(results, [true]);
      expect(find.textContaining('free download'), findsNothing);
      expect(_restore, findsNothing);
    });
  });

  group('look D page', () {
    setUp(() => isStore = newLook = true);
    tearDown(() => newLook = false);

    testWidgets('what the person was after comes first', (t) async {
      await pumpHost(t, (c, _) => showProSheet(c, feature: ProFeature.locks));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      double top(String text) => t.getTopLeft(find.text(text)).dy;
      expect(top('Face ID locks'), lessThan(top('Guided zoom')));
      expect(top('Guided zoom'),
          lessThan(t.getTopLeft(find.byType(GuidedZoomPreview)).dy));
    });

    testWidgets('it says what stays free', (t) async {
      await pumpHost(t, (c, _) => showProSheet(c));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.textContaining('Always free: reading'), findsOneWidget);
    });

    testWidgets('an iPhone shows the price terms without scrolling', (t) async {
      t.view.physicalSize = const Size(393, 852);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await pumpHost(t, (c, _) => showProSheet(c));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('Pay once. No subscription, ever.').hitTestable(),
          findsOneWidget);
      expect(find.byType(GuidedZoomPreview).hitTestable(), findsOneWidget);
    });

    testWidgets('the Pro tag goes once Pro is unlocked', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = FakeProStore();
      await t.pumpWidget(ProviderScope(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        proStoreProvider.overrideWithValue(store),
      ], child: const MaterialApp(home: Scaffold(body: ProTag()))));
      expect(find.text('Pro'), findsOneWidget);
      store.controller.add([purchase(PurchaseStatus.purchased)]);
      await t.pumpAndSettle();
      expect(find.text('Pro'), findsNothing);
    });
  });
}
