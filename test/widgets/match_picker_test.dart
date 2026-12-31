import 'dart:async';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/mac_data_file_provider.dart';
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
        {List<VolumeHit> could = const [], String state = 'ambiguous',
        bool likely = false}) =>
    ReviewItem(
      seriesId: id, name: name, state: state, localCoverUrl: '',
      guessVolumeId: could.firstOrNull?.volumeId ?? '',
      guessSource: 'comicvine', guessName: could.firstOrNull?.name ?? '',
      guessPublisher: '', guessYear: '', guessIssueCount: 0,
      guessCoverUrl: '', candidates: could, likely: likely,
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

  /// Refused by the server, because they changed since.
  Set<String> changed = {};

  /// After so many accepted, the server is off.
  int? stopsAfter;
  final parts = <int>[];
  @override
  Future<Set<String>> acceptReviews(List<ReviewItem> items,
      {bool undo = false}) async {
    if (parts.length == stopsAfter) throw Exception('refused');
    parts.add(items.length);
    final ids = {for (final i in items) i.seriesId}.difference(changed);
    did.addAll(ids.map((i) => '${undo ? 'undo' : 'accept'} $i'));
    inbox = undo
        ? [...items, ...inbox]
        : [...inbox.where((i) => !ids.contains(i.seriesId))];
    return ids;
  }

  /// What LCS answers about ComicVine and its matching data file.
  Map<String, dynamic>? lookups, dataFile;
  @override
  Future<dynamic> requestJson(String method, String path,
      {Object? body, Duration timeout = const Duration(seconds: 60)}) async {
    final answer = switch (path) {
      '/enrichment/status' => lookups,
      '/admin/match/data' => dataFile,
      _ => null,
    };
    return answer ?? (throw ApiException(404, ''));
  }
}

class _Mac extends MacServer {
  String key;
  _Mac(this.key);
  PlatformException? fail;
  final opened = <String>[];
  int chose = 0;
  @override
  Future<void> chooseMatchingData() async {
    if (fail case final e?) throw e;
    chose++;
  }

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
  final String? file;
  _Status([this.file]);
  @override
  MacServerStatus? build() => to(file);
  MacServerStatus to(String? file) =>
      MacServerStatus.fromMap({'state': 'running', 'matchingData': file});
}

final _vine = FakeComicVine();

typedef _World = ({_Server server, _Mac mac, ProviderContainer c});

