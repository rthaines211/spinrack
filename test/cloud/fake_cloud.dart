import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Tokens kept in memory.
class MemoryTokens implements CloudTokenStore {
  final kept = <String, String>{};
  @override
  Future<String?> read(String id) async => kept[id];
  @override
  Future<void> write(String id, String token) async => kept[id] = token;
  @override
  Future<void> delete(String id) async => kept.remove(id);
}

typedef FakeFile = ({String id, String rev, Uint8List bytes});

/// Stands in for a cloud, from its published HTTP docs, and is stricter than
/// it: a request the docs don't allow fails the test.
abstract class FakeCloud extends http.BaseClient {
  SourceType get type;

  /// What SpinRack is registered as.
  String get key;
  String get label => type.label;

  /// How the sign-in page's address starts, and where it ends.
  String get signInPage;
  String get redirect;
  String get tokenUrl;
  String get scope;

  /// What the sign-in page must be asked besides.
  Map<String, String> get asked;

  /// Path as shown → file. Folders come from the paths.
  final files = <String, FakeFile>{};
  int pageSize = 2000;
  String email = 'reader@example.com';

  final requests = <http.BaseRequest>[];
  final ranges = <String>[];

  /// The next answers instead of the real ones, one each.
  final next = <http.Response>[];
  bool offline = false;
  bool ignoreRanges = false;

  /// The refresh token that works now, and access tokens that do.
  String? refresh;
  final access = <String>{};
  bool rotate = false;
  int _made = 0;

  ({String challenge, String code})? _pending;

  void add(String path, List<int> bytes, {String? id, String rev = 'r1'}) =>
      files[path] = (
        id:
            id ??
            'id:${sha1.convert(utf8.encode(path)).toString().substring(0, 20)}',
        rev: rev,
        bytes: Uint8List.fromList(bytes),
      );

  void expire() => access.clear();

  /// What this cloud calls the folder at [path].
  String folderId(String path) => path.isEmpty
      ? ''
      : 'id:folder-${sha1.convert(utf8.encode(path.toLowerCase())).toString().substring(0, 12)}';

  /// What the person's browser does: checks the page's address and gives the
  /// address the sign-in ends on.
  Uri approve(Uri page, {bool deny = false}) {
    final q = page.queryParameters;
    need('$page'.startsWith('$signInPage?'), 'page $page');
    need(q['client_id'] == key, 'client_id');
    need(q['response_type'] == 'code', 'response_type');
    need(q['redirect_uri'] == redirect, 'redirect_uri');
    need(q['code_challenge_method'] == 'S256', 'method');
    for (final MapEntry(:key, :value) in asked.entries) {
      need(q[key] == value, key);
    }
    need(q['scope'] == scope, 'scope');
    if (deny) {
      return Uri.parse('$redirect?error=access_denied&state=${q['state']}');
    }
    _pending = (challenge: q['code_challenge']!, code: 'code${++_made}');
    return Uri.parse(
      '$redirect'
      '?code=${_pending!.code}&state=${Uri.encodeQueryComponent(q['state']!)}',
    );
  }

  void need(bool ok, String what) {
    if (!ok) throw StateError('$label would refuse this: $what');
  }

  static http.StreamedResponse _stream(http.Response r, http.BaseRequest q) =>
      http.StreamedResponse(
        Stream.value(r.bodyBytes),
        r.statusCode,
        headers: r.headers,
        request: q,
        contentLength: r.bodyBytes.length,
      );

  static http.Response reply(Object? body, [int status = 200]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().toBytes();
    requests.add(request);
    if (offline) throw const SocketException('offline');
    if (next.isNotEmpty) return _stream(next.removeAt(0), request);
    // ASCII only, as HTTP headers are.
    for (final v in request.headers.values) {
      need(v.codeUnits.every((c) => c < 0x7f), 'header $v');
    }
    final http.Response res;
    if ('${request.url}' == tokenUrl) {
      res = _token(Uri.splitQueryString(utf8.decode(body)));
    } else {
      res =
          open(request) ??
          (signedIn(request) ? answer(request, body) : refused());
    }
    return _stream(res, request);
  }

  bool signedIn(http.BaseRequest r) {
    final auth = r.headers['authorization'] ?? '';
    return auth.startsWith('Bearer ') && access.contains(auth.substring(7));
  }

  /// Answers what needs no token.
  http.Response? open(http.BaseRequest r) => null;

  /// The answer to a token that doesn't work.
  http.Response refused();

  http.Response answer(http.BaseRequest r, Uint8List body);

