import 'dart:typed_data';

import 'package:comic_reader_app/models/server_source.dart';
import 'package:http/http.dart' as http;

import 'fake_cloud.dart';

class FakeOneDrive extends FakeCloud {
  @override
  SourceType get type => SourceType.oneDrive;
  @override
  String get key => '00001111-aaaa-2222-bbbb-3333cccc4444';
  @override
  String get signInPage =>
      'https://login.microsoftonline.com/common/oauth2/v2.0/authorize';
  @override
  String get redirect => 'msauth.com.ryanhaines.gutter://auth';
  @override
  String get tokenUrl =>
      'https://login.microsoftonline.com/common/oauth2/v2.0/token';
  @override
  String get scope => 'Files.Read User.Read offline_access';
  @override
  Map<String, String> get asked => const {};

  /// From April 2027, Microsoft says: `/content` gives the bytes itself.
  bool direct = false;

  /// Folders that are there and can't be opened, as a locked Personal Vault.
  final locked = <String>{};

  /// Addresses given out that still work.
  final addresses = <String, String>{};
  int _given = 0;
  int pages = 0;

  static const _host = 'public.bn.files.1drv.com';

  @override
  http.Response refused() => FakeCloud.reply({
    'error': {'code': 'InvalidAuthenticationToken', 'message': 'expired'},
  }, 401);

  static http.Response _gone() => FakeCloud.reply({
    'error': {'code': 'itemNotFound', 'message': 'gone'},
  }, 404);

  @override
  http.Response? open(http.BaseRequest r) {
    if (r.url.host != _host) return null;
    need(!r.headers.containsKey('authorization'), 'a token for the file host');
    final id = addresses[r.url.path];
    final f = files.values.where((f) => f.id == id).firstOrNull;
    return f == null ? http.Response('', 401) : bytesOf(f, r);
  }

  @override
  http.Response answer(http.BaseRequest r, Uint8List body) {
    need(r.url.host == 'graph.microsoft.com' && r.method == 'GET', '${r.url}');
    final path = r.url.pathSegments;
    need(path.first == 'v1.0' && path[1] == 'me', '${r.url}');
    if (path.length == 2) {
      return FakeCloud.reply({
        'id': 'u1',
        'displayName': 'Reader',
        'mail': null, // as personal accounts have it
        'userPrincipalName': email,
      });
    }
    need(path[2] == 'drive', '${r.url}');
    final top = path[3] == 'root';
    need(top || path[3] == 'items', '${r.url}');
    final id = top ? folderId('') : path[4];
    switch (path.last) {
      case 'children':
        if (locked.contains(id)) {
          return FakeCloud.reply({
            'error': {'code': 'accessDenied', 'message': 'locked'},
          }, 403);
        }
        final q = r.url.queryParameters;
        return _children(id, int.parse(q[r'$skiptoken'] ?? '0'));
      case 'content':
        final f = files.values.where((f) => f.id == id).firstOrNull;
        if (f == null) return _gone();
        if (direct) return bytesOf(f, r);
        need(!(r as http.Request).followRedirects, 'the token would follow');
        final to = '/y4m${_given++}';
        addresses[to] = f.id;
        return http.Response(
          '',
          302,
          headers: {'location': 'https://$_host$to'},
        );
    }
    throw StateError('No such call: ${r.url}');
  }

  http.Response _children(String id, int from) {
    final here = inside(id);
    if (here == null) return _gone();
    final all = [
      for (final path in here.folders)
        {
          'id': folderId(path),
          'name': path.split('/').last,
          'size': 1,
          'cTag': 'c1',
          'folder': {'childCount': 1},
          'lastModifiedDateTime': '2026-11-01T10:00:00Z',
        },
      for (final MapEntry(:key, :value) in here.files)
        {
          'id': value.id,
          'name': key.split('/').last,
          'size': value.bytes.length,
          'file': {'mimeType': 'application/octet-stream'},
          'eTag': 'e${key.hashCode}',
          'cTag': value.rev,
          'lastModifiedDateTime': when(key),
        },
      // Somebody else's folder, added to this one: neither file nor folder.
      if (id == folderId('')) {'id': 'far', 'name': 'Shared', 'remoteItem': {}},
    ];
    final to = from + pageSize;
    return FakeCloud.reply({
      'value': all.skip(from).take(pageSize).toList(),
      if (to < all.length)
        '@odata.nextLink':
            'https://graph.microsoft.com/v1.0/me/drive/'
            '${id == folderId('') ? 'root' : 'items/${Uri.encodeComponent(id)}'}'
            '/children?\$skiptoken=$to',
    });
  }
}
