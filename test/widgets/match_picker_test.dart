import 'dart:async';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/mac_inbox.dart';
import 'package:comic_reader_app/widgets/match_picker.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_comicvine.dart';

const _old = VolumeHit(
    source: 'comicvine', volumeId: '11', name: 'Night Courier', year: '1988',
    publisher: 'Old Press', issueCount: 4, coverUrl: '');
const _new = VolumeHit(
    source: 'comicvine', volumeId: '12', name: 'Night Courier', year: '2019',
    publisher: 'New Press', issueCount: 24, coverUrl: '', likely: true);

ReviewItem _item(String id, String name,
        {List<VolumeHit> could = const [], String state = 'ambiguous'}) =>
    ReviewItem(
      seriesId: id, name: name, state: state, localCoverUrl: '',
      guessVolumeId: could.firstOrNull?.volumeId ?? '',
      guessSource: 'comicvine', guessName: could.firstOrNull?.name ?? '',
      guessPublisher: '', guessYear: '', guessIssueCount: 0,
      guessCoverUrl: '', candidates: could,
    );

/// LCS's server, in memory.
class _Server extends ApiClient {
  _Server() : super(baseUrl: 'http://127.0.0.1:18081', deviceId: 'd');

  SeriesMatch now = const SeriesMatch(
      seriesId: 'nc', name: 'Night Courier (2019)', state: 'matched',
      auto: true, match: _old);
  List<ReviewItem> inbox = [];
  int waiting = 0;
  String? problem;
  List<VolumeHit> found = const [_new, _old];
  final did = <String>[];

  /// Makes the next calls fail.
  Object? fail;
  Completer<void>? gate;

  Future<void> _do(String what, String id) async {
    did.add(what);
    await gate?.future;
    if (fail case final e?) throw e;
    inbox = [...inbox.where((i) => i.seriesId != id)];
  }

  @override
  Future<({int count, List<ReviewItem> items, int waiting, String? problem})>
      fetchReviewQueue() async => (
            count: inbox.length, items: inbox, waiting: waiting,
            problem: problem);
  @override
  Future<SeriesMatch> fetchSeriesMatch(String id) async {
    if (fail case final e?) throw e;
    return now;
  }

  @override
  Future<List<VolumeHit>> searchReviewVolumes(String q, {String? seriesId}) async {
    did.add('search $q for $seriesId');
    if (fail case final e?) throw e;
    return found;
  }

  @override
  Future<void> pinReviewVolume(String id, VolumeHit h, {bool replace = false}) =>
      _do('pick ${h.volumeId} for $id${replace ? ', replacing' : ''}', id);
  @override
  Future<void> dontMatchReview(String id) => _do('no match $id', id);
  @override
  Future<void> resetMatch(String id) => _do('reset $id', id);
  @override
  Future<void> confirmReview(String id) => _do('confirm $id', id);
}

class _Mac extends MacServer {
  String key;
  _Mac(this.key);
  PlatformException? fail;
  final opened = <String>[];
  @override
  Future<bool> hasComicVineKey() async => key.isNotEmpty;
  @override
  Future<void> setComicVineKey(String k) async {
    if (fail case final e?) throw e;
    key = k;
  }

  @override
  Future<void> openUrl(String url) async => opened.add(url);
}

class _Status extends MacServerNotifier {
  @override
  MacServerStatus? build() => MacServerStatus.fromMap({'state': 'running'});
}

final _vine = FakeComicVine();

typedef _World = ({_Server server, _Mac mac, ProviderContainer c});

Future<_World> _pump(WidgetTester t, Widget Function(BuildContext) body,
    {_Server? server, String key = 'k'}) async {
  t.view.physicalSize = const Size(1100, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final s = server ?? _Server();
  final mac = _Mac(key);
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      apiClientProvider.overrideWithValue(s),
      macServerProvider.overrideWith(_Status.new),
      macServerClientProvider.overrideWithValue(mac),
      _vine.override,
      libraryFeaturesProvider.overrideWithValue(true),
      syncEngineProvider.overrideWithValue(null),
      coversDirProvider.overrideWithValue(null),
      allSeriesProvider.overrideWithValue([
        Series.fromJson({
          'id': 'nc', 'name': 'Night Courier (2019)', 'cover_url': '',
          'issue_count': 12, 'read_count': 0,
        }),
      ]),
    ],
    child: MaterialApp(home: Scaffold(body: Builder(builder: body))),
  ));
  final c = ProviderScope.containerOf(t.element(find.byType(Scaffold)));
  await c.read(macHasKeyProvider.future);
  await t.pumpAndSettle();
  return (server: s, mac: mac, c: c);
}

Widget _opener(BuildContext context) => Center(
      child: TextButton(
        onPressed: () => showMatchPanel(context,
            seriesId: 'nc', name: 'Night Courier (2019)', issueCount: 12),
        child: const Text('open'),
      ),
    );

Future<_World> _panel(WidgetTester t, {_Server? server, String key = 'k'}) async {
  final w = await _pump(t, _opener, server: server, key: key);
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return w;
}

