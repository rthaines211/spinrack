import 'dart:typed_data';

import 'package:comic_reader_app/models/server_source.dart';
import 'package:http/http.dart' as http;

import 'fake_cloud.dart';

class FakeGoogle extends FakeCloud {
  @override
  SourceType get type => SourceType.googleDrive;
  @override
  String get key => '123-abc.apps.googleusercontent.com';
  @override
  String get signInPage => 'https://accounts.google.com/o/oauth2/v2/auth';
  @override
  String get redirect => 'com.googleusercontent.apps.123-abc:/oauth2redirect';
  @override
  String get tokenUrl => 'https://oauth2.googleapis.com/token';
  @override
  String get scope => 'https://www.googleapis.com/auth/drive.readonly';
  @override
  Map<String, String> get asked => const {};

  /// The person left the box for reading files unticked.
  bool unticked = false;

  /// Shortcuts, by their path: what they lead to.
  final shortcuts = <String, String>{};

  @override
  String folderId(String path) => path.isEmpty ? 'root' : super.folderId(path);

  @override
  http.Response refused() => _error(401, 'authError');

  static http.Response _error(int status, String reason) => FakeCloud.reply({
    'error': {
      'code': status,
      'message': reason,
      'errors': [
        {'domain': 'global', 'reason': reason},
      ],
    },
  }, status);

  /// What Google says when it is asked too often: a 403, not a 429.
  static http.Response tooOften() => _error(403, 'userRateLimitExceeded');

  @override
  http.Response? open(http.BaseRequest r) {
    if ('${r.url}' != 'https://oauth2.googleapis.com/revoke') return null;
    final token = (r as http.Request).bodyFields['token'];
    if (token != refresh) return http.Response('', 400);
    refresh = null;
    access.clear();
    return http.Response('{}', 200);
  }

  @override
  http.Response answer(http.BaseRequest r, Uint8List body) {
    need(r.url.host == 'www.googleapis.com' && r.method == 'GET', '${r.url}');
    if (unticked) return _error(403, 'insufficientPermissions');
    final path = r.url.pathSegments, q = r.url.queryParameters;
    need(path[0] == 'drive' && path[1] == 'v3', '${r.url}');
    if (path[2] == 'about') {
      need(q['fields'] != null, 'about needs fields');
      return FakeCloud.reply({
        'user': {
          'permissionId': 'p1',
          'emailAddress': email,
          'displayName': 'Reader',
        },
      });
    }
    need(path[2] == 'files', '${r.url}');
    if (path.length == 4) {
      need(q['alt'] == 'media', 'alt');
      final f = files.values.where((f) => f.id == path[3]).firstOrNull;
      return f == null ? _error(404, 'notFound') : bytesOf(f, r);
    }
    final m = RegExp(
      r"^'(.+)' in parents and trashed = false$",
    ).firstMatch(q['q'] ?? '');
    need(m != null, 'q ${q['q']}');
    need(int.parse(q['pageSize']!) <= 1000, 'pageSize');
    // A shared drive's files are left out without both.
    need(q['supportsAllDrives'] == 'true', 'supportsAllDrives');
    need(q['includeItemsFromAllDrives'] == 'true', 'includeItems');
    // Only what is asked for is answered.
    for (final f in [
      'nextPageToken',
      'size',
      'md5Checksum',
      'shortcutDetails',
    ]) {
      need(q['fields']!.contains(f), 'fields without $f');
    }
    final id = m![1]!;
    final here = inside(id);
    if (here == null) return _error(404, 'notFound');
    final base = id == 'root'
        ? ''
        : folders.values.firstWhere((d) => folderId(d) == id);
    final all = [
      for (final p in here.folders)
        {
          'id': folderId(p),
          'name': p.split('/').last,
          'mimeType': 'application/vnd.google-apps.folder',
          'modifiedTime': '2026-11-01T10:00:00Z',
        },
      for (final MapEntry(:key, :value) in here.files)
        {
          'id': value.id,
          'name': key.split('/').last,
          'mimeType': 'application/octet-stream',
          'size': '${value.bytes.length}', // a number in a string
          'md5Checksum': value.rev,
          'modifiedTime': when(key),
        },
      for (final MapEntry(:key, :value) in shortcuts.entries)
        if (key.substring(0, key.lastIndexOf('/')) == base)
          {
            'id': 'short-${key.hashCode}',
            'name': key.split('/').last,
            'mimeType': 'application/vnd.google-apps.shortcut',
            'modifiedTime': '2026-11-01T10:00:00Z',
            'shortcutDetails': files.containsKey(value)
                ? {
                    'targetId': files[value]!.id,
                    'targetMimeType': 'application/octet-stream',
                  }
                : {
                    'targetId': folderId(value),
                    'targetMimeType': 'application/vnd.google-apps.folder',
                  },
          },
    ];
    final from = int.parse(q['pageToken'] ?? '0'), to = from + pageSize;
    return FakeCloud.reply({
      'files': all.skip(from).take(pageSize).toList(),
      if (to < all.length) 'nextPageToken': '$to',
    });
  }
}
