import 'dart:convert';
import 'dart:typed_data';

import 'package:comic_reader_app/models/server_source.dart';
import 'package:http/http.dart' as http;

import 'fake_cloud.dart';

export 'fake_cloud.dart';

class FakeDropbox extends FakeCloud {
  @override
  SourceType get type => SourceType.dropbox;
  @override
  String get key => 'key123';
  @override
  String get signInPage => 'https://www.dropbox.com/oauth2/authorize';
  @override
  String get redirect => 'db-key123://2/token';
  @override
  String get tokenUrl => 'https://api.dropboxapi.com/oauth2/token';
  @override
  String get scope =>
      'account_info.read files.metadata.read files.content.read';
  @override
  Map<String, String> get asked => const {'token_access_type': 'offline'};

  /// Paths as `path_display` can give them: only the last part's capitals
  /// are promised.
  bool sloppyPaths = false;

  @override
  http.Response refused() => FakeCloud.reply({
    'error_summary': 'expired_access_token/',
    'error': {'.tag': 'expired_access_token'},
  }, 401);

  @override
  http.Response answer(http.BaseRequest r, Uint8List body) {
    if ('${r.url}' == 'https://content.dropboxapi.com/2/files/download') {
      return _download(r);
    }
    need(r.url.host == 'api.dropboxapi.com' && r.method == 'POST', '${r.url}');
    if (r.url.path == '/2/auth/token/revoke') {
      need(body.isEmpty, 'revoke takes no body');
      access.clear();
      refresh = null;
      return http.Response('null', 200);
    }
    need(r.headers['content-type'] == 'application/json', 'content type');
    final arg = jsonDecode(utf8.decode(body));
    switch (r.url.path) {
      case '/2/users/get_current_account':
        need(arg == null, 'account takes null');
        return FakeCloud.reply({
          'account_id': 'dbid:1',
          'email': email,
          'name': {'display_name': 'Reader'},
        });
      case '/2/files/list_folder':
        return _list(arg['path'] as String, arg['recursive'] as bool);
      case '/2/files/list_folder/continue':
        final c = jsonDecode(arg['cursor'] as String) as Map;
        return _list(
          c['path'] as String,
          c['recursive'] as bool,
          from: c['from'] as int,
        );
    }
    throw StateError('No such call: ${r.url}');
  }

  http.Response _list(String at, bool recursive, {int from = 0}) {
    final folders = this.folders;
    var base = at;
    if (at.startsWith('id:')) {
      base = folders.keys.where((d) => folderId(d) == at).firstOrNull ?? '?';
    }
    need(at != '/', 'the top is an empty string');
    if (base != '' && !folders.containsKey(base.toLowerCase())) {
      return FakeCloud.reply({
        'error_summary': 'path/not_found/',
        'error': {
          '.tag': 'path',
          'path': {'.tag': 'not_found'},
        },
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
            'server_modified': when(path),
            'path_lower': path.toLowerCase(),
            'path_display': display(path),
            'is_downloadable': true,
          },
    ];
    final to = from + pageSize;
    return FakeCloud.reply({
      'entries': entries.skip(from).take(pageSize).toList(),
      'cursor': jsonEncode({'path': at, 'recursive': recursive, 'from': to}),
      'has_more': to < entries.length,
    });
  }

  http.Response _download(http.BaseRequest r) {
    need(r.method == 'GET' || r.method == 'POST', r.method);
    final arg = jsonDecode(r.headers['Dropbox-API-Arg'] ?? '{}') as Map;
    final f = files.values.where((f) => f.id == arg['path']).firstOrNull;
    return f == null
        ? FakeCloud.reply({'error_summary': 'path/not_found/..'}, 409)
        : bytesOf(f, r);
  }
}
