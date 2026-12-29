import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'cloud_drive.dart';

/// Dropbox, over its HTTP API. Read only: the app asks for no scope that can
/// change anything.
class DropboxDrive extends CloudDrive {
  DropboxDrive({
    required String appKey,
    required super.sourceId,
    required super.client,
    super.tokens,
    super.signedIn,
  }) : super(oauth: oauthFor(appKey));

  static CloudOAuth oauthFor(String appKey) => CloudOAuth(
        clientId: appKey,
        authorize: Uri.parse('https://www.dropbox.com/oauth2/authorize'),
        token: Uri.parse('https://api.dropboxapi.com/oauth2/token'),
        // The address Dropbox's own mobile kit uses, made from the key.
        redirect: 'db-$appKey://2/token',
        scope: 'account_info.read files.metadata.read files.content.read',
        extra: const {
          'token_access_type': 'offline',
          // The App Store doesn't want a sign-up page inside an app.
          'disable_signup': 'true',
        },
      );

  static final _api = Uri.parse('https://api.dropboxapi.com/2/');
  static final _content =
      Uri.parse('https://content.dropboxapi.com/2/files/download');

  @override
  CloudFolder get root => const CloudFolder(id: '', path: '');

  Future<Map<String, dynamic>> _call(String path, Object? body) =>
      json((t) => jsonPost(_api.resolve(path), t, body));

  @override
  Future<CloudAccount> account() async {
    final j = await _call('users/get_current_account', null);
    return (
      id: j['account_id'] as String,
      label: j['email'] as String? ??
          (j['name'] as Map<String, dynamic>?)?['display_name'] as String? ??
          'Dropbox',
    );
  }

  /// Every entry under [id], page by page.
  Stream<List<Map<String, dynamic>>> _entries(String id,
      {required bool recursive}) async* {
    var page = await _call('files/list_folder',
        {'path': id, 'recursive': recursive, 'limit': 2000});
    while (true) {
      yield (page['entries'] as List).cast<Map<String, dynamic>>();
      if (page['has_more'] != true) return;
      page = await _call('files/list_folder/continue',
          {'cursor': page['cursor']});
    }
  }

  @override
  Future<CloudListing> list(CloudFolder folder) async {
    final folders = <CloudFolder>[];
    final files = <CloudFile>[];
    await for (final page in _entries(folder.id, recursive: false)) {
      for (final e in page) {
        final name = e['name'] as String;
        if (e['.tag'] == 'folder') {
          folders.add(CloudFolder(
              id: e['id'] as String, path: '${folder.path}/$name'));
        } else if (_file(e) case final f?) {
          files.add(f);
        }
      }
    }
    return (folders: folders, files: files);
  }

  static CloudFile? _file(Map<String, dynamic> e) {
    final name = e['name'] as String? ?? '';
    if (e['.tag'] != 'file' ||
        e['is_downloadable'] == false ||
        !isCloudComic(name)) {
      return null;
    }
    return CloudFile(
      id: e['id'] as String,
      name: name,
      size: e['size'] as int? ?? 0,
      stamp: e['rev'] as String? ?? '',
      modified: DateTime.tryParse(e['server_modified'] as String? ?? ''),
    );
  }

  @override
  Future<List<CloudFile>> comics(CloudFolder folder,
      {void Function(int found)? onProgress}) async {
    // By path, as Dropbox asks: a later entry can replace an earlier one
    // while a big listing is being read.
    final found = <String, CloudFile>{};
    // Dropbox promises the right capitals only for a path's last part, so
    // folder names come from the folders' own entries.
    final names = <String, String>{};
    String? top = folder.isWhole ? '' : null;
    await for (final page in _entries(folder.id, recursive: true)) {
      for (final e in page) {
        final path = e['path_lower'] as String?;
        if (path == null) continue;
        switch (e['.tag']) {
          case 'folder':
            if (e['id'] == folder.id) {
              top = path;
            } else {
              names[path] = e['name'] as String;
            }
          case 'deleted':
            found.removeWhere((k, _) => k == path || k.startsWith('$path/'));
          case 'file':
            final f = _file(e);
            f == null ? found.remove(path) : found[path] = f;
        }
      }
      onProgress?.call(found.length);
    }
    final prefix = top ?? folder.path.toLowerCase();
    String folderOf(String path) {
      final parts = <String>[];
      for (var d = p.posix.dirname(path);
          d.length > prefix.length && d != '/' && d != '.';
          d = p.posix.dirname(d)) {
        parts.insert(0, names[d] ?? p.posix.basename(d));
      }
      return parts.join('/');
    }

    return [
      for (final MapEntry(:key, :value) in found.entries)
        value.inFolder(folderOf(key)),
    ];
  }

  String? _refused;

  @override
  Future<CloudFileAddress> address(String id, {bool fresh = false}) async {
    final token = await accessToken(not: fresh ? _refused : null);
    _refused = token;
    return (
      url: _content,
      headers: {
        HttpHeaders.authorizationHeader: 'Bearer $token',
        'Dropbox-API-Arg': asciiJson({'path': id}),
      }
    );
  }

  @override
  Future<void> revoke() async {
    await send((t) =>
        http.Request('POST', _api.resolve('auth/token/revoke'))
          ..headers[HttpHeaders.authorizationHeader] = 'Bearer $t');
  }

  @override
  CloudProblem problemFor(int status, String body) => status == 409
      ? (body.contains('not_found') || body.contains('not_folder')
          ? CloudProblem.gone
          : CloudProblem.other)
      : super.problemFor(status, body);
}
