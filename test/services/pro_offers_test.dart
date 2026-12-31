// When Pro is offered unasked, how often, and which feature it leads with.
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/stats_provider.dart';
import 'package:comic_reader_app/services/pro_offers.dart';
import 'package:comic_reader_app/widgets/look_pro.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;

void main() {
  var now = DateTime(2027, 2, 1, 12);
  setUp(() {
    now = DateTime(2027, 2, 1, 12);
    offerClock = () => now;
    isStore = true;
  });
  tearDown(() {
    offerClock = DateTime.now;
    isStore = newLook = false;
  });
  Future<SharedPreferences> prefs([Map<String, Object> v = const {}]) {
    SharedPreferences.setMockInitialValues(v);
    return SharedPreferences.getInstance();
  }

  void finished(SharedPreferences p, int n) =>
      p.setInt('review_finished_count', n);

  group('the limit', () {
    test('one offer in three days, whichever it is', () async {
      final p = await prefs({
        zoomTrialKey: ['x', 'y', 'c'],
        'review_finished_count': 3,
      });
      expect(trialExitOffer(p, 'c', zoomOn: true, curlOn: false), zoomTrialLast);
      expect(takeFinishOffer(p, pro: false), isNull);
      expect(takeCurlTrialOffer(p), isFalse);
      now = now.add(offerRest - const Duration(minutes: 1));
      expect(takeFinishOffer(p, pro: false), isNull);
      now = now.add(const Duration(minutes: 1));
      expect(takeFinishOffer(p, pro: false), FinishOffer.page,
          reason: 'left out, not used up');
      expect(takeCurlTrialOffer(p), isFalse);
    });

    test('a clock that was ahead holds nothing', () async {
      final p = await prefs();
      offerSeen(p);
      now = now.subtract(const Duration(days: 400));
      expect(mayOffer(p), isTrue);
    });
  });

  group('after a finished comic', () {
    test('a page at the third, a note at the tenth, never a third', () async {
      final p = await prefs();
      final got = <int, FinishOffer>{};
      for (var n = 1; n <= 60; n++) {
        finished(p, n);
        now = now.add(const Duration(days: 1));
        final offer = takeFinishOffer(p, pro: false);
        if (offer != null) got[n] = offer;
      }
      expect(got, {3: FinishOffer.page, 10: FinishOffer.note});
    });

    test('a late first one puts the second off', () async {
      final p = await prefs({'review_finished_count': 9});
      expect(takeFinishOffer(p, pro: false), FinishOffer.page);
      now = now.add(const Duration(days: 30));
      finished(p, 13);
      expect(takeFinishOffer(p, pro: false), isNull);
      finished(p, 14);
      expect(takeFinishOffer(p, pro: false), FinishOffer.note);
    });

    test('the price is asked for one comic before each', () async {
      final p = await prefs({'review_finished_count': 2});
      expect(finishOfferNear(p), isTrue);
      finished(p, 3);
      takeFinishOffer(p, pro: false);
      expect(finishOfferNear(p), isFalse);
      finished(p, 9);
      expect(finishOfferNear(p), isTrue);
    });
  });

  group('the feature', () {
    ProFeature pick(SharedPreferences p,
            {FinishOffer offer = FinishOffer.page,
            bool server = false,
            int days = 0,
            bool zoomOffered = false}) =>
        finishFeature(p, offer,
            server: server, days: days, zoomOffered: zoomOffered);

    test('fits what the person does', () async {
      final p = await prefs();
      expect(pick(p, server: true, days: 7), ProFeature.downloads);
      expect(pick(p, days: dailyReaderDays), ProFeature.stats);
      expect(pick(p, days: dailyReaderDays - 1), ProFeature.zoom);
      expect(pick(p, zoomOffered: true), isNot(ProFeature.zoom));
      noteWanted(p, ProFeature.locks);
      expect(pick(p, server: true, days: 7), ProFeature.locks);
    });

    test('is another one the second time', () async {
      for (final server in [true, false]) {
        final p = await prefs();
        final first = pick(p, server: server);
        final later = pick(p, offer: FinishOffer.note, server: server);
        expect(later, isNot(first));
      }
      // Offered by a version that named none, and led with zoom.
      final p = await prefs({'pro_offer_after_finish_shown': true});
      expect(pick(p, offer: FinishOffer.note), isNot(ProFeature.zoom));
    });
  });

  group('on screen', () {
    ReadingSession session(int daysAgo) => ReadingSession(
        id: 0,
        comicId: 'c$daysAgo',
        seriesId: 's',
        seriesName: 'S',
        comicName: 'S 1',
        coverUrl: '',
        startedAt: DateTime.now().subtract(Duration(days: daysAgo)),
        pagesRead: 10,
        durationS: 300);

    Future<SharedPreferences> pump(
        WidgetTester t, void Function(BuildContext) go,
        {bool local = true, int days = 0}) async {
      newLook = true;
      final p = await prefs();
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(p),
          proStoreProvider.overrideWithValue(FakeProStore()),
          isLocalSourceProvider.overrideWithValue(local),
          recentSessionsProvider.overrideWith(
              (_) async => [for (var i = 0; i < days; i++) session(i)]),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => go(context), child: const Text('go')),
            ),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      return p;
    }

    testWidgets('a daily reader sees stats first', (t) async {
      await pump(t, (c) => showFinishOffer(c, FinishOffer.page, finished: 3),
          days: 6);
      expect(t.widget<LookProPage>(find.byType(LookProPage)).feature,
          ProFeature.stats);
      expect(find.textContaining("You've finished 3 comics"), findsOneWidget);
    });

    testWidgets('the later one is a note that leads to the page', (t) async {
      final p = await pump(
          t, (c) => showFinishOffer(c, FinishOffer.note, finished: 10),
          local: false);
      expect(find.byType(ProSheet), findsNothing);
      expect(find.textContaining('downloads as many'), findsOneWidget);
      await t.tap(find.text('See Pro'));
      await t.pumpAndSettle();
      expect(t.widget<LookProPage>(find.byType(LookProPage)).feature,
          ProFeature.downloads);
      expect(p.getString('pro_wanted_feature'), isNull,
          reason: 'the app brought it up, not the person');
    });

    testWidgets('a Pro page someone opened counts, and says what they want',
        (t) async {
      final p = await pump(
          t, (c) => showProSheet(c, feature: ProFeature.private));
      expect(mayOffer(p), isFalse);
      expect(p.getString('pro_wanted_feature'), 'private');
      // Locks come right under private reading.
      double top(String s) => t.getTopLeft(find.text(s)).dy;
      expect(top('Private reading'), lessThan(top('Face ID locks')));
      expect(top('Face ID locks'), lessThan(top('Guided zoom')));
    });

    testWidgets('the last free download says so when an offer was seen lately',
        (t) async {
      late WidgetRef ref;
      final p = await prefs({
        freeDownloadsKey: ['s/1', 's/2'],
      });
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(p),
          proStoreProvider.overrideWithValue(FakeProStore()),
        ],
        child: MaterialApp(
          home: Scaffold(body: Consumer(builder: (context, r, _) {
            ref = r;
            return const SizedBox();
          })),
        ),
      ));
      offerSeen(p);
      expect(
          requireProDownloads(t.element(find.byType(SizedBox).last), ref, ['s/3']),
          isTrue);
      await t.pumpAndSettle();
      expect(find.byType(ProSheet), findsNothing);
      expect(find.textContaining('your last free download'), findsOneWidget);
    });
  });
}
