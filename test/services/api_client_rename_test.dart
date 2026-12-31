import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/api_error.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ApiClient.renameComic validation', () {
    late ApiClient client;

    setUp(() {
      client = ApiClient(baseUrl: 'http://localhost:8080', deviceId: 'test');
    });

    test('rejects names with path separators', () {
      expect(() => client.renameComic('abc', '../etc/passwd'), throwsArgumentError);
      expect(() => client.renameComic('abc', 'foo/bar'), throwsArgumentError);
      expect(() => client.renameComic('abc', 'foo\\bar'), throwsArgumentError);
    });

    test('rejects names with null bytes', () {
      expect(() => client.renameComic('abc', 'foo\x00bar'), throwsArgumentError);
    });

    test('rejects a name that starts with a dot', () {
      expect(() => client.renameComic('abc', '.hidden'), throwsArgumentError);
      expect(() => client.renameComic('abc', '..'), throwsArgumentError);
    });

    test('takes dots inside a name', () async {
      final sent = <String>[];
      final client = ApiClient(
        baseUrl: 'http://x',
        deviceId: 'test',
        httpClient: MockClient((r) async {
          sent.add(r.body);
          return http.Response('{"id":"n","name":"What If... 001.cbz"}', 200);
        }),
      );
      await client.renameComic('abc', 'What If... 001');
      expect(sent.single, '{"name":"What If... 001"}');
    });

    test('rejects empty names', () {
      expect(() => client.renameComic('abc', ''), throwsArgumentError);
    });
  });

  test('a refused rename says why', () {
    String text(int status, String body) =>
        renameErrorText(ApiException(status, body), taken: 'Taken');
    expect(text(503, '{"error":"LCS is scanning your comics."}'),
        'LCS is scanning your comics.');
    expect(text(409, '{"error":"a file with that name already exists"}'),
        'A file with that name already exists');
    expect(text(409, 'conflict'), 'Taken');
    expect(text(502, ''), "The server couldn't rename it");
    expect(renameErrorText(Exception('x')), "Couldn't reach the server");
  });
}
