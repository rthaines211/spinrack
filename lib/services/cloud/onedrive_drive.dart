import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'cloud_drive.dart';

/// OneDrive, over Microsoft Graph. Read only.
class OneDriveDrive extends CloudDrive {
  OneDriveDrive({
    required String clientId,
    required super.sourceId,
    required super.client,
    super.tokens,
    super.signedIn,
  }) : super(oauth: oauthFor(clientId));

  static CloudOAuth oauthFor(String clientId) => CloudOAuth(
        clientId: clientId,
        // `common`: personal accounts, and work ones where the company allows
        // it.
        authorize: Uri.parse(
            'https://login.microsoftonline.com/common/oauth2/v2.0/authorize'),
        token: Uri.parse(
            'https://login.microsoftonline.com/common/oauth2/v2.0/token'),
        // What registering an iOS app with this bundle id makes. The same in
        // every build: only the sign-in window of this app sees it.
        redirect: 'msauth.com.ryanhaines.gutter://auth',
        scope: 'Files.Read User.Read offline_access',
        extra: const {'prompt': 'select_account'},
      );

  static final _me = Uri.parse('https://graph.microsoft.com/v1.0/me');

  static Uri _item(String id, String what) => _me.replace(pathSegments: [
        ..._me.pathSegments,
        'drive',
        ...id.isEmpty ? const ['root'] : ['items', id],
        what,
      ]);

  @override
  CloudFolder get root => const CloudFolder(id: '', path: '');

  Future<Map<String, dynamic>> _get(Uri url) => json((t) =>
      http.Request('GET', url)
        ..headers[HttpHeaders.authorizationHeader] = 'Bearer $t');

  @override
  Future<CloudAccount> account() async {
    final j = await _get(_me.replace(queryParameters: {
      r'$select': 'id,displayName,mail,userPrincipalName',
    }));
    return (
      id: j['id'] as String,
      label: j['mail'] as String? ??
          j['userPrincipalName'] as String? ??
          j['displayName'] as String? ??
          'OneDrive',
    );
  }

  @override
  Future<CloudListing> list(CloudFolder folder) async {
    final folders = <CloudFolder>[];
    final files = <CloudFile>[];
    Uri? next = _item(folder.id, 'children').replace(queryParameters: {
      r'$select': 'id,name,size,file,folder,cTag,eTag,lastModifiedDateTime',
      r'$top': '999',
    });
    while (next != null) {
      final page = await _get(next);
      for (final e in (page['value'] as List).cast<Map<String, dynamic>>()) {
        final id = e['id'] as String, name = e['name'] as String? ?? '';
        // A folder someone shared (a `remoteItem`) has neither, and is left
        // out: it lives in another drive, which `Files.Read` doesn't open.
        if (e['folder'] != null) {
          folders.add(CloudFolder(id: id, path: '${folder.path}/$name'));
        } else if (e['file'] != null && isCloudComic(name)) {
          files.add(CloudFile(
            id: id,
            name: name,
            size: (e['size'] as num? ?? 0).toInt(),
            // The content's tag; the other changes with the name too.
            stamp: e['cTag'] as String? ?? e['eTag'] as String? ?? '',
            modified:
                DateTime.tryParse(e['lastModifiedDateTime'] as String? ?? ''),
          ));
        }
      }
      final more = page['@odata.nextLink'] as String?;
      final url = more == null ? null : Uri.parse(more);
      // The token goes to Graph and nowhere else.
      if (url != null && (url.scheme != 'https' || url.host != _me.host)) {
        throw const CloudException(CloudProblem.other, 'odd next page');
      }
      next = url;
    }
    return (folders: folders, files: files);
  }

  @override
  Future<List<CloudFile>> comics(CloudFolder folder,
          {void Function(int found)? onProgress}) =>
      crawl(folder, onProgress: onProgress);

  /// Addresses last minutes, Microsoft says; a page turn shouldn't ask for a
  /// new one each time.
  static const _good = Duration(minutes: 5);
  final _addresses = <String, ({CloudFileAddress address, DateTime until})>{};
  final _asking = <String, Future<CloudFileAddress>>{};

  @override
  Future<CloudFileAddress> address(String id, {bool fresh = false}) {
    final known = _addresses[id];
    if (!fresh && known != null && DateTime.now().isBefore(known.until)) {
      return Future.value(known.address);
    }
    return _asking[id] ??= _ask(id, fresh).whenComplete(() {
      _asking.remove(id); // not an arrow: it would wait for itself
    });
  }

  /// `/content` answers with an address that needs no token, on another host.
  /// Microsoft says it will answer with the bytes themselves from April 2027:
  /// then this is the address, and it takes the token.
  Future<CloudFileAddress> _ask(String id, bool fresh) async {
    final url = _item(id, 'content');
    final res = await send(
        (t) => http.Request('GET', url)
          ..followRedirects = false
          ..headers.addAll({
            HttpHeaders.authorizationHeader: 'Bearer $t',
            HttpHeaders.rangeHeader: 'bytes=0-0',
          }),
        redirects: true);
    // Only the head was wanted.
    unawaited(res.stream.listen(null).cancel().catchError((_) {}));
    final to = res.headers[HttpHeaders.locationHeader];
    final CloudFileAddress address;
    if (to != null) {
      final direct = url.resolve(to);
      if (direct.scheme != 'https') {
        throw const CloudException(CloudProblem.other, 'odd address');
      }
      address = (url: direct, headers: const {});
    } else {
      address = (
        url: url,
        headers: {
          HttpHeaders.authorizationHeader: 'Bearer ${await bearer(fresh)}',
        }
      );
    }
    _addresses[id] = (address: address, until: DateTime.now().add(_good));
    if (_addresses.length > 50) _addresses.remove(_addresses.keys.first);
    return address;
  }

  @override
  CloudProblem problemFor(int status, String body) => status == 403
      // A locked Personal Vault, or a folder that isn't theirs to open.
      ? CloudProblem.gone
      : super.problemFor(status, body);
}
