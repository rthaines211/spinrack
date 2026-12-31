import 'dart:async';

import 'package:comic_reader_app/widgets/comicvine_key_dialog.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Answers a key check from memory: takes every key but 'wrong'.
class FakeComicVine {
  /// Nobody answers.
  bool down = false;
  /// Holds an answer back.
  Completer<void>? hold;
  final asked = <Uri>[];

  Override get override => vineHttpProvider.overrideWithValue(() => MockClient((r) async {
        asked.add(r.url);
        await hold?.future;
        if (down) throw http.ClientException('no route', r.url);
        return r.url.queryParameters['api_key'] == 'wrong'
            ? http.Response('{"status_code":100,"error":"Invalid API Key"}', 401)
            : http.Response('{"status_code":1,"results":[]}', 200);
      }));
}
