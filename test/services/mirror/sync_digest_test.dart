import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/mirror/sync_engine.dart';
import 'package:comic_reader_app/services/sync_queue.dart';

/// `GET /sync?ids=digest`: the id lists come only when the mirror has other ids.
void main() {
  late MirrorDatabase db;
  late Directory dir;
  late SyncQueue queue;
  late SyncEngine engine;
  final asked = <String>[];

  // What the server has. `news` goes out once, as changes do.
  late Set<String> places;
  late Set<String> news;
  late bool knowsDigests;

  setUp(() async {
    await AppLogger.init(logDirFactory: () async => null);
    db = MirrorDatabase(NativeDatabase.memory());
    dir = Directory.systemTemp.createTempSync('sync_digest_test_');
    queue = SyncQueue(queuePath: '${dir.path}/queue.json');
    asked.clear();
    places = {};
    news = {};
    knowsDigests = true;
    final web = MockClient((req) async {
      if (req.url.path != '/sync') return http.Response('no', 500);
      asked.add(req.url.query);
      final digest = knowsDigests && req.url.queryParameters['ids'] == 'digest';
      return http.Response(
          jsonEncode({
            'server_time': 5000,
            'series': [],
            'progress': [
              for (final id in news.intersection(places))
                {'comic_id': id, 'current_page': 2, 'total_pages': 20, 'updated_at': ''},
            ],
            'queues': [],
            'arcs': [],
            if (digest)
              'id_digests': {
                'series': idDigest([]),
                'progress': idDigest(places),
                'queues': idDigest([]),
                'arcs': idDigest([]),
              }
            else ...{
              'series_ids': [],
              'progress_ids': [...places],
              'queue_ids': [],
              'arc_ids': [],
            },
          }),
          200);
    });
    engine = SyncEngine(
        db: db,
        client: ApiClient(baseUrl: 'http://t', deviceId: 'd', httpClient: web),
        queue: queue);
  });
  tearDown(() async {
    AppLogger.resetForTest();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<Set<String>> mirrored() async =>
      {for (final p in await db.select(db.progressRows).get()) p.comicId};

  // LCS has the same test: change both or neither.
  test('the digest is the one LCS makes', () {
    expect(idDigest(['b', 'a_', 'aB', 'a-']), '3b7c33a23e9db114934db89fe9ec4536');
    expect(idDigest([]), 'e3b0c44298fc1c149afbf4c8996fb924');
  });

  test('one request when nothing is gone, and nothing is deleted', () async {
    places = news = {'a', 'b'};
    await engine.sync();
    news = {};
    await engine.sync();
    expect(asked, ['since=0&ids=digest', 'since=5000&ids=digest']);
    expect(await mirrored(), {'a', 'b'});
  });

  test('a place that is gone from the server goes here too', () async {
    places = news = {'a', 'b'};
    await engine.sync();
    asked.clear();
    places = {'a'};
    news = {};
    await engine.sync();
    expect(asked, ['since=5000&ids=digest', 'since=5000']);
    expect(await mirrored(), {'a'});
  });

  test('a place not sent yet stays, though the server has none', () async {
    places = news = {'a'};
    await db.saveProgressLocal(comicId: 'mine', currentPage: 9, totalPages: 20);
    await queue.enqueue({
      'type': 'progress',
      'payload': {'comic_id': 'mine', 'current_page': 9, 'total_pages': 20},
    });
    await engine.sync(); // the PUT gets a 500
    expect(await mirrored(), {'a', 'mine'});
  });

  test('an older LCS sends the lists, and they count', () async {
    knowsDigests = false;
    places = news = {'a', 'b'};
    await engine.sync();
    places = {'b'};
    await engine.sync();
    expect(asked, hasLength(2));
    expect(await mirrored(), {'b'});
  });
}
