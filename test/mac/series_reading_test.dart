/// The direction and the stars of a series, kept in LCS (tasks 590 and 722).
library;

import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/library_filter.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/series_reading.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/series_direction_provider.dart';
import 'package:comic_reader_app/providers/series_reading_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/mirror/library_view.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/desktop_series_detail_test.dart' show pumpDetail, series;

void main() {
  late Directory tmp;
  late MirrorDatabase db;
  late SyncQueue queue;
  late List<http.Request> asked;
  late bool online;
  late List<Map<String, dynamic>> fromLcs;

  setUp(() async {
    isMac = seriesReadingInLcs = true;
    online = true;
    asked = [];
    fromLcs = [];
    await AppLogger.init(logDirFactory: () async => null);
    tmp = Directory.systemTemp.createTempSync('series_reading');
    db = MirrorDatabase(NativeDatabase.memory());
    queue = SyncQueue(queuePath: '${tmp.path}/queue.json');
  });
  tearDown(() async {
    isMac = seriesReadingInLcs = false;
    AppLogger.resetForTest();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  ApiClient client() => ApiClient(
      baseUrl: 'http://x',
      deviceId: 't',
      httpClient: MockClient((q) async {
        asked.add(q);
        if (!online) throw const SocketException('off');
        if (q.url.path != '/sync') return http.Response('{}', 200);
        return http.Response(
            jsonEncode({
              'server_time': 100,
              'series': [
                for (final id in ['a', 'b'])
                  {
                    'id': id, 'name': id, 'folder_path': '/c/$id', //
                    'cover_url': '', 'issue_count': 0, 'issues': <Object>[],
                    'updated_at': '2026-01-01T00:00:00Z',
                  },
              ],
              'progress': <Object>[],
              'series_ids': ['a', 'b'],
              'progress_ids': <Object>[],
              'series_reading': fromLcs,
            }),
            200);
      }));

  Future<ProviderContainer> container([Map<String, String> kept = const {}]) async {
    SharedPreferences.setMockInitialValues(
        {if (kept.isNotEmpty) 'reader_series_direction': jsonEncode(kept)});
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
      mirrorDbProvider.overrideWithValue(db),
      apiClientProvider.overrideWithValue(client()),
      syncQueueProvider.overrideWithValue(queue),
    ]);
    addTearDown(c.dispose);
    c.listen(seriesDirectionProvider, (_, _) {});
    c.listen(seriesStarsProvider, (_, _) {});
    await c.read(seriesReadingProvider.future);
    return c;
  }

  Map<String, dynamic> body(http.Request q) =>
      jsonDecode(q.body) as Map<String, dynamic>;
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  test('stars show at once and go to LCS', () async {
    final c = await container();
    await setSeriesReading(c, ['a'], stars: 4);
    await settle();
    expect(c.read(seriesStarsProvider), {'a': 4});
    expect(asked.single.url.path, '/library/a/reading');
    expect(body(asked.single), {'stars': 4, 'at': isA<int>()});
    await setSeriesReading(c, ['a'], stars: 0);
    await settle();
    expect(c.read(seriesStarsProvider), isEmpty);
  });

  test('offline they wait, keep their time, and a sync leaves them', () async {
    final c = await container();
    online = false;
    await setSeriesReading(c, ['a'], stars: 4);
    final at = body(asked.single)['at'];
    expect((await queue.readAll()).single['payload'],
        {'series_id': 'a', 'stars': 4, 'at': at});
    online = true;
    asked.clear();
    await c.read(syncEngineProvider)!.sync(force: true);
    expect(asked.first.url.path, '/library/a/reading');
    expect(body(asked.first), {'stars': 4, 'at': at});
    expect(await queue.readAll(), isEmpty);
    await settle();
    expect(c.read(seriesStarsProvider), {'a': 4});
  });

  test('what another device chose comes with a sync, all of it the first time',
      () async {
    await db.setSyncState('last_server_time', '50');
    final c = await container();
    fromLcs = [
      {'series_id': 'a', 'direction': 'rtl', 'stars': 2},
    ];
    await c.read(syncEngineProvider)!.sync(force: true);
    await settle();
    expect(asked.single.url.queryParameters,
        {'since': '50', 'with': 'reading', 'reading_since': '0'});
    expect(c.read(seriesDirectionProvider), {'a': 'rtl'});
    expect(c.read(seriesStarsProvider), {'a': 2});
    asked.clear();
    await c.read(syncEngineProvider)!.sync(force: true);
    expect(asked.single.url.queryParameters['reading_since'], '100');
  });

  test('directions this Mac had go to LCS once, as the oldest', () async {
    final c = await container({'a': 'rtl', 'b': 'rtl', 'gone': 'rtl'});
    fromLcs = [
      {'series_id': 'b', 'direction': 'ltr', 'stars': 0},
    ];
    await c.read(syncEngineProvider)!.sync(force: true);
    await settle();
    final puts = [for (final q in asked) if (q.method == 'PUT') q];
    expect(puts.single.url.path, '/library/a/reading');
    expect(body(puts.single), {'direction': 'rtl', 'at': 946684800000});
    expect(c.read(seriesDirectionProvider),
        {'a': 'rtl', 'b': 'ltr', 'gone': 'rtl'});
    asked.clear();
    await c.read(syncEngineProvider)!.sync(force: true);
    expect(asked, hasLength(1));
  });

  test('a picked direction goes to LCS; a book\'s own stays here', () async {
    final c = await container();
    await c.read(seriesDirectionProvider.notifier).set('a', 'rtl', picked: false);
    expect(asked, isEmpty);
    await c.read(seriesDirectionProvider.notifier).set('a', 'ltr');
    await settle();
    expect(body(asked.single)['direction'], 'ltr');
    expect(c.read(seriesDirectionProvider), {'a': 'ltr'});
  });

  test('the iPad asks LCS for none of it yet', () async {
    isMac = false;
    final api = client();
    await api.fetchSync(since: 5);
    expect(asked.single.url.query, 'since=5');
  });

  test('sorted by stars, the ones without any come last both ways', () {
    final all = [
      for (final n in ['A', 'B', 'C', 'D'])
        MirrorSeries(
            series: Series.fromJson({'id': n, 'name': n, 'cover_url': ''})),
    ];
    String order(String way, Map<String, int> stars) => applyLibraryFilter(
            all, LibraryFilter(sort: 'stars', order: way), stars: stars)
        .map((s) => s.id)
        .join();
    expect(order('desc', {'B': 2, 'D': 5}), 'DBAC');
    expect(order('asc', {'B': 2, 'D': 5}), 'BDAC');
    expect(order('asc', {'B': 2, 'A': 1}), 'ABCD', reason: 'not the order kept');
  });

  testWidgets('a click on a star gives that many, the same one takes them away',
      (t) async {
    final h = t.ensureSemantics();
    final given = <int>[];
    await pumpDetail(t, series(const []), extra: [
      seriesReadingProvider.overrideWith((ref) =>
          Stream.value(const {'s1': SeriesReading(stars: 3)})),
      mirrorDbProvider.overrideWithValue(db),
      apiClientProvider.overrideWithValue(_Stars(given)),
    ]);
    await t.pump();
    expect(find.bySemanticsLabel('Take 3 stars away'), findsOneWidget);
    await t.runAsync(() async {
      await t.tap(find.bySemanticsLabel('5 stars'));
      await t.tap(find.bySemanticsLabel('Take 3 stars away'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(given, [5, 0]);
    h.dispose();
  });
}

class _Stars extends ApiClient {
  _Stars(this.given) : super(baseUrl: 'http://x', deviceId: 't');
  final List<int> given;
  @override
  Future<void> putSeriesReading(String seriesId,
          {String? direction, int? stars, required int at}) async =>
      given.add(stars!);
}
