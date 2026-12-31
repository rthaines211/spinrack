import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/server_actions.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/lcs_identity.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = '0123456789abcdef0123456789abcdef';

/// An LCS with one series, answering at an address of its own.
Future<HttpServer> _lcs({String? id = _id, int health = 200}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) {
    final res = req.response;
    if (req.uri.path == '/healthz') {
      res.statusCode = health;
      res.write('ok\nversion: 1.3.0\n${id == null ? '' : 'server_id: $id\n'}');
    } else {
      res.write(jsonEncode({
        'server_id': ?id,
        'server_time': 1000,
        'series': [
          if (req.uri.queryParameters['since'] == '0')
            {
              'id': 's1',
              'name': 'Saga',
              'folder_path': 'Saga',
              'updated_at': '2026-12-01T00:00:00Z',
              'issues': [],
            }
        ],
        'progress': [],
        'series_ids': ['s1'],
        'progress_ids': [],
      }));
    }
    res.close();
  });
  addTearDown(() => server.close(force: true));
  return server;
}

String _url(HttpServer s) => 'http://127.0.0.1:${s.port}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    HttpOverrides.global = null;
    await AppLogger.init(logDirFactory: () async => null);
  });

  test('healthz says which LCS it is, also with a folder away', () async {
    expect(await fetchLcsId(_url(await _lcs())), _id);
    expect(await fetchLcsId(_url(await _lcs(health: 503))), _id);
    expect(await fetchLcsId(_url(await _lcs(id: null))), isNull);
    final gone = await _lcs();
    final address = _url(gone);
    await gone.close(force: true);
    expect(await fetchLcsId(address), isNull);
  });

  test('a sync learns the id; at a new address the library stays', () async {
    final docs = Directory.systemTemp.createTempSync('lcs_id_');
    addTearDown(() => docs.deleteSync(recursive: true));
    final old = await _lcs();
    final source = ServerSource(
        id: 'mine',
        name: 'My Server',
        type: SourceType.custom,
        baseUrl: _url(old),
        authType: AuthType.none,
        isDefault: true);
    SharedPreferences.setMockInitialValues({
      'server_sources': jsonEncode([source.toJson()]),
      'active_source_id': 'mine',
    });
    final prefs = await SharedPreferences.getInstance();
    final db = MirrorDatabase(NativeDatabase.memory());
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      sourceCredentialsProvider.overrideWithValue(const {
        'mine': (password: null, apiKey: null, catalogPath: null),
      }),
      docsDirProvider.overrideWith((_) async => docs.path),
      mirrorDbProvider.overrideWithValue(db),
      syncQueueProvider
          .overrideWithValue(SyncQueue(queuePath: '${docs.path}/q.json')),
    ]);
    addTearDown(db.close);
    addTearDown(c.dispose);
    await c.read(docsDirProvider.future);
    final before = c.read(apiClientProvider);
    await c.read(syncEngineProvider)!.sync();
    expect(prefs.getString(lcsIdKey('mine')), _id);
    // Learning it must not restart what reads the source.
    expect(c.read(apiClientProvider), same(before));

    await old.close(force: true);
    final now = source.copyWith(baseUrl: _url(await _lcs()));
    await c.read(serverActionsProvider).save(old: source, found: now);
    expect(c.read(activeSourceProvider).id, 'mine');
    await c.read(syncEngineProvider)!.sync();
    expect(await db.allSeriesIds(), {'s1'});
    expect(c.read(sourceListProvider).single.baseUrl, now.baseUrl);
  });
}
