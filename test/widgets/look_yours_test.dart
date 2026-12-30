import 'dart:async';
import 'dart:typed_data';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/arc.dart';
import 'package:comic_reader_app/models/creator_profile.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/arc_provider.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/creator_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/remote_provider.dart';
import 'package:comic_reader_app/providers/user_arc_provider.dart';
import 'package:comic_reader_app/screens/arc_detail_screen.dart';
import 'package:comic_reader_app/screens/arc_editor_screen.dart';
import 'package:comic_reader_app/screens/arcs_screen.dart';
import 'package:comic_reader_app/screens/creator_detail_screen.dart';
import 'package:comic_reader_app/screens/creators_screen.dart';
import 'package:comic_reader_app/screens/log_viewer_screen.dart';
import 'package:comic_reader_app/screens/recap_screen.dart';
import 'package:comic_reader_app/screens/remote_screen.dart';
import 'package:comic_reader_app/screens/review_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/remote_session.dart';
import 'package:comic_reader_app/widgets/look_arcs.dart';
import 'package:comic_reader_app/widgets/look_creators.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _On extends ConnectivityNotifier {
  @override
  bool build() => true;
}

ReviewItem _guess(String id, {bool guess = true, bool collection = false}) =>
    ReviewItem.fromJson({
      'series_id': id,
      'name': 'Folder $id',
      'state': collection ? 'collection' : 'no_match',
      if (guess && !collection) ...{
        'guess_volume_id': 'v$id',
        'guess_name': 'Guess $id',
        'guess_publisher': 'Two Ravens',
        'guess_year': '2024',
        'guess_issue_count': 5,
      },
    });

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://test', deviceId: 'd');
  final did = <String>[];
  List<ReviewItem> queue = const [];
  Object? down;

  @override
  Future<({int count, List<ReviewItem> items, int waiting, String? problem})>
      fetchReviewQueue() async =>
      down != null
          ? throw down!
          : (count: queue.length, items: queue, waiting: 0, problem: null);

  Future<void> _act(String what, String id) async {
    did.add('$what $id');
    queue = [...queue.where((i) => i.seriesId != id)];
  }

  @override
  Future<void> confirmReview(String id) => _act('right', id);
  @override
  Future<void> dontMatchReview(String id) => _act('dont', id);
  @override
  Future<void> pinReviewVolume(String id, VolumeHit hit, {bool replace = false}) =>
      _act('pin ${hit.volumeId}', id);
  @override
  Future<List<VolumeHit>> searchReviewVolumes(String q, {String? seriesId}) async => [
        for (final (id, source) in const [('1', 'comicvine'), ('2', 'gcd')])
          VolumeHit(
              source: source,
              volumeId: id,
              name: 'Hit $id',
              year: '2020',
              publisher: 'P',
              issueCount: 1,
              coverUrl: ''),
      ];
  @override
  Future<CreatorProfile> fetchCreator(int id) async => _profile;
  @override
  Future<VolumeInfo> fetchVolumeInfo(int id) async => const VolumeInfo(
      volumeId: 5,
      name: 'Cold Harvest',
      startYear: 2016,
      publisher: 'Two Ravens',
      coverUrl: '',
      totalIssues: 6,
      description: 'A farm on the edge of the ice.');
}

BibliographyVolume _volume(int id, String name, List<String> roles, int total,
        int owned, {String? series}) =>
    BibliographyVolume(
        volumeId: id,
        name: name,
        startYear: 2010 + id,
        publisher: '',
        coverUrl: '',
        roles: roles,
        personIssues: 1,
        totalIssues: total,
        ownedIssues: owned,
        owned: owned == 0
            ? OwnedState.none
            : owned == total
                ? OwnedState.owned
                : OwnedState.partial,
        seriesId: series);

final _profile = CreatorProfile(
    id: 1,
    name: 'Ines Calder',
    roles: const ['writer', 'cover'],
    seriesIds: const [],
    volumesOwned: 2,
    volumesTotal: 4,
    bibliographyPending: false,
    bibliography: [
      _volume(1, 'Moth Season', ['writer'], 6, 6, series: 's1'),
      // The same series again: its cover may fly from one tile only.
      _volume(2, 'Moth Season Extra', ['cover'], 12, 7, series: 's1'),
      _volume(5, 'Cold Harvest', ['writer'], 6, 0),
    ]);

