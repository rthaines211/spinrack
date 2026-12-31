import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/services/source_auth_client.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Map<String, String> seen;
  final client = SourceAuthClient(MockClient((req) async {
    seen = req.headers;
    return http.Response('', 200);
  }));

  tearDown(() => SourceAuthClient.use('', const {}));

  test('adds the source credentials to its own URLs', () async {
    SourceAuthClient.use('http://k:25600/komga', const {'X-API-Key': 'key'});
    await client.get(Uri.parse('http://k:25600/komga/api/v1/books/b/thumbnail'));
    expect(seen['X-API-Key'], 'key');
  });

  test('never sends them to another host, port or path', () async {
    SourceAuthClient.use('http://k:25600/komga', const {'X-API-Key': 'key'});
    for (final url in [
      'http://k.evil:25600/komga/x',
      'http://k:9999/komga/x',
      'https://k:25600/komga/x',
      'http://k:25600/komgax/y',
      'https://images.example.com/cover.jpg',
    ]) {
      await client.get(Uri.parse(url));
      expect(seen.containsKey('X-API-Key'), isFalse, reason: url);
    }
  });

  test('a local source\'s cover and page URLs are its imported page files',
      () async {
    final dir = Directory.systemTemp.createTempSync('auth_local');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pages = Directory('${dir.path}/c1/pages')..createSync(recursive: true);
    File('${pages.path}/1.png').writeAsBytesSync([1]);
    File('${pages.path}/2.jpg').writeAsBytesSync([2, 2]);
    File('${dir.path}/secret.jpg').writeAsBytesSync([9]);
    var network = 0;
    final local = SourceAuthClient(MockClient((_) async {
      network++;
      return http.Response('', 200);
    }));
    SourceAuthClient.use('local:', const {}, localDir: dir.path);

    final cover = await local.get(Uri.parse('local:/comics/c1/cover'));
    expect((cover.statusCode, cover.headers['content-type']), (200, 'image/png'));
    expect(cover.bodyBytes, [1]);
    final page = await local.get(Uri.parse('local:/comics/c1/pages/1'));
    expect(page.headers['content-type'], 'image/jpeg');
    expect(page.bodyBytes, [2, 2]);
    for (final url in [
      'local:/comics/nope/cover',
      'local:/comics/c1/pages/7',
      'local:/comics/..%2F..%2Fsecret/cover',
      'local:/comics/../cover',
      'local:/library/s1/cover',
    ]) {
      expect((await local.get(Uri.parse(url))).statusCode, 404, reason: url);
    }
    expect(network, 0);
    // No local source active: still no network, nothing served.
    SourceAuthClient.use('http://k', const {});
    expect((await local.get(Uri.parse('local:/comics/c1/cover'))).statusCode, 404);
    expect(network, 0);
  });

  group('a second copy on this disk', () {
    const mine = 'http://127.0.0.1:18081/comics/c1/pages/1';
    late _Saves saves;
    late int asked;
    late int status;
    Completer<void>? hold;
    late SourceImageCacheManager cache;

    setUp(() {
      isMac = true;
      saves = _Saves();
      asked = 0;
      status = 200;
      hold = null;
      SourceAuthClient.use('http://127.0.0.1:18081', const {'Authorization': 'x'});
      final client = SourceAuthClient(MockClient((req) async {
        asked++;
        seen = req.headers;
        await hold?.future;
        return http.Response.bytes([1, 2, 3], status);
      }));
      cache = SourceImageCacheManager(
          http: client, config: Config('test', repo: saves,
              fileSystem: MemoryCacheSystem(),
              fileService: HttpFileService(httpClient: client)));
    });
    tearDown(() => isMac = false);

    test("isn't made of what this Mac's own server sends", () async {
      final answer = await cache.getFileStream(mine).single as FileInfo;
      expect(await answer.file.readAsBytes(), [1, 2, 3]);
      expect(seen['Authorization'], 'x');
      expect(await (await cache.getSingleFile(mine)).readAsBytes(), [1, 2, 3]);
      await cache.downloadFile(mine);
      expect(asked, 3);
      expect((saves.asked, saves.saved), (0, 0));
      expect(File(answer.file.path).existsSync(), isFalse);
    });

    test('is only skipped for that server, on the Mac', () {
      expect(SourceImageCacheManager.ownServer(mine), isTrue);
      for (final url in [
        'http://127.0.0.1:9999/comics/c1/pages/1', // another one on this Mac
        'http://192.168.1.20:18081/comics/c1/pages/1',
        'https://images.example.com/1.jpg',
      ]) {
        expect(SourceImageCacheManager.ownServer(url), isFalse, reason: url);
      }
      SourceAuthClient.use('http://192.168.1.20:8081', const {});
      expect(
          SourceImageCacheManager.ownServer('http://192.168.1.20:8081/comics/c1/cover'),
          isFalse);
      SourceAuthClient.use('http://127.0.0.1:18081', const {});
      isMac = false;
      expect(SourceImageCacheManager.ownServer(mine), isFalse);
    });

    test('is still made with any other server', () async {
      await cache.getSingleFile('http://192.168.1.20:18081/comics/c1/pages/1');
      expect(saves.saved, 1);
    });

    test('a page that fails says so, and the next try asks again', () async {
      status = 503;
      await expectLater(cache.getSingleFile(mine),
          throwsA(isA<HttpExceptionWithStatus>()
              .having((e) => e.statusCode, 'status', 503)));
      status = 200;
      expect(await (await cache.getSingleFile(mine)).readAsBytes(), [1, 2, 3]);
    });

    test('one address is fetched once at a time, and ten at once', () async {
      hold = Completer();
      final all = [
        for (var i = 0; i < 25; i++) ...[
          cache.getSingleFile('$mine$i'),
          cache.getSingleFile('$mine$i'),
        ]
      ];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(asked, 10);
      hold!.complete();
      await Future.wait(all);
      expect(asked, 25);
    });

    test('the ones an older LCS made go once', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final old = _Emptied(fails: true);
      await deleteOldPageCopies(prefs, old);
      old.fails = false; // tried again at the next start
      await deleteOldPageCopies(prefs, old);
      await deleteOldPageCopies(prefs, old);
      expect(old.times, 2);
    });
  });
}

/// The package's list of saved files: any use of it is a use of the disk.
class _Saves implements CacheInfoRepository {
  int asked = 0, saved = 0;
  @override
  Future<bool> open() async => true;
  @override
  Future<CacheObject?> get(String key) async {
    asked++;
    return null;
  }

  @override
  Future<void> updateOrInsert(CacheObject cacheObject) async => saved++;

  @override
  Future<List<CacheObject>> getObjectsOverCapacity(int capacity) async => [];
  @override
  Future<List<CacheObject>> getOldObjects(Duration maxAge) async => [];
  @override
  Future<int> deleteAll(Iterable<int> ids) async => 0;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Emptied implements BaseCacheManager {
  _Emptied({required this.fails});
  bool fails;
  int times = 0;
  @override
  Future<void> emptyCache() async {
    times++;
    if (fails) throw const FileSystemException('busy');
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
