import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:comic_reader_app/services/local_import.dart' show sampleComicId;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/pro_offers.dart';
import 'package:comic_reader_app/services/pro_store.dart';

class FakeProStore implements ProStore {
  final controller = StreamController<List<PurchaseDetails>>.broadcast();
  final completed = <PurchaseDetails>[];
  int restores = 0, buys = 0, syncs = 0;

  /// StoreKit's sheet is up: a purchase ends when this completes.
  Future<void>? buying;

  /// StoreKit refuses the purchase.
  Object? buyError;

  /// What the Apple Account owns now, for a refund.
  bool ownsPro = false;

  /// No connection: no price.
  bool offline = false;

  @override
  Stream<List<PurchaseDetails>> get purchases => controller.stream;

  /// Times the price was asked for.
  int asked = 0;

  /// The App Store is slow: no answer until this completes.
  Future<void>? slow;
  @override
  Future<ProductDetails?> product() async {
    asked++;
    await slow;
    return offline ? null : ProductDetails(
      id: proProductId, title: 'Gutter Pro', description: 'Pro',
      price: r'$12.99', rawPrice: 12.99, currencyCode: 'USD');
  }
  @override
  Future<void> buy(ProductDetails p) async {
    buys++;
    await buying;
    if (buyError case final e?) throw e;
  }
  @override
  Future<void> restore() async => restores++;
  @override
  Future<void> sync() async => syncs++;
  @override
  Future<bool> owned() async => ownsPro;

  /// Every purchase of Pro was taken back.
  bool tookBack = false;
  @override
  Future<bool> refunded() async => tookBack;
  @override
  Future<void> complete(PurchaseDetails p) async => completed.add(p);
}

class _BrokenStore extends FakeProStore {
  @override
  Future<bool> owned() async => throw Exception('no answer');
}

PurchaseDetails purchase(PurchaseStatus status,
        {bool pending = false, String json = ''}) =>
    PurchaseDetails(
      productID: proProductId,
      verificationData: PurchaseVerificationData(
          localVerificationData: json, serverVerificationData: '', source: 'app_store'),
      transactionDate: null,
      status: status,
    )..pendingCompletePurchase = pending;

Future<(ProviderContainer, FakeProStore)> container([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final store = FakeProStore();
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(p),
    proStoreProvider.overrideWithValue(store),
  ]);
  addTearDown(c.dispose);
  return (c, store);
}

