import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'cloud_drive.dart';

/// Google Drive, over its v3 API. The app may open only the comics a person
/// picks on Google's own page (`drive.file`). Reading all of a Drive is a
/// permission Google keeps for backup, office and reporting apps, with a yearly
/// security check. So there are no folders here: a picked folder would come
/// without the files in it.
class GoogleDrive extends CloudDrive {
  GoogleDrive({
    required String clientId,
    required super.sourceId,
    required super.client,
    super.tokens,
    super.signedIn,
  }) : super(oauth: oauthFor(clientId));

  static const _ending = '.apps.googleusercontent.com';

  /// With [pick] the sign-in goes on to Google's page for picking files; what
  /// was picked before stays. [account] is who it should be.
  static CloudOAuth oauthFor(String clientId,
          {bool pick = true, String? account}) =>
      CloudOAuth(
        clientId: clientId,
        authorize: Uri.parse('https://accounts.google.com/o/oauth2/v2/auth'),
        token: Uri.parse('https://oauth2.googleapis.com/token'),
        // An iOS client's own scheme: its id, backwards.
        redirect: 'com.googleusercontent.apps.'
            '${clientId.replaceAll(_ending, '')}:/oauth2redirect',
        // Google's page for picking takes this one alone.
        scope: 'https://www.googleapis.com/auth/drive.file',
        extra: {
          'prompt': 'consent',
          'access_type': 'offline',
          // No `mimetypes`: Drive has no one type for a CBZ or a CBR, and a
          // comic it calls something else could not be picked.
          if (pick) ...{'trigger_onepick': 'true', 'allow_multiple': 'true'},
          'login_hint': ?account,
        },
      );

  static final _api = Uri.parse('https://www.googleapis.com/drive/v3/');

  @override
  CloudFolder get root => const CloudFolder(id: '', path: '');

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

  /// Every comic picked so far, on any device: Google lists only those.
  @override
  Future<CloudListing> list(CloudFolder folder) async {
    final files = <String, CloudFile>{};
    String? page;
    do {
      final j = await _get('files', {
        'q': 'trashed = false',
        'fields': 'nextPageToken,files(id,name,mimeType,size,md5Checksum,'
            'modifiedTime)',
        'pageSize': '1000',
        'supportsAllDrives': 'true',
        'includeItemsFromAllDrives': 'true',
        'pageToken': ?page,
      });
      for (final e in (j['files'] as List).cast<Map<String, dynamic>>()) {
        final name = e['name'] as String? ?? '';
        // Google's own kinds (a folder, a shortcut, a document) have no bytes.
        if (!isCloudComic(name) ||
            '${e['mimeType']}'.startsWith('application/vnd.google-apps.')) {
          continue;
        }
        final id = e['id'] as String;
        files[id] = CloudFile(
          id: id,
          // Drive lets a name have a slash in it.
          name: name.replaceAll('/', '-'),
          size: int.tryParse(e['size'] as String? ?? '') ?? 0,
          stamp:
              e['md5Checksum'] as String? ?? e['modifiedTime'] as String? ?? '',
          modified: DateTime.tryParse(e['modifiedTime'] as String? ?? ''),
        );
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return (folders: <CloudFolder>[], files: files.values.toList());
  }

  @override
  Future<List<CloudFile>> comics(CloudFolder folder,
      {void Function(int found)? onProgress}) async {
    final files = (await list(folder)).files;
    onProgress?.call(files.length);
    return files;
  }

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
    // The permission wasn't given at the sign-in.
    if (reasons.contains('insufficientPermissions') ||
        reasons.contains('ACCESS_TOKEN_SCOPE_INSUFFICIENT')) {
      return CloudProblem.signIn;
    }
    return CloudProblem.other;
  }
}
