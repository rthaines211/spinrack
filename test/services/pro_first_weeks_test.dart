import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/test_menu_screen.dart';
import 'package:comic_reader_app/services/pro_found_note.dart';
import 'package:comic_reader_app/services/pro_offers.dart';
import 'package:comic_reader_app/services/pro_test_states.dart';
import 'package:comic_reader_app/services/review_prompt.dart';
import 'package:comic_reader_app/services/use_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore, purchase;

Future<SharedPreferences> _prefs([Map<String, Object> v = const {}]) {
  SharedPreferences.setMockInitialValues(v);
  return SharedPreferences.getInstance();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isStore = true);
  tearDown(() => isStore = false);

  group('the first ten minutes', () {
    var now = DateTime(2027, 2, 1, 9);
    late UseClock clock;
    setUp(() {
      now = DateTime(2027, 2, 1, 9);
      useClock = () => now;
    });
    tearDown(() {
      clock.stop();
      useClock = DateTime.now;
    });
    void state(AppLifecycleState s) =>
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(s);

    test('hold every offer, count only time on screen, and survive a restart',
        () async {
      final prefs = await _prefs();
      clock = UseClock(prefs)..start();
      expect(mayOffer(prefs), isFalse);
      now = now.add(const Duration(minutes: 6));
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused
      ]) {
        state(s);
      }
      now = now.add(const Duration(hours: 5)); // away
      expect(mayOffer(prefs), isFalse);
      clock.stop();
      clock = UseClock(prefs)..start();
      state(AppLifecycleState.hidden);
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      now = now.add(const Duration(minutes: 3));
      expect(mayOffer(prefs), isFalse);
      now = now.add(const Duration(minutes: 1));
      expect(mayOffer(prefs), isTrue);
    });

    test('three comics flipped through: the offer waits, and is not lost',
        () async {
      final prefs = await _prefs();
      clock = UseClock(prefs)..start();
      await prefs.setInt('review_finished_count', finishOfferAfter);
      expect(takeFinishOffer(prefs, pro: false), isNull);
      now = now.add(firstMinutes);
      expect(takeFinishOffer(prefs, pro: false), FinishOffer.page);
    });

    test('are over for who read here before they were counted', () async {
      final prefs = await _prefs({'review_finished_count': 1});
      clock = UseClock(prefs)..start();
      expect(mayOffer(prefs), isTrue);
    });
  });

  group('Pro that comes by itself', () {
    Future<(FakeProStore, ProviderContainer)> launch(WidgetTester t,
        [Map<String, Object> saved = const {}]) async {
      final store = FakeProStore();
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(await _prefs(saved)),
        proStoreProvider.overrideWithValue(store),
      ]);
      addTearDown(c.dispose);
      c.read(proProvider);
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
              navigatorKey: navigatorKey, home: const Scaffold())));
      ProFoundNote(c).start();
      return (store, c);
    }

    testWidgets('says so once, after the splash', (t) async {
      final (store, c) = await launch(t);
      store.controller.add([purchase(PurchaseStatus.restored)]);
      await t.pump(const Duration(seconds: 1));
      expect(c.read(proProvider), isTrue);
      expect(find.text(proFound), findsNothing);
      await t.pump(const Duration(seconds: 3));
      await t.pump();
      expect(find.text(proFound), findsOneWidget);
      expect(c.read(sharedPrefsProvider).getBool('pro_found_said'), isTrue);
    });

    for (final (name, saved, status, asks) in [
      ('said before', {'pro_found_said': true}, PurchaseStatus.restored, false),
      ('a purchase', <String, Object>{}, PurchaseStatus.purchased, false),
      ('a tap on Restore', <String, Object>{}, PurchaseStatus.restored, true),
    ]) {
      testWidgets('$name: no note', (t) async {
        final (store, c) = await launch(t, saved);
        if (asks) await c.read(proProvider.notifier).restore();
        store.controller.add([purchase(status)]);
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(seconds: 4));
        expect(c.read(proProvider), isTrue);
        expect(find.text(proFound), findsNothing);
      });
    }
  });

  group('the test menu', () {
    test('is not in the App Store app', () => expect(storeBuild, isTrue));

    // Through the app's own rules, so a renamed key can't pass unseen.
    test('every state is what it says', () async {
      for (final from in ProTestState.values) {
        for (final state in ProTestState.values) {
          final prefs = await _prefs();
          await from.apply(prefs);
          await state.apply(prefs);
          final why = '${state.name} after ${from.name}';
          expect(settledIn(prefs), state != ProTestState.firstMinutes,
              reason: why);
          switch (state) {
            case ProTestState.fresh || ProTestState.firstMinutes:
              expect(zoomTrialComics(prefs), isEmpty, reason: why);
              expect(freeDownloadsLeft(prefs), freeDownloads, reason: why);
              expect(ReviewPrompt.finishedCount(prefs), 0, reason: why);
              expect(claimZoomTrial(prefs, 'a'), isTrue, reason: why);
            case ProTestState.lastZoom:
              expect(zoomTrialCovers(prefs, 'a'), isTrue, reason: why);
              expect(isLastZoomTrialIssue(prefs, 'a'), isTrue, reason: why);
            case ProTestState.zoomOver:
              expect(zoomTrialCovers(prefs, 'a'), isFalse, reason: why);
              expect(takeZoomTrialOffer(prefs), isTrue, reason: why);
            case ProTestState.curlOver:
              expect(curlTrialCovers(prefs, 'a'), isFalse, reason: why);
              expect(takeCurlTrialOffer(prefs), isTrue, reason: why);
            case ProTestState.lastDownload:
              expect(useFreeDownloads(prefs, ['a']), FreeDownload.last,
                  reason: why);
            case ProTestState.noDownloads:
              expect(useFreeDownloads(prefs, ['a']), FreeDownload.over,
                  reason: why);
            case ProTestState.finishOffer || ProTestState.laterOffer:
              await ReviewPrompt.recordFinish('a');
              expect(
                  await ReviewPrompt.maybeAsk(
                      request: () async {}, version: '1'),
                  isFalse,
                  reason: why);
              expect(
                  takeFinishOffer(prefs, pro: false),
                  state == ProTestState.finishOffer
                      ? FinishOffer.page
                      : FinishOffer.note,
                  reason: why);
            case ProTestState.passedLine:
              expect(takePassedTrial(prefs, pro: false), ProFeature.zoom,
                  reason: why);
            case ProTestState.passedPage:
              expect(takePassedFinish(prefs, pro: false), FinishOffer.page,
                  reason: why);
            case ProTestState.rating:
              await ReviewPrompt.recordFinish('a');
              expect(
                  await ReviewPrompt.maybeAsk(
                      request: () async {}, version: '1'),
                  isTrue,
                  reason: why);
          }
        }
      }
    });

    testWidgets('sets a state with one tap', (t) async {
      newLook = true;
      addTearDown(() => newLook = false);
      final prefs = await _prefs();
      await t.pumpWidget(ProviderScope(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        proStoreProvider.overrideWithValue(FakeProStore()),
      ], child: const MaterialApp(home: TestMenuScreen())));
      await t.pump();
      final row = find.text(ProTestState.noDownloads.title);
      await t.scrollUntilVisible(row, 100);
      await t.ensureVisible(row);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(row);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(freeDownloadsLeft(prefs), 0);
      await t.pump(const Duration(seconds: 5));
    });
  });
}