void main() {
  tearDown(() => isStore = false);

  test('personal build is always Pro', () async {
    final (c, _) = await container();
    expect(c.read(proProvider), isTrue);
  });

  group('store', () {
    setUp(() => isStore = true);

    test('starts locked, unlocks on purchase and remembers it', () async {
      final (c, store) = await container();
      expect(c.read(proProvider), isFalse);
      store.controller.add([purchase(PurchaseStatus.purchased, pending: true)]);
      await pumpEventQueue();
      expect(c.read(proProvider), isTrue);
      expect(store.completed, hasLength(1), reason: 'StoreKit re-delivers uncompleted purchases');
      expect(c.read(sharedPrefsProvider).getBool('pro_unlocked'), isTrue);
    });

    test('a restored purchase unlocks', () async {
      final (c, store) = await container();
      c.read(proProvider);
      await c.read(proProvider.notifier).restore();
      store.controller.add([purchase(PurchaseStatus.restored)]);
      await pumpEventQueue();
      expect(c.read(proProvider), isTrue);
    });

    test('errors and cancels are completed but do not unlock', () async {
      final (c, store) = await container();
      c.read(proProvider);
      store.controller.add([purchase(PurchaseStatus.canceled, pending: true)]);
      await pumpEventQueue();
      expect(c.read(proProvider), isFalse);
      expect(store.completed, hasLength(1));
    });

    test('a cached unlock survives a relaunch with no store events', () async {
      final (c, _) = await container({'pro_unlocked': true});
      expect(c.read(proProvider), isTrue);
    });

    test('a second device, or a reinstall: owned Pro is looked for at launch, quietly',
        () async {
      final (c, store) = await container();
      c.read(proProvider);
      await pumpEventQueue();
      expect(store.restores, 1);
      expect(store.syncs, 0, reason: 'Apple would ask for a sign-in');
    });

    test('iOS: nothing to look for once Pro is unlocked', () async {
      final (c, store) = await container({'pro_unlocked': true});
      c.read(proProvider);
      await pumpEventQueue();
      expect(store.restores, 0);
    });

    // What StoreKit 2 sends for a refund, and when family sharing ends.
    const refunded = '{"productId":"$proProductId","revocationDate":1798675200000}';

    test('a refund locks Pro again, and is remembered', () async {
      final (c, store) = await container({'pro_unlocked': true});
      expect(c.read(proProvider), isTrue);
      store.controller.add(
          [purchase(PurchaseStatus.purchased, pending: true, json: refunded)]);
      await pumpEventQueue();
      expect(c.read(proProvider), isFalse);
      expect(c.read(sharedPrefsProvider).getBool('pro_unlocked'), isFalse);
      expect(store.completed, hasLength(1));
    });

    test('a refund of one purchase keeps Pro when another still stands', () async {
      final (c, store) = await container({'pro_unlocked': true});
      c.read(proProvider);
      store.ownsPro = true;
      store.controller.add([purchase(PurchaseStatus.purchased, json: refunded)]);
      await pumpEventQueue();
      expect(c.read(proProvider), isTrue);
    });

    test('a normal purchase is not a refund', () {
      expect(isRevoked(purchase(PurchaseStatus.purchased)), isFalse);
      expect(
          isRevoked(purchase(PurchaseStatus.purchased,
              json: '{"productId":"$proProductId"}')),
          isFalse);
    });

    test('no connection: buying says so instead of doing nothing', () async {
      final (c, store) = await container();
      store.offline = true;
      await expectLater(c.read(proProvider.notifier).buy(),
          throwsA(isA<StoreUnreachable>()));
      expect(store.buys, 0);
    });

    test('Android: asks Play for owned purchases at launch, and acknowledges them', () async {
      isAndroid = true;
      addTearDown(() => isAndroid = false);
      final (c, store) = await container({'pro_unlocked': true});
      c.read(proProvider);
      await pumpEventQueue();
      expect(store.restores, 1);
      store.controller.add([purchase(PurchaseStatus.restored, pending: true)]);
      await pumpEventQueue();
      expect(store.completed, hasLength(1), reason: 'Play refunds unacknowledged purchases');
    });

    test('a pending purchase is not acknowledged or unlocked until it goes through', () async {
      final (c, store) = await container();
      c.read(proProvider);
      store.controller.add([purchase(PurchaseStatus.pending, pending: true)]);
      await pumpEventQueue();
      expect(c.read(proProvider), isFalse);
      expect(store.completed, isEmpty, reason: 'Play rejects acknowledging a pending purchase');
      store.controller.add([purchase(PurchaseStatus.purchased, pending: true)]);
      await pumpEventQueue();
      expect(c.read(proProvider), isTrue);
      expect(store.completed, hasLength(1));
    });

    group('waiting for a parent', () {
      final asked = DateTime(2026, 12, 31, 18);
      tearDown(() => ProWaitingNotifier.clock = DateTime.now);

      Future<SharedPreferences> ask() async {
        ProWaitingNotifier.clock = () => asked;
        final (c, store) = await container();
        c.read(proProvider);
        store.controller.add([purchase(PurchaseStatus.pending)]);
        await pumpEventQueue();
        expect(c.read(proWaitingProvider), isTrue);
        // A second try that was closed: the first is still with the parent.
        store.controller.add([purchase(PurchaseStatus.canceled)]);
        await pumpEventQueue();
        expect(c.read(proWaitingProvider), isTrue);
        return c.read(sharedPrefsProvider);
      }

      /// The app started again, with what it saved.
      (ProviderContainer, FakeProStore) again(SharedPreferences prefs) {
        final store = FakeProStore();
        final c = ProviderContainer(overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          proStoreProvider.overrideWithValue(store),
        ]);
        addTearDown(c.dispose);
        return (c, store);
      }

      test('survives a restart, for the day Apple keeps the request', () async {
        final prefs = await ask();
        for (final (hours, waits) in [(23, true), (24, false), (-1, false)]) {
          ProWaitingNotifier.clock = () => asked.add(Duration(hours: hours));
          expect(again(prefs).$1.read(proWaitingProvider), waits,
              reason: '$hours hours later');
        }
      });

      test('ends when the approval comes after a restart', () async {
        final (c, store) = again(await ask());
        c.read(proProvider);
        store.controller.add([purchase(PurchaseStatus.purchased)]);
        await pumpEventQueue();
        expect(c.read(proProvider), isTrue);
        expect(c.read(proWaitingProvider), isFalse);
        expect(again(c.read(sharedPrefsProvider)).$1.read(proWaitingProvider), isFalse);
      });
    });

    test('the price is fetched early once, and again after no answer', () async {
      final (c, store) = await container();
      final pro = c.read(proProvider.notifier);
      store.offline = true;
      await pro.fetchPriceEarly();
      expect(pro.knownProduct, isNull);
      store.offline = false;
      await pro.fetchPriceEarly();
      await pro.fetchPriceEarly();
      expect(store.asked, 2);
      expect(pro.knownProduct?.price, r'$12.99');
      // A sheet asks again; no answer keeps the price it had.
      store.offline = true;
      expect(await pro.product, isNull);
      expect(pro.knownProduct?.price, r'$12.99');
    });

    test('two taps, from two pages: one purchase', () async {
      final (c, store) = await container();
      final pro = c.read(proProvider.notifier);
      final sheet = Completer<void>();
      store.buying = sheet.future;
      final taps = [pro.buy(), pro.buy()];
      await pumpEventQueue();
      expect(store.buys, 1);
      // One that never ends doesn't block buying for good.
      final now = DateTime.now();
      proCheckClock = () => now.add(const Duration(minutes: 2));
      addTearDown(() => proCheckClock = DateTime.now);
      taps.add(pro.buy());
      await pumpEventQueue();
      expect(store.buys, 2);
      sheet.complete();
      await Future.wait(taps);
      await pro.buy();
      expect(store.buys, 3, reason: 'closed: it can be tried again');
    });

    test('an earlier purchase that is not finished yet unlocks Pro', () async {
      final (c, store) = await container();
      final sheet = Completer<void>();
      store
        ..buying = sheet.future
        ..buyError = Exception('storekit_duplicate_product_object');
      final tap = c.read(proProvider.notifier).buy();
      await pumpEventQueue();
      store.ownsPro = true;
      sheet.complete();
      await tap;
      expect(c.read(proProvider), isTrue);
      expect(c.read(sharedPrefsProvider).getBool('pro_unlocked'), isTrue);
    });

    test('a purchase that fails still says so', () async {
      final (c, store) = await container();
      store.buyError = Exception('no');
      await expectLater(c.read(proProvider.notifier).buy(), throwsException);
    });

    group('the weekly check', () {
      var now = DateTime(2027, 2, 1, 9);
      setUp(() {
        now = DateTime(2027, 2, 1, 9);
        proCheckClock = () => now;
        FlutterSecureStorage.setMockInitialValues({});
      });
      tearDown(() => proCheckClock = DateTime.now);

      /// One launch with what the last one saved; whether Pro is unlocked.
      Future<bool> launch(SharedPreferences prefs, FakeProStore store) async {
        final c = ProviderContainer(overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          proStoreProvider.overrideWithValue(store),
        ]);
        c.read(proProvider);
        await pumpEventQueue();
        final pro = c.read(proProvider);
        c.dispose();
        return pro;
      }

      Future<SharedPreferences> unlocked() async {
        SharedPreferences.setMockInitialValues({'pro_unlocked': true});
        return SharedPreferences.getInstance();
      }

      test('locks after a refund the app never heard of', () async {
        final prefs = await unlocked();
        final store = FakeProStore()..ownsPro = true;
        expect(await launch(prefs, store), isTrue);
        store
          ..ownsPro = false
          ..tookBack = true;
        now = now.add(const Duration(days: 6));
        expect(await launch(prefs, store), isTrue, reason: 'once a week');
        now = now.add(const Duration(days: 1));
        expect(await launch(prefs, store), isFalse);
        expect(prefs.getBool('pro_unlocked'), isFalse);
      });

      test('an owner StoreKit says nothing about stays unlocked', () async {
        final prefs = await unlocked();
        final store = FakeProStore()..ownsPro = true;
        await launch(prefs, store);
        store.ownsPro = false; // signed out of the App Store
        for (var week = 0; week < 10; week++) {
          now = now.add(proCheckEvery);
          expect(await launch(prefs, store), isTrue);
        }
      });

      test("someone else's backup: ends after four checks that got through",
          () async {
        final prefs = await unlocked();
        final store = FakeProStore();
        store.offline = true;
        for (var week = 0; week < 10; week++) {
          expect(await launch(prefs, store), isTrue, reason: 'offline');
          now = now.add(proCheckEvery);
        }
        store.offline = false;
        for (var week = 1; week <= proUnprovenChecks; week++) {
          expect(await launch(prefs, store), week < proUnprovenChecks,
              reason: 'week $week');
          now = now.add(proCheckEvery);
        }
      });

      test('own backup on a new device: a purchase found in time keeps Pro',
          () async {
        final prefs = await unlocked();
        final store = FakeProStore();
        for (var week = 0; week < 10; week++) {
          store.ownsPro = week == 2;
          expect(await launch(prefs, store), isTrue);
          now = now.add(proCheckEvery);
        }
      });

      test('StoreKit or the keychain fails: Pro stays', () async {
        final prefs = await unlocked();
        final store = _BrokenStore();
        for (var week = 0; week < 6; week++) {
          expect(await launch(prefs, store), isTrue);
          now = now.add(proCheckEvery);
        }
      });
    });

    test('buy asks the store for the Pro product', () async {
      final (c, store) = await container();
      await c.read(proProvider.notifier).buy();
      expect(store.buys, 1);
    });
  });

  group('guided zoom trial', () {
    Future<SharedPreferences> prefs([Map<String, Object> v = const {}]) async {
      SharedPreferences.setMockInitialValues(v);
      return SharedPreferences.getInstance();
    }

    test('covers the first three issues, then no more', () async {
      final p = await prefs();
      expect(zoomTrialCovers(p, 'a'), isTrue);
      expect(zoomTrialCovers(p, 'b'), isTrue);
      expect(zoomTrialCovers(p, 'a'), isTrue); // no second slot
      expect(isLastZoomTrialIssue(p, 'b'), isFalse);
      expect(zoomTrialCovers(p, 'c'), isTrue);
      expect(isLastZoomTrialIssue(p, 'c'), isTrue);
      expect(zoomTrialCovers(p, 'd'), isFalse);
      expect(zoomTrialComics(p), ['a', 'b', 'c']);
      expect(inZoomTrial(p, 'b'), isTrue);
      expect(inZoomTrial(p, 'd'), isFalse);
      expect(zoomTrialNote(p, 'b'), contains('(2 of 3)'));
    });

    test("1.0.6's one free issue counts as the first", () async {
      final p = await prefs({'zoom_trial_comic': 'old'});
      expect(inZoomTrial(p, 'old'), isTrue);
      expect(claimZoomTrial(p, 'x'), isFalse);
      expect(zoomTrialCovers(p, 'x'), isTrue);
      expect(zoomTrialComics(p), ['old', 'x']);
    });

    test('the sample comic starts with zoom on and uses no free issue', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      expect(claimZoomTrial(p, sampleComicId), isTrue);
      expect(claimZoomTrial(p, sampleComicId), isFalse); // off stays off
      expect(zoomTrialCovers(p, sampleComicId), isTrue);
      expect(zoomTrialComics(p), isEmpty);
      // Turned off in the sample: the next comic doesn't turn it on again.
      expect(claimZoomTrial(p, 'a'), isFalse);
      for (final id in ['a', 'b', 'c']) {
        expect(zoomTrialCovers(p, id), isTrue);
      }
      expect(zoomTrialCovers(p, 'd'), isFalse);
      expect(zoomTrialCovers(p, sampleComicId), isTrue);
      expect(isLastZoomTrialIssue(p, sampleComicId), isFalse);
    });

    test('a sample counted by 1.2 gives its free issue back', () async {
      SharedPreferences.setMockInitialValues({
        zoomTrialKey: [sampleComicId, 'a', 'b'],
      });
      final p = await SharedPreferences.getInstance();
      expect(claimZoomTrial(p, 'c'), isFalse);
      expect(zoomTrialCovers(p, 'c'), isTrue);
      expect(zoomTrialComics(p), ['a', 'b', 'c']);
    });

    test('claim only starts the trial; inZoomTrial claims nothing', () async {
      final p = await prefs();
      expect(inZoomTrial(p, 'a'), isFalse);
      expect(zoomTrialComics(p), isEmpty);
      expect(claimZoomTrial(p, 'a'), isTrue);
      expect(claimZoomTrial(p, 'b'), isFalse);
      expect(zoomTrialComics(p), ['a']);
    });
  });

  group('free downloads', () {
    Future<SharedPreferences> prefs() async {
      SharedPreferences.setMockInitialValues({});
      return SharedPreferences.getInstance();
    }

    test('three free, the third is the last, then over', () async {
      final p = await prefs();
      expect(freeDownloadsLeft(p), 3);
      expect(useFreeDownloads(p, ['s/1']), FreeDownload.allowed);
      expect(freeDownloadsLeft(p), 2);
      expect(useFreeDownloads(p, ['s/1']), FreeDownload.allowed); // a retry
      expect(freeDownloadsLeft(p), 2);
      expect(useFreeDownloads(p, ['s/2']), FreeDownload.allowed);
      expect(useFreeDownloads(p, ['s/3']), FreeDownload.last);
      expect(freeDownloadsLeft(p), 0);
      expect(useFreeDownloads(p, ['s/4']), FreeDownload.over);
      expect(useFreeDownloads(p, ['s/2']), FreeDownload.allowed);
    });

    test('one that brought nothing is given back', () async {
      final p = await prefs();
      useFreeDownloads(p, ['s/1', 's/2', 's/3']);
      returnFreeDownload(p, 's/2');
      expect(freeDownloadsLeft(p), 1);
      returnFreeDownload(p, 's/2');
      returnFreeDownload(p, 's/9');
      expect(freeDownloadsLeft(p), 1);
      expect(useFreeDownloads(p, ['s/4']), FreeDownload.last);
      // Trying the failed one again takes one like any other.
      expect(useFreeDownloads(p, ['s/2']), FreeDownload.over);
    });

    test('one that arrived stays used, also when fetched again', () async {
      final p = await prefs();
      useFreeDownloads(p, ['s/1']);
      freeDownloadLanded(p, 's/1');
      // Deleted, downloaded again (free), then cancelled.
      expect(useFreeDownloads(p, ['s/1']), FreeDownload.allowed);
      returnFreeDownload(p, 's/1');
      expect(freeDownloadsLeft(p), 2);
    });

    test('nearly over: the last free download, zoom or curl issue', () async {
      final p = await prefs();
      expect(trialNearlyOver(p), isFalse);
      useFreeDownloads(p, ['s/1', 's/2']);
      expect(trialNearlyOver(p), isTrue);
      useFreeDownloads(p, ['s/3']);
      expect(trialNearlyOver(p), isFalse);
      for (final id in ['a', 'b']) {
        zoomTrialCovers(p, id);
      }
      expect(trialNearlyOver(p), isFalse);
      zoomTrialCovers(p, 'c');
      expect(trialNearlyOver(p), isTrue);
      takeZoomTrialOffer(p);
      expect(trialNearlyOver(p), isFalse);
      curlTrialCovers(p, 'a');
      expect(trialNearlyOver(p), isTrue);
    });

    test('a batch bigger than what is left uses none', () async {
      final p = await prefs();
      useFreeDownloads(p, ['s/1']);
      expect(useFreeDownloads(p, ['s/2', 's/3', 's/4']), FreeDownload.over);
      expect(freeDownloadsLeft(p), 2);
      expect(useFreeDownloads(p, ['s/1', 's/2', 's/3']), FreeDownload.last);
    });
  });

  group('curl trial', () {
    test('first issue is covered and claimed; a second is not', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      expect(inCurlTrial(p, 'a'), isFalse);
      expect(curlTrialCovers(p, 'a'), isTrue);
      expect(p.getStringList(curlTrialKey), ['a']);
      expect(curlTrialCovers(p, 'a'), isTrue);
      expect(curlTrialCovers(p, 'b'), isFalse);
      expect(isLastCurlTrialIssue(p, 'a'), isTrue);
    });
    test('independent of the zoom trial', () async {
      SharedPreferences.setMockInitialValues({zoomTrialKey: ['x', 'y', 'z']});
      final p = await SharedPreferences.getInstance();
      expect(curlTrialCovers(p, 'a'), isTrue);
    });
    test('offer is taken once', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      expect(takeCurlTrialOffer(p), isTrue);
      expect(takeCurlTrialOffer(p), isFalse);
    });
    test('one offer per exit: zoom first, then curl', () async {
      SharedPreferences.setMockInitialValues({
        zoomTrialKey: ['x', 'y', 'c'],
        curlTrialKey: ['c'],
      });
      final p = await SharedPreferences.getInstance();
      expect(trialExitOffer(p, 'c', zoomOn: true, curlOn: true), zoomTrialLast);
      expect(p.getBool('curl_trial_offer_shown'), isNull);
      // The curl offer waits for a later exit, and for the limit on offers.
      expect(trialExitOffer(p, 'c', zoomOn: true, curlOn: true), isNull);
      offerClock = () => DateTime.now().add(offerRest);
      addTearDown(() => offerClock = DateTime.now);
      expect(trialExitOffer(p, 'c', zoomOn: true, curlOn: true), curlTrialLast);
      expect(trialExitOffer(p, 'c', zoomOn: true, curlOn: true), isNull);
    });
    test('curl off or not the free issue: no curl offer', () async {
      SharedPreferences.setMockInitialValues({curlTrialKey: ['c']});
      final p = await SharedPreferences.getInstance();
      expect(trialExitOffer(p, 'c', zoomOn: false, curlOn: false), isNull);
      expect(trialExitOffer(p, 'd', zoomOn: false, curlOn: true), isNull);
      expect(p.getBool('curl_trial_offer_shown'), isNull);
    });
  });
}
