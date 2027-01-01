import 'dart:convert';

import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/creator_profile.dart';
import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/device_lock.dart';
import 'package:comic_reader_app/services/local_session_store.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Face ID, answering what the test says.
class FakeLock extends DeviceLock {
  FakeLock([this.answer = UnlockResult.ok]);
  UnlockResult answer;
  final asked = <String>[];
  String unlocksWith = 'Face ID';

  /// Whether leaving the app would cover it now.
  bool covers = false;
  int uncovered = 0;

  @override
  Future<UnlockResult> unlock(String reason) async {
    asked.add(reason);
    return answer;
  }

  @override
  Future<String> name() async => unlocksWith;
  @override
  Future<void> coverWhenLeft(bool on) async => covers = on;
  @override
  Future<void> uncover() async => uncovered++;
}

/// Four series: Saga (Image, Mature), Bone (Fantasy), Monstress (Image) and
/// Akira, each with two issues, the first of them half read.
Future<void> seedLibrary(MirrorDatabase db, {String akiraBy = 'Kodansha'}) =>
    db.applySync(SyncResponse(
      serverTime: 5,
      series: [
        for (final (id, name, publisher, genres, writer) in [
          ('saga', 'Saga', 'Image', ['Fantasy', 'Mature'], 'Brian K. Vaughan'),
          ('bone', 'Bone', 'Cartoon Books', ['Fantasy'], 'Jeff Smith'),
          ('monstress', 'Monstress', 'Image', ['Horror'], 'Marjorie Liu'),
          ('akira', 'Akira', akiraBy, ['SF'], 'Katsuhiro Otomo'),
        ])
          {
            'id': id,
            'name': name,
            'folder_path': '/c/$name',
            'publisher': publisher,
            'genres': genres,
            'writer': writer,
            'issue_count': 2,
            'cover_url': '/series/$id/cover',
            'created_at': '2026-01-0${id.length - 3}T00:00:00Z',
            'updated_at': '2026-01-01T00:00:00Z',
            'issues': [
              for (final n in const [1, 2])
                {
                  'id': '$id-$n',
                  'name': '$name 00$n.cbz',
                  'number': '$n',
                  'cover_url': '/comics/$id-$n/cover',
                  'total_pages': 20,
                },
            ],
          },
      ],
      progress: [
        for (final id in const ['saga', 'bone', 'monstress', 'akira'])
          {
            'comic_id': '$id-1',
            'current_page': 5,
            'total_pages': 20,
            'updated_at': '2026-12-0${id.length - 3}T00:00:00Z',
          },
      ],
      seriesIds: const ['saga', 'bone', 'monstress', 'akira'],
      progressIds: const ['saga-1', 'bone-1', 'monstress-1', 'akira-1'],
      arcs: const [
        {
          'id': 'both',
          'name': 'Both of them',
          'issue_ids': ['saga-1', 'bone-1'],
        },
        {
          'id': 'only',
          'name': 'Only Saga',
          'issue_ids': ['saga-1', 'saga-2'],
        },
        {'id': 'none', 'name': 'Nothing here yet', 'issue_ids': ['x']},
      ],
      arcIds: const ['both', 'only', 'none'],
    ));

/// [n] more series, "Series 000" on, for a Library that takes scrolling.
Future<void> addSeries(MirrorDatabase db, int n) {
  final ids = [for (var i = 0; i < n; i++) 'x$i'];
  return db.applySync(SyncResponse(
    serverTime: 6,
    series: [
      for (final (i, id) in ids.indexed)
        {
          'id': id,
          'name': 'Series ${'$i'.padLeft(3, '0')}',
          'folder_path': '/c/$id',
          'issue_count': 1,
          'cover_url': '',
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
          'issues': const <Map<String, dynamic>>[],
        },
    ],
    progress: const [],
    seriesIds: ['saga', 'bone', 'monstress', 'akira', ...ids],
    progressIds: const ['saga-1', 'bone-1', 'monstress-1', 'akira-1'],
  ));
}

class OnlineNet extends ConnectivityNotifier {
  @override
  bool build() => true;
}

