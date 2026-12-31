// Smart lists and collections that come back after a delete, and the count
// before a list is saved.
import 'dart:convert';

import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  setUpAll(() async {
    await AppLogger.init(logDirFactory: () async => null);
  });

  late List<http.Request> asked;
  ApiClient client(String answer) {
    asked = [];
    return ApiClient(
      baseUrl: 'http://x',
      deviceId: 'test',
      httpClient: MockClient((r) async {
        asked.add(r);
        // As the server sends it: UTF-8, and a type that doesn't say so.
        return http.Response.bytes(utf8.encode(answer), 200);
      }),
    );
  }

  test('what a delete answers goes back as it came', () async {
    final it = {'id': 3, 'name': 'Étoile 漫画', 'series_ids': ['a', 'b']};
    final c = client(jsonEncode({'status': 'ok', 'deleted': it}));
    final deleted = await c.deleteCollection(3);
    expect(deleted, it);
    await c.restoreCollection(deleted!);
    expect(asked.last.url.path, '/collections/restore');
    expect(jsonDecode(asked.last.body), it);
    await c.restoreSmartFilter((await c.deleteSmartFilter(3))!);
    expect(asked.last.url.path, '/smart-filters/restore');
  });

  test('an older LCS says nothing of what it deleted', () async {
    expect(await client('{"status":"ok"}').deleteCollection(3), isNull);
    expect(await client('').deleteSmartFilter(3), isNull);
  });

  test('counts rules before they are saved', () async {
    final c = client('{"count":12}');
    expect(
        await c.countSmartFilter(const [
          FilterCondition(field: 'publisher', op: 'any_of', value: 'DC | Image')
        ]),
        12);
    expect(jsonDecode(asked.single.body), {
      'conditions': [
        {'field': 'publisher', 'op': 'any_of', 'value': 'DC | Image'}
      ]
    });
  });
}