Future<_World> _pump(WidgetTester t, Widget Function(BuildContext) body,
    {_Server? server, String key = 'k', String? file}) async {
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
      macServerProvider.overrideWith(() => _Status(file)),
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

    testWidgets('says why a series could not be looked up', (t) async {
      final items = [
        ReviewItem.fromJson(const {
          'series_id': 'x', 'name': 'Broken', 'state': 'no_match',
          'reason': 'LCS tried five times (HTTP 404).',
        }),
        _item('y', 'Unknown', state: 'no_match'),
      ];
      await _pump(t, (_) => const MacInbox(), server: _Server()..inbox = items);
      expect(find.text('LCS tried five times (HTTP 404).'), findsOneWidget);
      expect(find.text("Couldn't be looked up"), findsOneWidget);
      expect(find.text('Nothing found'), findsOneWidget);
    });

    testWidgets('a pick opens the next one, and Undo brings it back', (t) async {
      final s = three();
      final nc = s.inbox.first;
      final w = await _pump(t, (_) => const MacInbox(), server: s);
      await t.tap(find.text('Use This').first);
      await t.pumpAndSettle();
      expect(w.server.did,
          ['pick 12 for nc, replacing', 'search Three Books for tb']);
      expect(find.text('2 series need you to pick their match.'), findsOneWidget);
      expect(find.widgetWithText(ShopHeading, 'Three Books'), findsOneWidget);
      await _undo(t);
      expect(w.server.did.last, 'reset nc');
      s.inbox = [nc, ...s.inbox];
      w.c.invalidate(reviewQueueProvider);
      await t.pumpAndSettle();
      expect(find.text('3 series need you to pick their match.'), findsOneWidget);
      await _end(t);
    });

    List<String> rows(WidgetTester t, List<String> names) => [
          for (final n in names)
            if (find.text(n).evaluate().isNotEmpty) n,
        ]..sort((a, b) => t
            .getTopLeft(find.text(a).first)
            .dy
            .compareTo(t.getTopLeft(find.text(b).first).dy));
    String chosen(WidgetTester t) =>
        t.widget<MatchPicker>(find.byType(MatchPicker)).name;
    Future<void> press(WidgetTester t, LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }

    /// Opened from the sidebar, as people do.
    Future<_World> opened(WidgetTester t, _Server s) async {
      final w = await _pump(t, (_) => const MacInbox(), server: s);
      final nav = w.c.read(navigationProvider.notifier);
      nav.go(NavDestination.library);
      await t.pump();
      nav.go(NavDestination.review);
      await t.pumpAndSettle();
      return w;
    }

    testWidgets('clear ones first, then unsure ones, then nothing found',
        (t) async {
      final s = _Server()
        ..inbox = [
          _item('a', 'Nothing A', state: 'no_match'),
          _item('b', 'Unsure B', could: const [_old]),
          _item('c', 'Books C', state: 'collection'),
          _item('d', 'Clear D', could: const [_new, _old]),
          _item('e', 'Clear E', could: const [_old], likely: true),
        ];
      await _pump(t, (_) => const MacInbox(), server: s);
      expect(rows(t, ['Nothing A', 'Unsure B', 'Books C', 'Clear D', 'Clear E']),
          ['Clear D', 'Clear E', 'Unsure B', 'Books C', 'Nothing A']);
      expect(chosen(t), 'Clear D');
    });

    testWidgets('twenty series are decided without the mouse', (t) async {
      final s = _Server()
        ..inbox = [
          for (var i = 0; i < 20; i++)
            _item('s$i', 'Series $i', could: const [_new, _old]),
        ];
      final w = await opened(t, s);
      for (var i = 0; i < 20; i++) {
        await press(
            t,
            i.isEven
                ? LogicalKeyboardKey.digit2
                : i == 7
                    ? LogicalKeyboardKey.digit0
                    : LogicalKeyboardKey.digit1);
      }
      expect(w.server.did.where((d) => !d.startsWith('search')), [
        for (var i = 0; i < 20; i++)
          i == 7
              ? 'no match s7'
              : 'pick ${i.isEven ? 11 : 12} for s$i, replacing',
      ]);
      expect(find.textContaining('Every series has been decided'),
          findsOneWidget);
      await _end(t);
    });

    testWidgets('arrows go through the list; other keys pick nothing',
        (t) async {
      final w = await opened(
          t,
          _Server()
            ..inbox = [
              for (var i = 0; i < 40; i++)
                _item('s$i', 'Series $i', could: const [_new]),
            ]);
      await press(t, LogicalKeyboardKey.arrowUp);
      expect(chosen(t), 'Series 0');
      for (var i = 0; i < 30; i++) {
        await press(t, LogicalKeyboardKey.arrowDown);
      }
      expect(chosen(t), 'Series 30');
      expect(find.text('Series 30').hitTestable(), findsWidgets);
      // One choice, so 2 is nobody's; S is for a folder of books.
      await press(t, LogicalKeyboardKey.digit2);
      await press(t, LogicalKeyboardKey.keyS);
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await press(t, LogicalKeyboardKey.digit1);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      // Another page is in front, with the keyboard still here.
      w.c.read(navigationProvider.notifier).go(NavDestination.library);
      await t.pump();
      await press(t, LogicalKeyboardKey.digit1);
      expect(w.server.did, isEmpty);
    });

    testWidgets('a second press while one is saved decides nothing else',
        (t) async {
      final s = _Server()
        ..gate = Completer()
        ..inbox = [
          _item('a', 'A', could: const [_new]),
          _item('b', 'B', could: const [_new]),
        ];
      final w = await opened(t, s);
      await t.sendKeyEvent(LogicalKeyboardKey.digit1);
      await t.sendKeyEvent(LogicalKeyboardKey.digit1);
      await t.pump();
      expect(w.server.did, ['pick 12 for a, replacing']);
      s.gate!.complete();
      await t.pumpAndSettle();
      expect(chosen(t), 'B');
      await _end(t);
    });

    testWidgets('a digit typed in the search is only typed; Return gives the '
        'keys back', (t) async {
      final w = await opened(
          t, _Server()..inbox = [_item('a', 'A', could: const [_old])]);
      await t.tap(find.byType(TextField));
      await t.pump();
      await press(t, LogicalKeyboardKey.digit1);
      expect(w.server.did, isEmpty);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.digit1);
      expect(w.server.did, ['search A for a', 'pick 12 for a, replacing']);
      await _end(t);
    });

    testWidgets('S keeps a folder of books separate', (t) async {
      final w = await opened(
          t, _Server()..inbox = [_item('tb', 'Three', state: 'collection')]);
      await press(t, LogicalKeyboardKey.keyS);
      expect(w.server.did.last, 'confirm tb');
      await _end(t);
    });

    testWidgets('more than twenty can be searched; Esc clears', (t) async {
      final s = _Server()
        ..inbox = [
          for (var i = 0; i < 20; i++)
            _item('s$i', 'Series $i', could: const [_new]),
        ];
      final w = await opened(t, s);
      final field = find.widgetWithText(TextField, 'Search the Inbox');
      expect(field, findsNothing);
      s.inbox = [...s.inbox, _item('e', 'Étoile-Rouge', could: const [_new])];
      w.c.invalidate(reviewQueueProvider);
      await t.pumpAndSettle();
      expect(field, findsOneWidget);
      await t.enterText(field, 'etoile r');
      await t.pumpAndSettle();
      expect(chosen(t), 'Étoile-Rouge');
      expect(find.text('Series 0'), findsNothing);
      await t.enterText(field, 'zzz');
      await t.pumpAndSettle();
      expect(find.text('Nothing in the Inbox has that in its name.'),
          findsOneWidget);
      expect(find.byType(MatchPicker), findsNothing);
      await press(t, LogicalKeyboardKey.escape);
      expect(find.text('Series 0'), findsWidgets);
      expect(find.byType(MatchPicker), findsOneWidget);
      // And the keys work again.
      await press(t, LogicalKeyboardKey.digit1);
      expect(w.server.did.length, 1);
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

    _Server forty() => _Server()
      ..inbox = [
        for (var i = 0; i < 40; i++)
          _item('s$i', 'Tale $i', could: const [_new, _old], likely: true),
        _item('pm', 'Paper Moons', could: const [_old, _new]),
      ];

    testWidgets('forty likely matches take two clicks, and Undo takes them back',
        (t) async {
      final w = await _pump(t, (_) => const MacInbox(), server: forty());
      await t.tap(find.text('Accept 40 Likely Matches…'));
      await t.pumpAndSettle();
      expect(w.server.did, isEmpty); // a list to look over first
      expect(find.text('Likely matches'), findsOneWidget);
      await t.tap(find.text('Accept 40 Matches'));
      await t.pumpAndSettle();
      expect(w.server.did, [for (var i = 0; i < 40; i++) 'accept s$i']);
      expect(w.server.parts, [25, 15]);
      expect(find.text('40 matches accepted.'), findsOneWidget);
      expect(find.text('1 series needs you to pick its match.'), findsOneWidget);
      expect(find.textContaining('Likely Matches…'), findsNothing);

      w.server.did.clear();
      await _undo(t);
      expect(w.server.did, [for (var i = 0; i < 40; i++) 'undo s$i']);
      expect(find.text('41 series need you to pick their match.'), findsOneWidget);
      await t.pump(const Duration(seconds: 21));
      await t.pumpAndSettle();
    });

    testWidgets('only the ticked ones; one that changed stays', (t) async {
      final s = forty()..changed = {'s1'};
      final w = await _pump(t, (_) => const MacInbox(), server: s);
      await t.tap(find.text('Accept 40 Likely Matches…'));
      await t.pumpAndSettle();
      await t.tap(find.descendant(
          of: find.byType(Dialog), matching: find.text('Tale 0')));
      await t.pump();
      await t.tap(find.text('Accept 39 Matches'));
      await t.pumpAndSettle();
      expect(w.server.did, isNot(contains('accept s0')));
      expect(w.server.did, hasLength(38));
      expect(find.text('38 matches accepted. 1 stays in the Inbox.'),
          findsOneWidget);
      await t.pump(const Duration(seconds: 21));
      await t.pumpAndSettle();
    });

    testWidgets('a server that stops half way: what was done can be undone',
        (t) async {
      final s = forty()..stopsAfter = 1;
      final w = await _pump(t, (_) => const MacInbox(), server: s);
      await t.tap(find.text('Accept 40 Likely Matches…'));
      await t.pumpAndSettle();
      await t.tap(find.text('Accept 40 Matches'));
      await t.pumpAndSettle();
      expect(
          find.text('25 matches accepted. 15 stay in the Inbox. '
              "Couldn't reach the server"),
          findsOneWidget);
      s.stopsAfter = null;
      w.server.did.clear();
      await _undo(t);
      expect(w.server.did, hasLength(25));
      await t.pump(const Duration(seconds: 21));
      await t.pumpAndSettle();
    });

    testWidgets('no button for one, or from a server that does not say',
        (t) async {
      final s = _Server()
        ..inbox = [
          _item('a', 'A', could: const [_new], likely: true),
          _item('b', 'B', could: const [_new]),
        ];
      await _pump(t, (_) => const MacInbox(), server: s);
      expect(find.textContaining('Likely'), findsNothing);
      expect(ReviewItem.fromJson(const {'likely': true}).likely, isTrue);
      expect(ReviewItem.fromJson(const {}).likely, isFalse);
    });

    testWidgets("says why ComicVine isn't answering, and when LCS tries again",
        (t) async {
      for (final (problem, text) in [
        ('limit', "This hour's ComicVine lookups are used up. LCS tries again "
            'at about '),
        ('down', "ComicVine can't be reached right now. LCS tries again at "
            'about '),
      ]) {
        final s = _Server()
          ..waiting = 90
          ..lookups = {
            'total': 100, 'waiting': 90, 'problem': problem,
            'continues_at': DateTime.now()
                .add(const Duration(minutes: 20)).millisecondsSinceEpoch,
          };
        await _pump(t, (_) => const MacInbox(), server: s);
        await t.pump(const Duration(milliseconds: 10));
        expect(find.textContaining('Nothing to decide yet. $text'),
            findsOneWidget, reason: problem);
        await t.pumpWidget(const SizedBox());
      }
    });
  });

  group("a matching data file that can't be read", () {
    _Server bad() => _Server()
      ..fail = ApiException(412, '{"error":"no file"}')
      ..dataFile = {
        'path': '/Volumes/Data/localcv.db', 'problem': 'missing',
        'text': 'The matching data file "localcv.db" isn\'t where it was.',
      };
    final named = find.textContaining('"localcv.db" isn');

    testWidgets('the match panel names it, and goes on with another', (t) async {
      final s = bad();
      final w = await _pump(t, _opener,
          server: s, key: '', file: '/Volumes/Data/localcv.db');
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(named, findsOneWidget);
      expect(find.text('Get a Key'), findsNothing);
      w.mac.fail = PlatformException(code: 'x', message: 'Not a data file.');
      await t.tap(find.text('Choose Again…'));
      await t.pumpAndSettle();
      expect(find.text('Not a data file.'), findsOneWidget);
      w.mac.fail = null;
      await t.tap(find.text('Choose Again…'));
      await t.pumpAndSettle();
      expect(w.mac.chose, 1);

      s
        ..fail = null
        ..dataFile = {'path': '/new.db'};
      final n = w.c.read(macServerProvider.notifier) as _Status;
      n.state = n.to('/new.db');
      await t.pumpAndSettle();
      expect(named, findsNothing);
      expect(find.text('Use This'), findsOneWidget);
    });

    testWidgets('so does the Inbox', (t) async {
      final s = _BadQueue()..dataFile = bad().dataFile;
      final w = await _pump(t, (_) => const MacInbox(),
          server: s, key: '', file: '/Volumes/Data/localcv.db');
      expect(named, findsOneWidget);
      expect(find.text('Choose Again…'), findsOneWidget);
      s
        ..works = true
        ..dataFile = {'path': '/new.db'};
      final n = w.c.read(macServerProvider.notifier) as _Status;
      n.state = n.to('/new.db');
      await t.pumpAndSettle();
      expect(find.textContaining('Every series has been decided.'), findsOneWidget);
    });

    testWidgets('its drive comes back: nobody has to do a thing', (t) async {
      final s = _BadQueue()..dataFile = bad().dataFile;
      await _pump(t, (_) => const MacInbox(),
          server: s, key: '', file: '/Volumes/Data/localcv.db');
      expect(named, findsOneWidget);
      await t.pump(dataFileAskAgain);
      await t.pumpAndSettle();
      expect(named, findsOneWidget);
      s
        ..works = true
        ..dataFile = {'path': '/Volumes/Data/localcv.db'};
      await t.pump(dataFileAskAgain);
      await t.pumpAndSettle();
      expect(named, findsNothing);
      expect(find.textContaining('Every series has been decided.'), findsOneWidget);
    });
  });
}

class _BadQueue extends _Server {
  bool works = false;
  @override
  Future<({int count, List<ReviewItem> items, int waiting, String? problem})>
      fetchReviewQueue() => works
          ? super.fetchReviewQueue()
          : throw ApiException(412, '{"error":"no file"}');
}
