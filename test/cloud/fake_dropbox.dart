import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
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

/// Stands in for Dropbox, from its published HTTP docs, and is stricter than
/// it: a request the docs don't allow fails the test.
class FakeDropbox extends http.BaseClient {
  FakeDropbox({this.appKey = 'key123'});
  final String appKey;

  /// Path as shown → file. Folders come from the paths.
  final files = <String, FakeFile>{};

  /// Paths as `path_display` can give them: only the last part's capitals
  /// are promised.
  bool sloppyPaths = false;
  int pageSize = 2000;
  String email = 'reader@example.com';

  final requests = <http.BaseRequest>[];
  final ranges = <String>[];
  final waits = <String>[];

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
        id: id ?? 'id:${sha1.convert(utf8.encode(path)).toString().substring(0, 20)}',
        rev: rev,
        bytes: Uint8List.fromList(bytes)
      );

  void expire() => access.clear();

  /// What the person's browser does: checks the page's address and gives the
  /// address the sign-in ends on.
  Uri approve(Uri page, {bool deny = false}) {
    final q = page.queryParameters;
    _need(page.host == 'www.dropbox.com' && page.path == '/oauth2/authorize',
        'page $page');
    _need(q['client_id'] == appKey, 'client_id');
    _need(q['response_type'] == 'code', 'response_type');
    _need(q['redirect_uri'] == 'db-$appKey://2/token', 'redirect_uri');
    _need(q['code_challenge_method'] == 'S256', 'method');
    _need(q['token_access_type'] == 'offline', 'offline');
    _need(!q['scope']!.contains('write'), 'asks to change files');
    if (deny) {
      return Uri.parse('${q['redirect_uri']}'
          '?error=access_denied&state=${q['state']}');
    }
    _pending = (challenge: q['code_challenge']!, code: 'code${++_made}');
    return Uri.parse('${q['redirect_uri']}'
        '?code=${_pending!.code}&state=${Uri.encodeQueryComponent(q['state']!)}');
  }

  void _need(bool ok, String what) {
    if (!ok) throw StateError('Dropbox would refuse this: $what');
  }

  static http.StreamedResponse _stream(http.Response r, http.BaseRequest q) =>
      http.StreamedResponse(Stream.value(r.bodyBytes), r.statusCode,
          headers: r.headers, request: q, contentLength: r.bodyBytes.length);

  static http.Response _json(Object? body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status,
          headers: {'content-type': 'application/json'});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().toBytes();
    requests.add(request);
    if (offline) throw const SocketException('offline');
    if (next.isNotEmpty) return _stream(next.removeAt(0), request);
    return _stream(_answer(request, body), request);
  }

  http.Response _answer(http.BaseRequest r, Uint8List body) {
    // ASCII only, as HTTP headers are.
    for (final v in r.headers.values) {
      _need(v.codeUnits.every((c) => c < 0x7f), 'header $v');
    }
    if ('${r.url}' == 'https://api.dropboxapi.com/oauth2/token') {
      return _token(Uri.splitQueryString(utf8.decode(body)));
    }
    final auth = r.headers['authorization'] ?? '';
    if (!auth.startsWith('Bearer ') || !access.contains(auth.substring(7))) {
      return _json({
        'error_summary': 'expired_access_token/',
        'error': {'.tag': 'expired_access_token'}
      }, 401);
    }
    if ('${r.url}' == 'https://content.dropboxapi.com/2/files/download') {
      return _download(r);
    }
    _need(r.url.host == 'api.dropboxapi.com' && r.method == 'POST', '${r.url}');
    if (r.url.path == '/2/auth/token/revoke') {
      _need(body.isEmpty, 'revoke takes no body');
      access.clear();
      refresh = null;
      return http.Response('null', 200);
    }
    _need(r.headers['content-type'] == 'application/json', 'content type');
    final arg = jsonDecode(utf8.decode(body));
    switch (r.url.path) {
      case '/2/users/get_current_account':
        _need(arg == null, 'account takes null');
        return _json({
          'account_id': 'dbid:1',
          'email': email,
          'name': {'display_name': 'Reader'}
        });
      case '/2/files/list_folder':
        return _list(arg['path'] as String, arg['recursive'] as bool);
      case '/2/files/list_folder/continue':
        final c = jsonDecode(arg['cursor'] as String) as Map;
        return _list(c['path'] as String, c['recursive'] as bool,
            from: c['from'] as int);
    }
    throw StateError('No such call: ${r.url}');
  }

  http.Response _token(Map<String, String> q) {
    _need(q['client_id'] == appKey, 'client_id');
    _need(!q.containsKey('client_secret'), 'a secret in the app');
    if (q['grant_type'] == 'authorization_code') {
      final hash = base64Url
          .encode(sha256.convert(ascii.encode(q['code_verifier']!)).bytes)
          .replaceAll('=', '');
      _need(q['redirect_uri'] == 'db-$appKey://2/token', 'redirect_uri');
      if (_pending?.code != q['code'] || _pending?.challenge != hash) {
        return _json({'error': 'invalid_grant'}, 400);
      }
      _pending = null;
      refresh = 'refresh${++_made}';
    } else {
      _need(q['grant_type'] == 'refresh_token', 'grant_type');
      if (refresh == null || q['refresh_token'] != refresh) {
        return _json({'error': 'invalid_grant'}, 400);
      }
      if (rotate) refresh = 'refresh${++_made}';
    }
    final token = 'access${++_made}';
    access.add(token);
    return _json({
      'access_token': token,
      'token_type': 'bearer',
      'expires_in': 14400,
      if (q['grant_type'] == 'authorization_code' || rotate)
        'refresh_token': refresh,
    });
  }

  Map<String, String> get _folders {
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

  static String folderId(String path) =>
      'id:folder-${sha1.convert(utf8.encode(path.toLowerCase())).toString().substring(0, 12)}';

  http.Response _list(String at, bool recursive, {int from = 0}) {
    final folders = _folders;
    var base = at;
    if (at.startsWith('id:')) {
      base = folders.keys.where((d) => folderId(d) == at).firstOrNull ?? '?';
    }
    _need(at != '/', 'the top is an empty string');
    if (base != '' && !folders.containsKey(base.toLowerCase())) {
      return _json({
        'error_summary': 'path/not_found/',
        'error': {'.tag': 'path', 'path': {'.tag': 'not_found'}}
      }, 409);
    }
    base = base.toLowerCase();
    String display(String path) {
      if (!sloppyPaths) return path;
      final cut = path.lastIndexOf('/');
      return path.substring(0, cut).toLowerCase() + path.substring(cut);
    }

    bool inside(String path) {
      final low = path.toLowerCase();
      if (recursive) return low.startsWith('$base/');
      return low.substring(0, low.lastIndexOf('/')) == base;
    }

    final entries = [
      // A recursive listing has the folder itself in it.
      for (final MapEntry(:key, :value) in folders.entries)
        if (inside(value) || recursive && key == base)
          {
            '.tag': 'folder',
            'name': value.split('/').last,
            'id': folderId(key),
            'path_lower': key,
            'path_display': display(value),
          },
      for (final MapEntry(key: path, value: f) in files.entries)
        if (inside(path))
          {
            '.tag': 'file',
            'name': path.split('/').last,
            'id': f.id,
            'rev': f.rev,
            'size': f.bytes.length,
            'server_modified': '2026-11-0${1 + files.keys.toList().indexOf(path) % 9}T10:00:00Z',
            'path_lower': path.toLowerCase(),
            'path_display': display(path),
            'is_downloadable': true,
          },
    ];
    final to = from + pageSize;
    return _json({
      'entries': entries.skip(from).take(pageSize).toList(),
      'cursor': jsonEncode({'path': at, 'recursive': recursive, 'from': to}),
      'has_more': to < entries.length,
    });
  }

  http.Response _download(http.BaseRequest r) {
    _need(r.method == 'GET' || r.method == 'POST', r.method);
    final arg = jsonDecode(r.headers['Dropbox-API-Arg'] ??
        r.headers['dropbox-api-arg'] ??
        '{}') as Map;
    final f = files.values.where((f) => f.id == arg['path']).firstOrNull;
    if (f == null) {
      return _json({'error_summary': 'path/not_found/..'}, 409);
    }
    final range = r.headers['Range'] ?? r.headers['range'];
    if (range == null || ignoreRanges) {
      return http.Response.bytes(f.bytes, 200);
    }
    ranges.add(range);
    final m = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
    _need(m != null, 'range $range');
    final a = int.parse(m![1]!), b = int.parse(m[2]!);
    if (a >= f.bytes.length) return http.Response('', 416);
    final end = b + 1 > f.bytes.length ? f.bytes.length : b + 1;
    return http.Response.bytes(f.bytes.sublist(a, end), 206, headers: {
      'content-range': 'bytes $a-${end - 1}/${f.bytes.length}',
    });
  }
}

/// A CBZ of [pages] (names → bytes), with a ComicInfo.xml when given.
Uint8List cbz(Map<String, List<int>> pages, {String? info, bool store = false}) {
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
  List<int> le(int v, int n) => [for (var i = 0; i < n; i++) v >> (8 * i) & 255];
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
