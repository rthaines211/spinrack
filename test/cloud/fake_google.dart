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
  String get scope => 'https://www.googleapis.com/auth/drive.file';
  @override
  Map<String, String> get asked => const {
    'prompt': 'consent',
    'access_type': 'offline',
  };

  /// The files the person let SpinRack open, by id. Google keeps them, and
  /// tells the app about no others.
  final picked = <String>{};

  /// Every file in this folder counts as picked, those added later too.
  String? pickedFolder;

  /// What the person ticks on the next page for picking.
  Set<String> ticks = {};

  bool _open(String path, FakeFile f) =>
      picked.contains(f.id) ||
      (pickedFolder != null && path.startsWith('$pickedFolder/'));

  @override
  Uri approve(Uri page, {bool deny = false}) {
    final q = page.queryParameters;
    final back = super.approve(page, deny: deny);
    if (deny || q['trigger_onepick'] == null) return back;
    need(q['trigger_onepick'] == 'true', 'trigger_onepick');
    need(q['allow_multiple'] == 'true', 'one comic at a time');
    picked.addAll(ticks);
    return back.replace(
      queryParameters: {
        ...back.queryParameters,
        'scope': scope,
        if (ticks.isNotEmpty) 'picked_file_ids': ticks.join(','),
      },
    );
  }

  /// The permission wasn't given.
  bool unticked = false;

  /// Folders and shortcuts that were picked. They come without what is in
  /// them, or what they lead to.
  final others = <({String name, String kind})>[];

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
      final f = files.entries
          .where((e) => e.value.id == path[3] && _open(e.key, e.value))
          .firstOrNull
          ?.value;
      return f == null ? _error(404, 'notFound') : bytesOf(f, r);
    }
    need(q['q'] == 'trashed = false', 'q ${q['q']}');
    need(int.parse(q['pageSize']!) <= 1000, 'pageSize');
    // A shared drive's files are left out without both.
    need(q['supportsAllDrives'] == 'true', 'supportsAllDrives');
    need(q['includeItemsFromAllDrives'] == 'true', 'includeItems');
    // Only what is asked for is answered.
    for (final f in [
      'nextPageToken',
      'size',
      'md5Checksum',
      'mimeType',
    ]) {
      need(q['fields']!.contains(f), 'fields without $f');
    }
    final all = [
      for (final o in others)
        {
          'id': 'other-${o.name}',
          'name': o.name,
          'mimeType': 'application/vnd.google-apps.${o.kind}',
          'modifiedTime': '2026-11-01T10:00:00Z',
        },
      for (final MapEntry(:key, :value) in files.entries)
        if (_open(key, value))
          {
            'id': value.id,
            'name': key.split('/').last,
            'mimeType': 'application/octet-stream',
            'size': '${value.bytes.length}', // a number in a string
            'md5Checksum': value.rev,
            'modifiedTime': when(key),
          },
    ];
    final from = int.parse(q['pageToken'] ?? '0'), to = from + pageSize;
    return FakeCloud.reply({
      'files': all.skip(from).take(pageSize).toList(),
      if (to < all.length) 'nextPageToken': '$to',
    });
  }
}
