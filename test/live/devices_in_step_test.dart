import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/models/reading_queue.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/mirror/sync_engine.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

String idOf(String path) => base64Url.encode(utf8.encode(path)).replaceAll('=', '');

class Device {
  final MirrorDatabase db = MirrorDatabase(NativeDatabase.memory());
  final SyncQueue outbox;
  final ApiClient online;
  final moved = <Map<String, String>>[];
  late final SyncEngine engine;
  late final QueueActions queues;

  Device(String url, String name, Directory tmp)
      : outbox = SyncQueue(queuePath: '${tmp.path}/$name.json'),
        online = ApiClient(baseUrl: url, deviceId: name) {
    engine = SyncEngine(db: db, client: online, queue: outbox,
        onMoved: (comics, _) async => moved.add(comics));
    queues = QueueActions(db: db, outbox: outbox, syncEngine: null); // offline
  }

  Future<ReadingQueue> queue(String id) async =>
      (await db.watchQueues().first).firstWhere((q) => q.id == id, orElse: () => throw StateError('no queue: ${StackTrace.current.toString().split('\n').where((l) => l.contains('main.<')).map((l) => l.split('test.dart').last)}'));
  Future<int?> page(String id) async =>
      (await db.select(db.progressRows).get()).where((p) => p.comicId == id).firstOrNull?.currentPage;
}