const _people = [
  CreatorSummary(id: 1, name: 'Ines Calder', roles: ['writer'], seriesIds: ['s1', 's2']),
  CreatorSummary(id: 2, name: 'Tomas Reyk', roles: ['penciller', 'Cover'], seriesIds: ['s1']),
  CreatorSummary(id: 3, name: 'Zoe', roles: ['writer'], seriesIds: ['s1', 's2', 's3']),
];

MirrorSeries _own(String id, {int read = 0}) => MirrorSeries(
    lastReadAt: read > 0 ? DateTime(2026) : null,
    nextUnreadIssueId: 'i',
    series: Series.fromJson({
      'id': id,
      'name': 'Series $id',
      'issue_count': 9,
      'read_count': read,
      'cover_url': '',
      'creators': [
        {'id': 1, 'name': 'Ines Calder', 'role': 'writer'}
      ],
    }));

Arc _arc(String id, String name, int present,
        {int total = 0, int read = 0, String source = 'mylar'}) =>
    Arc(
        id: id,
        name: name,
        imageUrl: '',
        selfContained: null,
        total: total,
        present: present,
        source: source,
        publisher: 'Two Ravens',
        startYear: 2023,
        endYear: 2025,
        read: read,
        coverUrl: '',
        lastReadAt: null);

List<SeriesIssue> _issues(int n, {int read = 2}) => [
      for (var i = 0; i < n; i++)
        SeriesIssue(
            id: 'c$i',
            name: 'x$i.cbz',
            number: '${i + 1}',
            coverUrl: '',
            status: i < read ? 'completed' : 'unread',
            seriesId: 's1',
            seriesName: 'Tidewall (2024)'),
    ];

class _Arcs extends UserArcActions {
  _Arcs() : super(outbox: null, syncEngine: null);
  final did = <String>[];
  @override
  Future<void> save(String id, String name, List<String> issueIds) async =>
      did.add('save $name ${issueIds.join(' ')}');
  @override
  Future<void> delete(String id) async => did.add('delete $id');
}

class _Remote extends RemoteSession {
  _Remote() : super(baseUrl: 'http://test');
  final did = <String>[];
  @override
  Future<bool> sendCommand(String type, {int? page}) async {
    did.add(page == null ? type : '$type $page');
    return true;
  }
}

const _phone = Size(390, 844);

Future<void> _pump(WidgetTester t, Widget page,
    {Size size = _phone,
    double text = 1,
    _Api? api,
    List<Arc> arcs = const [],
    List<SeriesIssue> issues = const [],
    _Arcs? actions,
    _Remote? remote,
    RemoteSnapshot? snapshot,
    bool connected = true,
    MirrorDatabase? db}) async {
  newLook = true;
  addTearDown(() => newLook = false);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(_On.new),
      gutterFeaturesProvider.overrideWithValue(true),
      libraryFeaturesProvider.overrideWithValue(true),
      apiClientProvider.overrideWithValue(api ?? _Api()),
      docsDirProvider.overrideWith((ref) async => '/nowhere'),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
      coverImageProvider.overrideWith((ref, url) => MemoryImage(Uint8List(3))),
      creatorsProvider.overrideWith((ref) async => _people),
      mirrorLibraryProvider.overrideWith(
          (ref) => Stream.value([_own('s1', read: 4), _own('s2')])),
      seriesDetailProvider.overrideWith((ref, id) => Stream.value(
          SeriesDetail.fromJson(
              {'id': id, 'name': 'Moth Season', 'issues': const <Object>[]}))),
      arcsProvider.overrideWith((ref) => Stream.value(arcs)),
      arcIssuesProvider.overrideWith((ref, id) => Stream.value(issues)),
      userArcActionsProvider.overrideWithValue(actions ?? _Arcs()),
      remoteSnapshotProvider.overrideWith((ref) => Stream.value(snapshot)),
      remoteConnectedProvider.overrideWith((ref) => Stream.value(connected)),
      remoteSessionProvider.overrideWithValue(remote ?? _Remote()),
      if (db != null) mirrorDbProvider.overrideWithValue(db),
    ],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: page,
    ),
  ));
  await _wait(t);
}

