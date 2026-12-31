import 'package:comic_reader_app/services/comicvine_key.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Future<VineAnswer> said(int status, String body) => checkComicVineKey(
      MockClient((_) async => http.Response(body, status)), 'k');

  test('tells a refused key from one that works and from no answer', () async {
    expect(await said(200, '{"status_code":1,"results":[]}'), VineAnswer.accepted);
    expect(await said(401, '{"status_code":100}'), VineAnswer.refused);
    expect(await said(200, '{"status_code":100}'), VineAnswer.refused);
    // Over the hour's limit: a key it knows.
    expect(await said(420, ''), VineAnswer.accepted);
    expect(await said(429, ''), VineAnswer.accepted);
    expect(await said(200, '{"status_code":107}'), VineAnswer.accepted);
    expect(await said(503, ''), VineAnswer.none);
    expect(await said(200, '<html>Sign in to the hotel</html>'), VineAnswer.none);
  });

  test('a slow or failed request is no answer, and the key is never logged',
      () async {
    final log = <String?>[];
    final before = debugPrint;
    debugPrint = (s, {wrapWidth}) => log.add(s);
    addTearDown(() => debugPrint = before);
    expect(
        await checkComicVineKey(
            MockClient((r) async => throw http.ClientException('x', r.url)), 'k'),
        VineAnswer.none);
    expect(
        await checkComicVineKey(
            MockClient((_) => Future.delayed(
                const Duration(seconds: 1), () => http.Response('', 200))),
            'k',
            limit: const Duration(milliseconds: 5)),
        VineAnswer.none);
    expect(log, isEmpty);
  });
}