// Against a real LCS: LCS_BIN=<gutter-server built from roadmap-next> flutter test test/live
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory tmp;
  late Process lcs;
  late String url;

  Future<void> start() async {
    lcs = await Process.start(Platform.environment['LCS_BIN']!, ['-config', '${tmp.path}/config.yaml'],
        environment: {'GUTTER_AUTH': 'off'}, workingDirectory: tmp.path);
    final log = File('${tmp.path}/log').openWrite(mode: FileMode.append);
    lcs.stdout.listen(log.add);
    lcs.stderr.listen(log.add);
    final c = HttpClient();
    for (var i = 0; i < 100; i++) {
      try {
        final r = await (await c.getUrl(Uri.parse('$url/healthz'))).close();
        await r.drain<void>();
        if (r.statusCode == 200) return;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    fail('LCS did not start: ${File('${tmp.path}/log').readAsStringSync()}');
  }

  setUp(() async {
    if (Platform.environment['LCS_BIN'] == null) return;
    HttpOverrides.global = null;
    tmp = Directory.systemTemp.createTempSync('instep');
    await AppLogger.init(logDirFactory: () async => null);
    for (final s in ['Alpha', 'Beta', 'Gamma', 'Delta', 'Eps']) {
      Directory('${tmp.path}/lib/$s').createSync(recursive: true);
      File('${tmp.path}/p.jpg').writeAsBytesSync(List.filled(200, 7));
      for (final n in ['001', '002']) {
        Process.runSync('zip', ['-q', '-j', '${tmp.path}/lib/$s/$s $n.cbz', '${tmp.path}/p.jpg']);
      }
    }
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final port = s.port;
    await s.close();
    url = 'http://127.0.0.1:$port';
    File('${tmp.path}/config.yaml').writeAsStringSync(
        'port: $port\ncomic_dirs:\n  - ${tmp.path}/lib\ndb_path: ${tmp.path}/lcs.db\ncover_dir: ${tmp.path}/covers\n');
    await start();
  });
  tearDown(() async {
    lcs.kill();
    await lcs.exitCode;
    tmp.deleteSync(recursive: true);
  });

  Future<void> sync(List<Device> all) async {
    for (final d in all) {
      await d.engine.sync();
    }
  }

  Future<List<int>> marks(Device d, String id) async =>
      [for (final b in await d.db.bookmarksFor(id)) b.pageNum];

  test('bookmarks, lists, renames and a restored copy', () async {
    final a = Device(url, 'a', tmp), b = Device(url, 'b', tmp);
    // Here before LCS shared them.
    final c1 = idOf('Alpha/Alpha 001.cbz'), c2 = idOf('Beta/Beta 001.cbz');
    Bookmark mark(int page) => Bookmark(id: '', comicId: '', pageNum: page, createdAt: DateTime.now());
    await a.db.saveBookmark(c1, 3, mark(3));
    await b.db.saveBookmark(c1, 7, mark(7));
    for (var i = 0; i < 50; i++) {
      await a.engine.sync();
      if ((await a.db.allSeriesIds()).length == 5) break;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await sync([b, a]);
    expect(await marks(a, c1), [3, 7]);
    expect(await marks(b, c1), [3, 7]);

    Future<void> change(Device d, int page, bool gone) async {
      await d.db.saveBookmark(c1, page, gone ? null : mark(page));
      await d.outbox.enqueue({'type': 'bookmark', 'payload': {'comic_id': c1, 'page_num': page, 'note': '',
          'at': DateTime.now().millisecondsSinceEpoch, 'gone': gone}});
    }
    await change(a, 3, true);
    await change(b, 9, false);
    await sync([a, b, a]);
    expect(await marks(a, c1), [7, 9]);
    expect(await marks(b, c1), [7, 9]);

    // Collections and smart lists come with a sync, once.
    final id = await a.online.createCollection(name: 'Best', icon: 'x', color: '#fff');
    await a.online.addSeriesToCollection(id, 'gamma');
    await sync([b]);
    final lists = await b.db.watchLists().first;
    expect((lists!['collections'] as List).single['series_ids'], ['gamma']);
    expect((await b.online.fetchSync(since: 1)).lists, isNotNull);
    b.online.listsDigest = lists['digest'] as String;
    expect((await b.online.fetchSync(since: DateTime.now().millisecondsSinceEpoch - 5)).lists, isNull);

    // Three queue edits offline, one on each of two devices and one again.
    final q = await a.queues.create('Next');
    await a.queues.addSeries(await a.queue(q.id), 'alpha');
    await sync([a, b]);
    await a.queues.addSeries(await a.queue(q.id), 'beta');
    await b.queues.addSeries(await b.queue(q.id), 'delta');
    await b.queues.removeSeries(await b.queue(q.id), 'alpha');
    await sync([a, b, a]);
    expect((await a.queue(q.id)).seriesIds, ['beta', 'delta']);
    expect((await b.queue(q.id)).seriesIds, ['beta', 'delta']);

    // A rename on the server: told once, before the mirror shows it.
    await a.online.updateProgress(comicId: c2, currentPage: 0, totalPages: 1);
    await sync([b]);
    expect(await b.page(c2), 0);
    final r = await (await HttpClient().putUrl(Uri.parse('$url/series/beta/rename-folder'))
          ..write(jsonEncode({'name': 'Beta Two'}))).close();
    expect(r.statusCode, 200);
    await sync([b, b, b]);
    final c3 = idOf('Beta Two/Beta 001.cbz');
    expect(b.moved.map((m) => m[c2]).toList(), [c3]);
    expect(await b.page(c3), 0);
    expect(await b.page(c2), null);
    expect((await b.queue(q.id)).seriesIds, ['beta-two', 'delta']);
    await sync([a]);

    // An older copy: what was read, marked and listed since goes back to it.
    lcs.kill();
    await lcs.exitCode;
    final saved = {for (final x in ['', '-wal']) if (File('${tmp.path}/lcs.db$x').existsSync()) x: File('${tmp.path}/lcs.db$x').readAsBytesSync()};
    await start();
    final c4 = idOf('Gamma/Gamma 001.cbz');
    await a.db.saveProgressLocal(comicId: c4, currentPage: 0, totalPages: 1);
    await a.online.updateProgress(comicId: c4, currentPage: 0, totalPages: 1);
    await change(a, 11, false);
    await a.queues.addSeries(await a.queue(q.id), 'eps');
    final q2 = await b.queues.create('Later');
    await sync([a, b, a]);
    lcs.kill();
    await lcs.exitCode;
    for (final x in ['', '-wal', '-shm']) {
      final f = File('${tmp.path}/lcs.db$x');
      if (f.existsSync()) f.deleteSync();
      if (saved[x] != null) f.writeAsBytesSync(saved[x]!);
    }
    await start();
    await sync([a, b]);
    for (final d in [a, b]) {
      expect(await d.page(c4), 0);
      expect(await marks(d, c1), [7, 9, 11]);
      expect((await d.queue(q.id)).seriesIds, ['beta-two', 'delta', 'eps']);
      expect((await d.queue(q2.id)).name, 'Later');
    }
  }, timeout: const Timeout(Duration(minutes: 2)),
      skip: Platform.environment['LCS_BIN'] == null ? 'needs LCS_BIN' : null);
}
