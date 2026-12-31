import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/widgets/look_wall.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
import 'fake_comic_server.dart';
import 'harness.dart';

/// The last free issue of guided zoom offers Pro on its own end page, once,
/// and nothing else is asked for on the way out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  setUp(() => isStore = newLook = true);
  tearDown(() => isStore = newLook = false);
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(4, portraitPage)
      ..comics['c2'] = List.filled(4, portraitPage)
      ..settings = {'page_fit': 'fitHeight', 'zoom_mode': 'panels'},
    (s) => server = s,
    () => server,
  );

  SeriesIssue issue(String id, int n) => SeriesIssue(
      id: id,
      name: 'Moth Season 00$n.cbz',
      number: '$n',
      coverUrl: '/comics/$id/cover',
      status: 'unread',
      totalPages: 4);

  Future<void> open(WidgetTester t, Map<String, Object> prefs,
      {int page = 4}) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await pumpReader(t,
        server: server,
        tempDir: env,
        initialPage: page,
        seriesId: 's1',
        seriesIssues: [issue('c1', 1), issue('c2', 2)],
        currentIssueIndex: 0,
        overRoute: true,
        extraPrefs: {'reader_zone_peek': false, ...prefs},
        extraOverrides: [
          proStoreProvider.overrideWithValue(FakeProStore()),
          wallCoversProvider.overrideWith((_) async => const []),
          coverColorProvider.overrideWith((ref, id) => CoverColor.none),
        ]);
    await settleImages(t);
  }

  final offer = find.byKey(const Key('endcard.pro'));
  const last = {
    zoomTrialKey: ['x', 'y', 'c1'],
    'review_finished_count': 2, // this finish makes a rating due
  };
  Future<bool> used() async => (await SharedPreferences.getInstance())
      .getBool('zoom_trial_offer_shown') ??
      false;

  testWidgets('shows on the last free issue, and Close asks nothing more',
      (t) async {
    await open(t, last);
    expect(offer, findsOneWidget);
    expect(find.text(zoomTrialLast), findsOneWidget);
    expect(await used(), isTrue);

    // Past the wait after which the end page asks for a rating.
    await t.pump(const Duration(seconds: 1));
    await settleImages(t);
    await t.tap(find.byKey(const Key('endcard.close')));
    await settleImages(t);
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(ProSheet), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('review_asked_version'), isNull,
        reason: 'the rating stays due for the next finished issue');
    await disposeReader(t);
  });

  testWidgets('its button opens the Pro page', (t) async {
    await open(t, last);
    await t.ensureVisible(find.text('See SpinRack Pro'));
    await t.tap(find.text('See SpinRack Pro'));
    await settleImages(t);
    expect(find.byType(ProSheet), findsOneWidget);
    await disposeReader(t);
  });

  testWidgets('not used up before the end page is on screen', (t) async {
    await open(t, last, page: 1);
    expect(offer, findsNothing);
    expect(await used(), isFalse);
    await disposeReader(t);
  });

  for (final (why, prefs) in [
    ('an earlier free issue', {zoomTrialKey: ['x', 'c1']}),
    ('offered before', {...last, 'zoom_trial_offer_shown': true}),
    ('Pro', {...last, 'pro_unlocked': true}),
  ]) {
    testWidgets('no offer: $why', (t) async {
      await open(t, prefs);
      expect(find.byKey(const Key('endcard.next')), findsOneWidget);
      expect(offer, findsNothing);
      await disposeReader(t);
    });
  }
}
