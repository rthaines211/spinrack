import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'cloud_drive.dart';

/// Google Drive, over its v3 API. Read only.
class GoogleDrive extends CloudDrive {
  GoogleDrive({
    required String clientId,
    required super.sourceId,
    required super.client,
    super.tokens,
    super.signedIn,
  }) : super(oauth: oauthFor(clientId));

  static const _ending = '.apps.googleusercontent.com';

  static CloudOAuth oauthFor(String clientId) => CloudOAuth(
        clientId: clientId,
        authorize: Uri.parse('https://accounts.google.com/o/oauth2/v2/auth'),
        token: Uri.parse('https://oauth2.googleapis.com/token'),
        // An iOS client's own scheme: its id, backwards.
        redirect: 'com.googleusercontent.apps.'
            '${clientId.replaceAll(_ending, '')}:/oauth2redirect',
        scope: 'https://www.googleapis.com/auth/drive.readonly',
        extra: const {'prompt': 'select_account'},
      );

  static final _api = Uri.parse('https://www.googleapis.com/drive/v3/');
  static const _folderType = 'application/vnd.google-apps.folder';
  static const _shortcutType = 'application/vnd.google-apps.shortcut';

  /// Drive's own name for the top folder.
  static const _root = 'root';

  @override
  CloudFolder get root => const CloudFolder(id: _root, path: '');

  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) =>
      this.json((t) {
        final url = _api.resolve(path).replace(queryParameters: query);
        return http.Request('GET', url)
          ..headers[HttpHeaders.authorizationHeader] = 'Bearer $t';
      });

  @override
  Future<CloudAccount> account() async {
    final j = await _get(
        'about', {'fields': 'user(permissionId,emailAddress,displayName)'});
    final u = j['user'] as Map<String, dynamic>;
    return (
      id: u['permissionId'] as String? ?? '',
      label: u['emailAddress'] as String? ??
          u['displayName'] as String? ??
          'Google Drive',
    );
  }

  @override
  Future<CloudListing> list(CloudFolder folder) async {
    final folders = <CloudFolder>[];
    final files = <CloudFile>[];
    String? page;
    do {
      final j = await _get('files', {
        'q': "'${folder.id.replaceAll("'", r"\'")}' in parents "
            'and trashed = false',
        'fields': 'nextPageToken,files(id,name,mimeType,size,md5Checksum,'
            'modifiedTime,shortcutDetails(targetId,targetMimeType))',
        'pageSize': '1000',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
        'pageToken': ?page,
      });
      for (final e in (j['files'] as List).cast<Map<String, dynamic>>()) {
        var id = e['id'] as String;
        var type = e['mimeType'] as String? ?? '';
        final name = e['name'] as String? ?? '';
        // Something shared with them, put in their own Drive, is a shortcut.
        if (type == _shortcutType) {
          final to = e['shortcutDetails'] as Map<String, dynamic>? ?? const {};
          id = to['targetId'] as String? ?? id;
          type = to['targetMimeType'] as String? ?? '';
        }
        if (type == _folderType) {
          // Drive lets a name have a slash in it.
          folders.add(CloudFolder(
              id: id, path: '${folder.path}/${name.replaceAll('/', '-')}'));
        } else if (isCloudComic(name)) {
          files.add(CloudFile(
            id: id,
            name: name.replaceAll('/', '-'),
            size: int.tryParse(e['size'] as String? ?? '') ?? 0,
            stamp: e['md5Checksum'] as String? ??
                e['modifiedTime'] as String? ??
                '',
            modified: DateTime.tryParse(e['modifiedTime'] as String? ?? ''),
          ));
        }
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return (folders: folders, files: files);
  }

  @override
  Future<List<CloudFile>> comics(CloudFolder folder,
          {void Function(int found)? onProgress}) =>
      crawl(folder, onProgress: onProgress);

  @override
  Future<CloudFileAddress> address(String id, {bool fresh = false}) async => (
        url: _api.replace(
            pathSegments: ['drive', 'v3', 'files', id],
            queryParameters: {'alt': 'media', 'supportsAllDrives': 'true'}),
        headers: {
          HttpHeaders.authorizationHeader: 'Bearer ${await bearer(fresh)}',
        }
      );

  @override
  Future<void> revoke() async {
    final token = await tokens.read(sourceId);
    if (token == null) return;
    await sendOnce(http.Request(
        'POST', Uri.parse('https://oauth2.googleapis.com/revoke'))
      ..bodyFields = {'token': token});
  }

  @override
  CloudProblem problemFor(int status, String body) {
    if (status != 403) return super.problemFor(status, body);
    // One number for many things; the reason tells them apart.
    var reasons = '';
    try {
      final e = (jsonDecode(body) as Map)['error'] as Map;
      reasons = '${e['errors']} ${e['details']}';
    } catch (_) {}
    if (reasons.contains(RegExp('[rR]ateLimitExceeded'))) {
      return CloudProblem.busy;
    }
    // The box for reading files was left unticked at the sign-in.
    if (reasons.contains('insufficientPermissions') ||
        reasons.contains('ACCESS_TOKEN_SCOPE_INSUFFICIENT')) {
      return CloudProblem.signIn;
    }
    return CloudProblem.other;
  }
}
