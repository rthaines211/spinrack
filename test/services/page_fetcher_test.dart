import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:comic_reader_app/services/page_fetcher.dart';

// Servers on plain http: a page is tried again as it is over https.

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('page_fetcher_'));
  tearDown(() {
    HttpFetcher.retryDelay = Duration.zero;
    dir.deleteSync(recursive: true);
  });

  List<PageFile> pages(int n) => [
        for (var i = 0; i < n; i++)
          (url: 'http://s/$i', dest: p.join(dir.path, '$i.jpg'))
      ];

  /// Fetches [files]; [answer] gets the address and how often it was asked.
  Future<Map<String, int>> fetch(List<PageFile> files,
      FutureOr<http.Response> Function(String path, int time) answer) async {
    final asked = <String, int>{};
    final f = HttpFetcher(MockClient((req) async {
      final n = asked[req.url.path] = (asked[req.url.path] ?? 0) + 1;
      return answer(req.url.path, n);
    }));
    await f.start('t', files, const {});
    try {
      await f.wait('t', (_, _) {});
    } catch (e) {
      asked['failed $e'] = 1;
    }
    return asked;
  }

  final ok = http.Response.bytes([1], 200);

  for (final (name, trouble) in <(String, http.Response Function())>[
    ('a dropped connection', () => throw http.ClientException('reset')),
    ('no route', () => throw const SocketException('down')),
    ('no answer in time', () => throw TimeoutException('slow')),
    ('a 503', () => http.Response('', 503)),
    ('a 429', () => http.Response('', 429)),
  ]) {
    test('$name three times on one page does not lose the comic', () async {
      final asked = await fetch(
          pages(3), (path, n) => path == '/1' && n <= 3 ? trouble() : ok);
      expect(asked, {'/0': 1, '/1': 4, '/2': 1});
      expect(dir.listSync(), hasLength(3));
    });
  }

  test('a page that keeps failing gives up after three more tries', () async {
    final asked = await fetch(pages(2), (_, _) => http.Response('', 500));
    expect(asked, {'/0': 4, 'failed Exception: Download failed: 500': 1});
    expect(dir.listSync(), isEmpty);
  });

  for (final status in [401, 403, 404]) {
    test('a $status is final', () async {
      final asked = await fetch(pages(2), (_, _) => http.Response('', status));
      expect(asked, {'/0': 1, 'failed Exception: Download failed: $status': 1});
    });
  }

  test('a whole comic file is tried again too', () async {
    final asked = await fetch(
        [(url: 'http://s/book', dest: p.join(dir.path, wholeFileName))],
        (_, n) => n == 1 ? throw http.ClientException('reset') : ok);
    expect(asked, {'/book': 2});
    expect(File(p.join(dir.path, wholeFileName)).readAsBytesSync(), [1]);
  });

  test('cancelling while it waits to try again stops at once', () async {
    HttpFetcher.retryDelay = const Duration(hours: 1);
    final failed = Completer<void>();
    var asked = 0;
    final f = HttpFetcher(MockClient((_) async {
      asked++;
      scheduleMicrotask(failed.complete);
      return http.Response('', 503);
    }));
    await f.start('t', pages(1), const {});
    final done = expectLater(
        f.wait('t', (_, _) {}), throwsA(isA<DownloadCancelled>()));
    await failed.future;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await f.cancel('t');
    await done.timeout(const Duration(seconds: 5));
    expect(asked, 1);
  });
}