Future<void> _undo(WidgetTester t) async {
  await t.tap(find.text('Undo'));
  await t.pumpAndSettle();
}

/// Lets the message's timer end before the test does.
Future<void> _end(WidgetTester t) async {
  await t.pump(const Duration(seconds: 11));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  group('from a series page', () {
    testWidgets('shows the match and what else it could be', (t) async {
      final w = await _panel(t);
      expect(w.server.did, ['search Night Courier for nc']); // without the year
      expect(
          find.text('LCS matched it to Night Courier (1988) by itself.'), findsOneWidget);
      for (final s in ['2019, New Press', '24 issues', '1988, Old Press', '4 issues, and you have 12']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      // The one it has now can't be picked again.
      expect(find.text('Your match now'), findsOneWidget);
      expect(find.text('Use This'), findsOneWidget);
    });

    testWidgets('only a clear first is pointed out', (t) async {
      bool blue(ShopButton b) => b.primary;
      final uses = find.widgetWithText(ShopButton, 'Use This');
      final server = _Server()
        ..now = const SeriesMatch(
            seriesId: 'nc', name: 'Night Courier (2019)', state: 'no_match');
      await _panel(t, server: server);
      expect(t.widgetList<ShopButton>(uses).map(blue), [true, false]);

      server.found = [
        VolumeHit.fromJson(const {'volume_id': '12', 'name': 'Night Courier'}),
        VolumeHit.fromJson(const {'volume_id': '11', 'name': 'Night Courier'}),
      ];
      await t.tap(find.text('Search'));
      await t.pumpAndSettle();
      expect(t.widgetList<ShopButton>(uses).map(blue), [false, false]);
      expect(
          VolumeHit.fromJson(const {'volume_id': '12', 'likely': true}).likely,
          isTrue);
    });

    testWidgets('a pick replaces the match, and Undo puts the old one back',
        (t) async {
      final w = await _panel(t);
      w.server.did.clear();
      await t.tap(find.text('Use This'));
      await t.pumpAndSettle();
      expect(w.server.did, ['pick 12 for nc, replacing']);
      expect(find.byType(MatchPicker), findsNothing); // closed
      expect(find.text('Night Courier (2019) is matched to Night Courier (2019).'),
          findsOneWidget);
      await _undo(t);
      expect(w.server.did.last, 'pick 11 for nc, replacing');
      await _end(t);
    });

    testWidgets('No Match takes it off; it can be undone', (t) async {
      final w = await _panel(t);
      w.server.did.clear();
      await t.tap(find.text('No Match'));
      await t.pumpAndSettle();
      await _undo(t);
      expect(w.server.did, ['no match nc', 'pick 11 for nc, replacing']);
      await _end(t);
    });

    testWidgets('a series said to have no match can get one', (t) async {
      final w = await _panel(t,
          server: _Server()
            ..now = const SeriesMatch(seriesId: 'nc', name: 'n', state: 'skipped'));
      expect(find.text('You said this has no match.'), findsOneWidget);
      expect(find.text('No Match'), findsNothing);
      await t.tap(find.text('Use This').first);
      await t.pumpAndSettle();
      await _undo(t);
      expect(w.server.did.skip(1), ['pick 12 for nc, replacing', 'no match nc']);
      await _end(t);
    });

    testWidgets('other words, on Return and not on every key', (t) async {
      final w = await _panel(t);
      w.server
        ..did.clear()
        ..found = const [];
      await t.enterText(find.byType(TextField), 'courier');
      await t.pump(const Duration(seconds: 2));
      expect(w.server.did, isEmpty);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(w.server.did, ['search courier for nc']);
      expect(find.textContaining('Nothing found.'), findsOneWidget);
    });

    testWidgets('a failed save says why, keeps the panel, saves once', (t) async {
      final w = await _panel(t);
      w.server.did.clear();
      w.server.gate = Completer();
      await t.tap(find.text('Use This'));
      await t.pump();
      expect(find.text('Saving…'), findsOneWidget);
      await t.tap(find.text('No Match')); // waits its turn
      w.server.fail = ApiException(429, '{"error":"The lookups are used up."}');
      w.server.gate!.complete();
      await t.pumpAndSettle();
      expect(w.server.did, ['pick 12 for nc, replacing']);
      expect(find.text('The lookups are used up.'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);

      w.server.fail = ApiException(400, '{"error":"cannot match nc to 12"}');
      await t.tap(find.text('Use This'));
      await t.pumpAndSettle();
      expect(find.text('That series has none of the issues you have. Pick another.'),
          findsOneWidget);
    });

    testWidgets('a server that is off can be tried again', (t) async {
      final s = _Server()..fail = Exception('refused');
      await _panel(t, server: s);
      expect(find.text("Couldn't reach the server"), findsOneWidget);
      s.fail = null;
      await t.tap(find.text('Try Again'));
      await t.pumpAndSettle();
      expect(find.text('Use This'), findsOneWidget);
    });
  });

  group('without a key', () {
    testWidgets('it asks for one, checks it, then shows the choices', (t) async {
      final w = await _panel(t, key: '');
      expect(find.text('Finding its match needs a free key.'), findsOneWidget);
      expect(w.server.did, isEmpty);
      await t.tap(find.text('Get a Key'));
      expect(w.mac.opened, ['https://comicvine.gamespot.com/api/']);

      await t.enterText(find.byType(TextField), ' abc ');
      await t.pump();
      // The server is still restarting for the first tries.
      w.server.fail = Exception('refused');
      await t.tap(find.text('Save'));
      await t.pump(const Duration(seconds: 1));
      expect(w.mac.key, 'abc');
      expect(find.text('Checking…'), findsOneWidget);
      w.server.fail = null;
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('Use This'), findsOneWidget);
      await w.c.read(macHasKeyProvider.future);
      expect(w.c.read(macMatchingProvider), isTrue); // the Inbox shows now
    });

    testWidgets('a key ComicVine refuses is said so', (t) async {
      final w = await _panel(t, key: '');
      await t.enterText(find.byType(TextField), 'wrong');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.textContaining("ComicVine doesn't know this key."), findsOneWidget);
      expect(w.mac.key, isEmpty); // not saved
      expect(find.text('Save'), findsOneWidget); // to try another
    });

    testWidgets("a key the Mac can't save is said so", (t) async {
      final w = await _panel(t, key: '');
      w.mac.fail = PlatformException(code: 'keychain');
      await t.enterText(find.byType(TextField), 'abc');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.text("Couldn't save the key. Try again."), findsOneWidget);
    });

    testWidgets('the Inbox is hidden until there is one', (t) async {
      final w = await _pump(t, _opener, key: '');
      expect(w.c.read(hiddenDestinationsProvider), contains(NavDestination.review));
      await t.pumpWidget(const SizedBox());
      final k = await _pump(t, _opener);
      expect(k.c.read(hiddenDestinationsProvider),
          isNot(contains(NavDestination.review)));
    });
  });

  group('Inbox', () {
    _Server three() => _Server()
      ..inbox = [
        _item('nc', 'Night Courier (2019)', could: const [_new, _old]),
        _item('pm', 'Paper Moons', state: 'no_match'),
        _item('tb', 'Three Books', state: 'collection'),
      ];

    testWidgets('lists the series, with the choices for the first', (t) async {
      final w = await _pump(t, (_) => const MacInbox(), server: three());
      expect(find.text('3 series need you to pick their match.'), findsOneWidget);
      for (final s in ['2 possible', 'Nothing found', 'Separate books?']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.text('You have 12 issues. Which series is it?'), findsOneWidget);
      expect(find.text('Use This'), findsNWidgets(2));
      // 4 issues can't be the series he has 12 of.
      expect(find.text('4 issues, and you have 12'), findsOneWidget);
      // The choices came with the list: no lookup was spent.
      expect(w.server.did, isEmpty);
    });

    testWidgets('a pick opens the next one, and Undo brings it back', (t) async {
      final s = three();
      final nc = s.inbox.first;
      final w = await _pump(t, (_) => const MacInbox(), server: s);
      await t.tap(find.text('Use This').first);
      await t.pumpAndSettle();
      expect(w.server.did,
          ['pick 12 for nc, replacing', 'search Paper Moons for pm']);
      expect(find.text('2 series need you to pick their match.'), findsOneWidget);
      expect(find.widgetWithText(ShopHeading, 'Paper Moons'), findsOneWidget);
      await _undo(t);
      expect(w.server.did.last, 'reset nc');
      s.inbox = [nc, ...s.inbox];
      w.c.invalidate(reviewQueueProvider);
      await t.pumpAndSettle();
      expect(find.text('3 series need you to pick their match.'), findsOneWidget);
      await _end(t);
    });

    testWidgets('a folder of separate books can stay one', (t) async {
      final w = await _pump(t, (_) => const MacInbox(), server: three());
      await t.tap(find.text('Three Books'));
      await t.pumpAndSettle();
      await t.tap(find.text('Keep Separate'));
      await t.pumpAndSettle();
      expect(w.server.did, contains('confirm tb'));
      await _end(t);
    });

    testWidgets('says when there is more to look up, and looks again', (t) async {
      final s = _Server()..waiting = 90;
      await _pump(t, (_) => const MacInbox(), server: s);
      expect(find.textContaining('Nothing to decide yet. LCS is still looking up 90 more;'),
          findsOneWidget);
      s
        ..waiting = 0
        ..inbox = [_item('nc', 'Night Courier (2019)', could: const [_new])];
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(find.text('1 series needs you to pick its match.'), findsOneWidget);
    });

    testWidgets('a refused key can be changed there', (t) async {
      final s = _Server()..problem = 'key';
      await _pump(t, (_) => const MacInbox(), server: s);
      expect(find.text("ComicVine didn't accept the saved key."), findsOneWidget);
      await t.enterText(find.byType(TextField), 'better');
      await t.pump();
      s.problem = null;
      await t.tap(find.text('Save'));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.textContaining('Every series has been decided.'), findsOneWidget);
    });
  });
}