Collection collection(int id, String name, List<String> ids) => Collection(
    id: id,
    name: name,
    seriesIds: ids,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026));

/// A Gutter server that knows [collections] and answers what the lists ask.
class FakeServer extends ApiClient {
  FakeServer() : super(baseUrl: 'http://test', deviceId: 't');
  List<Collection>? collections = const [];
  List<ReadingSession> sessions = const [];
  StatsSummary? stats;

  @override
  Future<List<Collection>> fetchCollections() async =>
      collections ?? (throw Exception('offline'));
  @override
  Future<List<CreatorSummary>> fetchCreators() async => const [
        CreatorSummary(
            id: 1, name: 'Only Saga', roles: ['writer'], seriesIds: ['saga']),
        CreatorSummary(
            id: 2,
            name: 'Two books',
            roles: ['artist'],
            seriesIds: ['saga', 'bone']),
      ];
  // Answered here: a look for http://test on a slow network outlasts the test.
  @override
  Future<List<SmartFilter>> fetchSmartFilters() async => const [];
  @override
  Future<List<Series>> fetchSmartFilterSeries(int id) async => [
        for (final id in const ['saga', 'bone'])
          Series(
              id: id,
              name: id,
              folderPath: '',
              issueCount: 1,
              readCount: 0,
              coverUrl: '',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026)),
      ];
  @override
  Future<ReviewAnswer> fetchReviewQueue() async =>
      (
        count: 2,
        items: [_review('saga'), _review('bone')],
        waiting: 0,
        problem: null,
        setAside: 0,
        matching: null
      );
  @override
  Future<StatsSummary> fetchStatsSummary() async =>
      stats ?? (throw Exception('no stats'));
  @override
  Future<({List<ReadingSession> sessions, int total})> fetchStatsHistory(
          {int page = 1, int limit = 20}) async =>
      (
        sessions: sessions.skip((page - 1) * limit).take(limit).toList(),
        total: sessions.length
      );
}

ReviewItem _review(String id) => ReviewItem(
    seriesId: id,
    name: id,
    state: '',
    localCoverUrl: '',
    guessVolumeId: '',
    guessSource: '',
    guessName: '',
    guessPublisher: '',
    guessYear: '',
    guessIssueCount: 0,
    guessCoverUrl: '');

const komga = ServerSource(
    id: 'k',
    name: 'Komga',
    type: SourceType.komga,
    baseUrl: 'http://komga',
    authType: AuthType.none);
const lcs = ServerSource(
    id: 'g',
    name: 'LCS',
    type: SourceType.custom,
    baseUrl: 'http://lcs',
    authType: AuthType.none);

Map<String, Object> sourcePrefs(List<ServerSource> sources) => {
      'server_sources': jsonEncode([for (final s in sources) s.toJson()]),
      'active_source_id': sources.first.id,
    };

/// A container on the seeded library, with [source] active.
Future<ProviderContainer> lockContainer({
  required MirrorDatabase db,
  FakeLock? lock,
  FakeServer? server,
  List<ServerSource> sources = const [lcs],
  Map<String, Object>? prefs,
  List<dynamic> overrides = const [],
  LocalSessionStore? localSessions,
}) async {
  SharedPreferences.setMockInitialValues(
      {...sourcePrefs(sources), ...?prefs});
  final saved = await SharedPreferences.getInstance();
  final c = ProviderContainer(retry: (_, _) => null, overrides: [
    sharedPrefsProvider.overrideWithValue(saved),
    mirrorDbProvider.overrideWithValue(db),
    deviceLockProvider.overrideWithValue(lock ?? FakeLock()),
    apiClientProvider.overrideWithValue(server ?? FakeServer()),
    syncQueueProvider.overrideWithValue(null),
    localSessionStoreProvider.overrideWithValue(localSessions),
    connectivityProvider.overrideWith(OnlineNet.new),
    ...overrides,
  ]);
  return c;
}

/// Waits until [read] gives what [want] wants, or gives up after a second.
Future<T> eventually<T>(T Function() read, bool Function(T) want) async {
  for (var i = 0; i < 100; i++) {
    final v = read();
    if (want(v)) return v;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  return read();
}