Future<void> _wait(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 160));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await _wait(t);
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
}

Finder _label(String s) => find.bySemanticsLabel(RegExp(s));

void main() {
  setUpAll(() async {
    await AppLogger.init(logDirFactory: () async => null);
  });

  group('Creators', () {
    test('initials', () {
      expect(LookInitials.of('Ines Calder'), 'IC');
      expect(LookInitials.of('Mo'), 'M');
      expect(LookInitials.of('Ana de la Cruz'), 'AC');
      expect(LookInitials.of('  '), '?');
    });

    testWidgets('the one you read, then everyone by how much there is',
        (t) async {
      await _pump(t, const CreatorsScreen());
      expect(find.text('You’re reading'), findsOneWidget);
      expect(find.text('Ines Calder'), findsOneWidget);
      expect(find.text('4 read, 2 series'), findsOneWidget);
      expect(t.getTopLeft(find.text('Zoe')).dy,
          lessThan(t.getTopLeft(find.text('Tomas Reyk')).dy));
      // The same role in two spellings is one, once.
      expect(find.text('Penciller, cover'), findsOneWidget);

      await _tap(t, find.text('Artists'));
      expect(find.text('Zoe'), findsNothing);
      expect(find.text('Tomas Reyk'), findsOneWidget);
      await _tap(t, find.text('All'));
      await t.ensureVisible(find.text('Most series'));
      await _tap(t, find.text('Most series'));
      expect(find.text('A to Z'), findsOneWidget);
      expect(t.getTopLeft(find.text('Tomas Reyk')).dy,
          lessThan(t.getTopLeft(find.text('Zoe')).dy));
      await _close(t);
    });

    testWidgets('search finds the one on top too', (t) async {
      await _pump(t, const CreatorsScreen());
      await _tap(t, find.byIcon(Icons.search_rounded));
      await t.enterText(find.byType(TextField), 'ines');
      await _wait(t);
      expect(find.text('Ines Calder'), findsOneWidget);
      expect(find.text('You’re reading'), findsNothing);
      await t.enterText(find.byType(TextField), 'nobody');
      await _wait(t);
      expect(find.text('Nobody by that name'), findsOneWidget);
      await _close(t);
    });

    testWidgets('an iPad opens them beside the list', (t) async {
      await _pump(t, const CreatorsScreen(), size: const Size(1194, 834));
      await _tap(t, find.text('Zoe'));
      expect(find.byType(LookCreatorPage), findsOneWidget);
      expect(find.text('Creators'), findsOneWidget);
      await _tap(t, find.byIcon(Icons.close_rounded));
      expect(find.byType(LookCreatorPage), findsNothing);
      await _close(t);
    });

    testWidgets('a creator: everything, one role, and what is not here',
        (t) async {
      await _pump(
          t, const CreatorDetailScreen(creatorId: 1, name: 'Ines Calder'));
      expect(find.text('Writer, cover, 2011 to 2015'), findsOneWidget);
      expect(find.text('Moth Season'), findsOneWidget);
      expect(find.text('All here'), findsOneWidget);
      expect(find.text('7 of 12'), findsOneWidget);
      // In its empty frame and under it.
      expect(find.text('Cold Harvest'), findsNWidgets(2));
      await _tap(t, find.text('Covers'));
      expect(find.text('Moth Season'), findsNothing);
      expect(find.text('Moth Season Extra'), findsOneWidget);
      await _tap(t, find.text('All'));
      await _tap(t, find.text('1 issue by them'));
      expect(find.text('Not in your Library'), findsOneWidget);
      expect(find.text('A farm on the edge of the ice.'), findsOneWidget);
      await _close(t);
    });

    testWidgets('with no id: what is here, and why that is all', (t) async {
      await _pump(
          t, const CreatorDetailScreen(creatorId: 0, name: 'Ines Calder'));
      expect(find.text('Series s1'), findsOneWidget);
      expect(find.textContaining('The full list'), findsOneWidget);
      expect(find.text('in all'), findsNothing);
      await _close(t);
    });
  });

  group('Story arcs', () {
    test('names and sizes', () {
      expect(lookArcName('"Avengers" One World'), 'Avengers: One World');
      expect(lookArcName('"Batman"'), 'Batman');
      expect(lookArcName(' Gang War '), 'Gang War');
    });

    testWidgets('in progress first, with what is next', (t) async {
      await _pump(t, const ArcsScreen(),
          arcs: [
            _arc('a', 'High Water', 9, total: 9, read: 2),
            _arc('b', '"Ironwood" Burning', 31, total: 31),
            _arc('c', 'Return to Sender', 22, total: 24),
          ],
          issues: _issues(9));
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('Next: Tidewall #3'), findsOneWidget);
      expect(find.text('2 of 9'), findsOneWidget);
      expect(find.text('Ironwood: Burning'), findsOneWidget);
      expect(find.text('31 issues, all here, 2023 to 2025'), findsOneWidget);
      expect(
          find.text('22 of 24 issues here, 2023 to 2025'), findsOneWidget);

      await _tap(t, find.byIcon(Icons.search_rounded));
      await t.enterText(find.byType(TextField), 'iron');
      await _wait(t);
      expect(find.text('1 found'), findsOneWidget);
      expect(find.text('High Water'), findsNothing);
      await _close(t);
    });

    testWidgets('none yet', (t) async {
      await _pump(t, const ArcsScreen());
      expect(find.text('No arcs yet'), findsOneWidget);
      await _tap(t, find.text('New reading order'));
      expect(find.byType(ArcEditorScreen), findsOneWidget);
      await _close(t);
    });

    testWidgets('a long order opens around where you are', (t) async {
      await _pump(
          t,
          ArcDetailScreen(
              arc: _arc('a', 'High Water', 40, total: 42, read: 25)),
          size: const Size(834, 2400),
          issues: _issues(40, read: 25));
      expect(find.text('Read Tidewall #26'), findsOneWidget);
      expect(find.text('25 of 40 read'), findsOneWidget);
      expect(find.text('2 are missing'), findsOneWidget);
      expect(find.text('21 to 40 of 40'), findsOneWidget);
      expect(find.text('Tidewall #1'), findsNothing);
      expect(find.text('Next'), findsOneWidget);
      // Not one of yours, so there is nothing to edit.
      expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
      await t.scrollUntilVisible(find.text('Show all 40 issues'), 300,
          scrollable: find.byType(Scrollable).first);
      await _tap(t, find.text('Show all 40 issues'));
      expect(find.text('Show all 40 issues'), findsNothing);
      await _close(t);
    });

    testWidgets('your own can be edited and deleted', (t) async {
      final actions = _Arcs();
      await _pump(
          t,
          ArcDetailScreen(arc: _arc('a', 'Mine', 3, source: 'user')),
          issues: _issues(3),
          actions: actions);
      await _tap(t, find.byIcon(Icons.more_horiz_rounded));
      await _tap(t, find.text('Edit reading order'));
      expect(find.text('3 issues'), findsOneWidget);
      expect(find.text('1. Tidewall (2024) #1'), findsOneWidget);
      await _tap(t, find.byIcon(Icons.arrow_back_ios_new_rounded).last);

      await _tap(t, find.byIcon(Icons.more_horiz_rounded));
      await _tap(t, find.text('Delete'));
      expect(find.text('Delete Mine?'), findsOneWidget);
      expect(actions.did, isEmpty);
      await _tap(t, find.text('Delete'));
      expect(actions.did, ['delete a']);
      await _close(t);
    });

    testWidgets('paste a list: what is found goes in, the rest is named',
        (t) async {
      final db = MirrorDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await t.runAsync(() => db.applySync(SyncResponse(
            serverTime: 0,
            series: [
              {
                'id': 'ult', 'name': 'Ultimates (2024)', 'folder_path': '/p',
                'updated_at': '',
                'issues': [
                  for (final n in ['18', '19'])
                    {'id': 'u$n', 'name': 'U $n', 'number': n, 'status': 'unread'}
                ],
              }
            ],
            progress: const [],
            seriesIds: const ['ult'],
            progressIds: const [],
          )));
      final actions = _Arcs();
      await _pump(t, const ArcEditorScreen(), actions: actions, db: db);
      await t.enterText(find.byType(TextField), 'Endgame');
      await _wait(t);
      await _tap(t, find.text('Save'));
      expect(actions.did, isEmpty, reason: 'there is nothing in it yet');

      await _tap(t, find.text('Paste list'));
      await t.enterText(find.byType(TextField).last, 'Ultimates #19\n\nNope #9');
      await _wait(t);
      await _tap(t, find.text('Add 2 issues'));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await _wait(t);
      expect(find.text('1. Ultimates (2024) #19'), findsOneWidget);
      expect(find.text('Nope #9'), findsOneWidget);
      expect(find.text('Not in your Library'), findsOneWidget);
      await _tap(t, find.byIcon(Icons.close_rounded));
      expect(find.text('Nope #9'), findsNothing);

      await _tap(t, find.text('Add issue'));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await _wait(t);
      await t.enterText(find.byType(TextField).last, 'ult 18');
      await _wait(t);
      await _tap(t, find.text('Ultimates (2024) #18'));
      await _tap(t, find.text('Save'));
      expect(actions.did, ['save Endgame u19 u18']);
      await _close(t);
    });
  });

  group('Review', () {
    testWidgets('right, then the next one', (t) async {
      final api = _Api()..queue = [_guess('1'), _guess('2')];
      await _pump(t, const ReviewScreen(), api: api);
      expect(find.text('1 of 2'), findsOneWidget);
      expect(find.text('Folder 1'), findsOneWidget);
      expect(find.text('Two Ravens, 2024, 5 issues'), findsOneWidget);
      await _tap(t, find.text('Right'));
      expect(api.did, ['right 1']);
      expect(find.text('Guess 2'), findsOneWidget);
      await _tap(t, find.text('Don’t match this one'));
      expect(api.did, ['right 1', 'dont 2']);
      expect(find.text('All caught up'), findsOneWidget);
      await _tap(t, find.text('Back to Library'));
      expect(
          ProviderScope.containerOf(t.element(find.byType(ReviewScreen)))
              .read(navigationProvider),
          NavDestination.library);
      await _close(t);
    });

    testWidgets('no guess: searching is the button', (t) async {
      final api = _Api()..queue = [_guess('1', guess: false)];
      await _pump(t, const ReviewScreen(), api: api);
      expect(find.text('Right'), findsNothing);
      expect(find.text('No guess'), findsOneWidget);
      await _tap(t, find.text('Search'));
      expect(find.text('Hit 1'), findsOneWidget);
      expect(find.text('Hit 2'), findsNothing);
      await _tap(t, find.text('GCD, 1'));
      await _tap(t, find.text('Hit 2'));
      expect(api.did, ['pin 2 1']);
      await _close(t);
    });

    testWidgets('a collection can be right', (t) async {
      final api = _Api()..queue = [_guess('1', collection: true)];
      await _pump(t, const ReviewScreen(), api: api);
      expect(find.text('A collection'), findsOneWidget);
      await _tap(t, find.text('Right'));
      expect(api.did, ['right 1']);
      await _close(t);
    });

    testWidgets('no answer, then one', (t) async {
      final api = _Api()..down = StateError('x');
      await _pump(t, const ReviewScreen(), api: api);
      expect(find.text('No answer'), findsOneWidget);
      expect(find.text('Couldn\'t reach the server.'), findsOneWidget);
      api.down = null;
      await _tap(t, find.text('Try again'));
      expect(find.text('All caught up'), findsOneWidget);
      await _close(t);
    });
  });

  group('Remote', () {
    const at = RemoteSnapshot(
        comicId: 'c1',
        series: 'Moth Season #4',
        page: 13,
        totalPages: 28,
        bookmarked: false,
        hasNextIssue: false,
        readingMode: 'page');

    testWidgets('turns pages, bookmarks, and jumps', (t) async {
      final h = t.ensureSemantics();
      final remote = _Remote();
      await _pump(t, const RemoteScreen(), remote: remote, snapshot: at);
      expect(find.text('Page 14 of 28'), findsOneWidget);
      expect(find.text('Reconnecting…'), findsNothing);
      await _tap(t, find.text('Next'));
      await _tap(t, find.text('Back'));
      await _tap(t, find.text('Bookmark'));
      await _tap(t, find.text('Next issue'));
      expect(remote.did, ['next', 'prev', 'bookmark'],
          reason: 'there is no next issue');
      await t.drag(find.byType(Slider), const Offset(300, 0));
      await _wait(t);
      expect(remote.did.last, 'goto 27');
      expect(_label('^Next page'), findsOneWidget);
      h.dispose();
      await _close(t);
    });

    testWidgets('says when the line is down, and when it scrolls', (t) async {
      await _pump(t, const RemoteScreen(),
          connected: false,
          snapshot: const RemoteSnapshot(
              comicId: 'c1',
              series: 'Moth Season #4',
              page: 0,
              totalPages: 28,
              bookmarked: true,
              hasNextIssue: true,
              readingMode: 'scroll'));
      expect(find.text('Reconnecting…'), findsOneWidget);
      expect(find.textContaining('scrolling'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      expect(find.text('Bookmarked'), findsOneWidget);
      await _close(t);
    });

    testWidgets('nothing open', (t) async {
      await _pump(t, const RemoteScreen());
      expect(find.text('No iPad reading'), findsOneWidget);
      await _close(t);
    });
  });

  testWidgets('recap and logs open', (t) async {
    await _pump(t, const RecapScreen(seriesId: 's1'));
    expect(find.text('Previously on…'), findsOneWidget);
    await _close(t);
    AppLogger.instance.sync(
        level: LogLevel.error, message: 'It broke', context: {'why': 'rain'});
    await _pump(t, const LogViewerScreen());
    await _tap(t, find.text('It broke').first);
    expect(find.text('why: rain'), findsOneWidget);
    await _close(t);
  });

  // Every page at the sizes and text sizes it has to survive.
  final pages = <String, Widget>{
    'creators': const CreatorsScreen(),
    'creator': const CreatorDetailScreen(creatorId: 1, name: 'Ines Calder'),
    'arcs': const ArcsScreen(),
    'arc': ArcDetailScreen(
        arc: _arc('a', 'High Water', 9, total: 11, read: 2, source: 'user')),
    'editor': ArcEditorScreen(
        arcId: 'a', initialName: 'Mine', initialIssues: _issues(9)),
    'review': const ReviewScreen(),
    'remote': const RemoteScreen(),
    'recap': const RecapScreen(seriesId: 's1'),
    'logs': const LogViewerScreen(),
  };
  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final (what, size, text) in const [
      ('small phone', Size(320, 568), 1.0),
      ('large text', _phone, 2.6),
      ('phone on its side', Size(700, 360), 1.0),
      ('iPad upright', Size(834, 1194), 1.0),
      ('iPad on its side', Size(1194, 834), 1.4),
    ]) {
      testWidgets('$name fits: $what', (t) async {
        await _pump(t, page,
            size: size,
            text: text,
            api: _Api()..queue = [_guess('1')],
            arcs: [
              _arc('a', 'High Water', 9, total: 9, read: 2),
              _arc('b', 'A Very Long Name for an Event That Went On', 31),
            ],
            issues: _issues(9),
            snapshot: const RemoteSnapshot(
                comicId: 'c1',
                series: 'A Fairly Long Series Name (2024) #4',
                page: 3,
                totalPages: 28,
                bookmarked: true,
                hasNextIssue: true,
                readingMode: 'page'));
        expect(t.takeException(), isNull);
        await _close(t);
      });
    }
  }
}