  http.Response _token(Map<String, String> q) {
    need(q['client_id'] == key, 'client_id');
    need(!q.containsKey('client_secret'), 'a secret in the app');
    if (q['grant_type'] == 'authorization_code') {
      final hash = base64Url
          .encode(sha256.convert(ascii.encode(q['code_verifier']!)).bytes)
          .replaceAll('=', '');
      need(q['redirect_uri'] == redirect, 'redirect_uri');
      if (_pending?.code != q['code'] || _pending?.challenge != hash) {
        return reply({'error': 'invalid_grant'}, 400);
      }
      _pending = null;
      refresh = 'refresh${++_made}';
    } else {
      need(q['grant_type'] == 'refresh_token', 'grant_type');
      if (refresh == null || q['refresh_token'] != refresh) {
        return reply({'error': 'invalid_grant'}, 400);
      }
      if (rotate) refresh = 'refresh${++_made}';
    }
    final token = 'access${++_made}';
    access.add(token);
    return reply({
      'access_token': token,
      'token_type': 'bearer',
      'expires_in': 14400,
      'scope': scope,
      if (q['grant_type'] == 'authorization_code' || rotate)
        'refresh_token': refresh,
    });
  }

  /// Lower case → as shown.
  Map<String, String> get folders {
    final out = <String, String>{};
    for (final path in files.keys) {
      final parts = path.split('/').sublist(1)..removeLast();
      for (var i = 1; i <= parts.length; i++) {
        final d = '/${parts.take(i).join('/')}';
        out[d.toLowerCase()] = d;
      }
    }
    return out;
  }

  /// Folders and files right in the folder called [id]; null when there is
  /// none.
  ({List<String> folders, List<MapEntry<String, FakeFile>> files})? inside(
    String id,
  ) {
    final base = id == folderId('')
        ? ''
        : folders.keys.where((d) => folderId(d) == id).firstOrNull;
    if (base == null) return null;
    bool here(String path) =>
        path.substring(0, path.lastIndexOf('/')).toLowerCase() == base;
    return (
      folders: folders.values.where(here).toList(),
      files: files.entries.where((e) => here(e.key)).toList(),
    );
  }

  String when(String path) =>
      '2026-11-0${1 + files.keys.toList().indexOf(path) % 9}T10:00:00Z';

  /// [f]'s bytes, or the part [r] asks for.
  http.Response bytesOf(FakeFile f, http.BaseRequest r) {
    final range = r.headers['Range'] ?? r.headers['range'];
    if (range == null || ignoreRanges) {
      return http.Response.bytes(f.bytes, 200);
    }
    ranges.add(range);
    final m = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
    need(m != null, 'range $range');
    final a = int.parse(m![1]!), b = int.parse(m[2]!);
    if (a >= f.bytes.length) return http.Response('', 416);
    final end = b + 1 > f.bytes.length ? f.bytes.length : b + 1;
    return http.Response.bytes(
      f.bytes.sublist(a, end),
      206,
      headers: {'content-range': 'bytes $a-${end - 1}/${f.bytes.length}'},
    );
  }
}

/// A CBZ of [pages] (names → bytes), with a ComicInfo.xml when given.
Uint8List cbz(
  Map<String, List<int>> pages, {
  String? info,
  bool store = false,
}) {
  final a = Archive();
  for (final MapEntry(:key, :value) in pages.entries) {
    final f = ArchiveFile.bytes(key, value);
    if (store) f.compression = CompressionType.none;
    a.add(f);
  }
  if (info != null) a.add(ArchiveFile.string('ComicInfo.xml', info));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

/// A RAR 4 of [pages], stored: enough of the format to hold real pictures.
Uint8List cbr(Map<String, List<int>> pages) {
  List<int> le(int v, int n) => [
    for (var i = 0; i < n; i++) v >> (8 * i) & 255,
  ];
  List<int> block(int type, int flags, List<int> rest) {
    final body = [type, ...le(flags, 2), ...le(rest.length + 7, 2), ...rest];
    return [...le(getCrc32(body) & 0xffff, 2), ...body];
  }

  return Uint8List.fromList([
    ...[0x52, 0x61, 0x72, 0x21, 0x1a, 0x07, 0x00],
    ...block(0x73, 0, le(0, 6)),
    for (final MapEntry(:key, :value) in pages.entries) ...[
      ...block(0x74, 0x8000, [
        ...le(value.length, 4), ...le(value.length, 4), 3, //
        ...le(getCrc32(value), 4), ...le(0, 4), 20, 0x30,
        ...le(key.length, 2), ...le(0x81a4, 4), ...ascii.encode(key),
      ]),
      ...value,
    ],
    ...block(0x7b, 0x4000, const []),
  ]);
}
