import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../app_logger.dart';
import '../smb/ntlm.dart';
import '../smb/smb_client.dart';
import 'cloud_drive.dart';
import 'clouds.dart';

/// Where a network drive is and who signs in to it. It holds the password, so
/// it is only ever kept in `CloudTokenStore` (the keychain).
class NetworkLogin {
  final String host;
  final int port;

  /// The one folder to show at the top ("Comics", "Media/Comics"), for a
  /// server that won't list what it shares. Empty: all of them.
  final String folder;
  final String user;
  final String password;

  const NetworkLogin(
      {required this.host,
      this.port = 445,
      this.folder = '',
      this.user = '',
      this.password = ''});

  /// [address] as people have it: `nas.local`, `192.168.1.5/Comics`,
  /// `smb://nas/Comics`, `\\NAS\Comics`. Null when there is no server in it.
  static NetworkLogin? parse(String address,
      {String user = '', String password = ''}) {
    var a = address.trim().replaceAll(r'\', '/');
    final scheme = RegExp(r'^([a-z]+)://', caseSensitive: false).firstMatch(a);
    if (scheme != null) {
      if (!const {'smb', 'cifs'}.contains(scheme[1]!.toLowerCase())) {
        return null;
      }
      a = a.substring(scheme.end);
      // Only a copied smb:// address is written with %20.
      try {
        a = Uri.decodeComponent(a);
      } catch (_) {}
    }
    final parts = a.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    var host = parts.first;
    host = host.substring(host.lastIndexOf('@') + 1);
    var port = 445;
    final colon = RegExp(r'^([^:]+):(\d+)$').firstMatch(host);
    if (colon != null) {
      host = colon[1]!;
      port = int.parse(colon[2]!);
    }
    if (host.isEmpty ||
        port < 1 ||
        port > 65535 ||
        host.contains(RegExp(r'[\s?#]'))) {
      return null;
    }
    return NetworkLogin(
        host: host,
        port: port,
        folder: parts.skip(1).join('/'),
        user: user.trim(),
        password: password);
  }

  /// What the Servers page calls it.
  String get label => user.isEmpty ? host : '$user on $host';

  /// The address, as [parse] reads it.
  String get address => [
        port == 445 ? host : '$host:$port',
        if (folder.isNotEmpty) folder,
      ].join('/');

  /// A PC in a company's network wants `DOMAIN\name`.
  SmbLogin get smb {
    final at = user.indexOf(r'\');
    return SmbLogin(
        user: user.substring(at + 1),
        domain: at < 0 ? '' : user.substring(0, at),
        password: password);
  }

  String encode() => jsonEncode({
        'host': host,
        'port': port,
        'folder': folder,
        'user': user,
        'password': password,
      });

  static NetworkLogin? decode(String? text) {
    try {
      final j = jsonDecode(text!) as Map<String, dynamic>;
      return NetworkLogin(
          host: j['host'] as String,
          port: j['port'] as int,
          folder: j['folder'] as String,
          user: j['user'] as String,
          password: j['password'] as String);
    } catch (_) {
      return null;
    }
  }

  /// The login in the shape a cloud's sign-in has, so it is kept and replaced
  /// the same way.
  CloudTokens get tokens =>
      (access: '', refresh: encode(), expires: DateTime.now());
}

/// A shared folder of a Mac, a PC or a NAS (SMB) as a [CloudDrive]: read only,
/// with everything a cloud has except the internet.
///
/// A file's id is made from its path, because servers don't agree on any other
/// name for it: a file that is moved or renamed starts over.
class NetworkDrive extends CloudDrive {
  NetworkDrive({
    required super.sourceId,
    required super.client,
    super.tokens,
    super.signedIn,
  })  : _login = NetworkLogin.decode(signedIn?.refresh),
        super(oauth: _noOAuth);

  static final _noOAuth = CloudOAuth(
      clientId: '',
      authorize: Uri(),
      token: Uri(),
      redirect: ':',
      scope: '');

  /// Addresses of files here, for the downloader: [NetworkFileClient].
  static const scheme = 'networkdrive';

  /// Deeper than any shelf: a link that leads back up would go on for ever.
  static const _deepest = 14;

  NetworkLogin? _login;
  Future<SmbClient>? _smb;
  bool _closed = false;

  /// Every path the app knows, by id.
  final _paths = <String, String>{};

  @override
  CloudFolder get root => const CloudFolder(id: '', path: '');

  /// Everything a NAS shares is mostly not comics, and slow to look through.
  @override
  bool get takesWhole => false;

  static String idOf(String path) =>
      sha256.convert(utf8.encode(path)).toString().substring(0, 32);

  static String _join(Iterable<String> parts) =>
      parts.where((s) => s.isNotEmpty).join('/');

  static (String share, String path) _split(String path) {
    final at = path.indexOf('/');
    return at < 0
        ? (path, '')
        : (path.substring(0, at), path.substring(at + 1));
  }

  @override
  void learn(CloudFolder folder, List<CloudFile> files) {
    for (final f in files) {
      _paths[f.id] = _join([folder.id, f.folder, f.name]);
    }
  }

  Future<String> _path(String id) async {
    // After a cold start: reading the last listing calls [learn].
    if (_paths[id] == null) await recall?.call();
    return _paths[id] ??
        (throw const CloudException(CloudProblem.gone, 'not listed'));
  }

  @override
  Future<void> use(CloudTokens t) async {
    await super.use(t);
    _login = NetworkLogin.decode(t.refresh);
    _hangUp();
  }

  @override
  void close() {
    _closed = true;
    _hangUp();
  }

  void _hangUp() {
    final smb = _smb;
    _smb = null;
    smb?.then((s) => s.close(), onError: (_) {});
  }

  Future<SmbClient> _connect() async {
    if (_closed) throw const SmbException(SmbProblem.lost, 'closed');
    final login =
        _login ??= NetworkLogin.decode(await tokens.read(sourceId));
    if (login == null) {
      throw const SmbException(SmbProblem.login, 'no login kept');
    }
    return SmbClient.connect(login.host, login.smb, port: login.port);
  }

  Future<SmbClient> _open() async {
    final known = _smb;
    if (known != null) {
      final s = await known;
      if (!s.isClosed) return s;
      if (identical(_smb, known)) _smb = null;
    }
    final smb = _smb ??= _connect();
    try {
      return await smb;
    } catch (_) {
      if (identical(_smb, smb)) _smb = null;
      rethrow;
    }
  }

  /// Runs [job] on the connection, and once more on a new one when it was
  /// lost: iOS ends it whenever the app sleeps.
  Future<T> _with<T>(Future<T> Function(SmbClient smb) job) async {
    for (var again = false;; again = true) {
      final before = _smb;
      SmbClient? smb;
      try {
        smb = await _open();
        final out = await job(smb);
        onOutcome?.call(true);
        return out;
      } on SmbException catch (e) {
        if (e.problem == SmbProblem.lost) {
          smb?.close();
          // Not when a fresh connection failed: then nobody is there.
          if (smb != null && before != null && !again && !_closed) continue;
        }
        onOutcome?.call(e.problem != SmbProblem.lost);
        AppLogger.instanceOrNull?.http(
            level: LogLevel.warn,
            message: 'network drive',
            context: {'error': e.toString()});
        throw _said(e);
      }
    }
  }

  static CloudException _said(SmbException e) => CloudException(
      switch (e.problem) {
        SmbProblem.login => CloudProblem.signIn,
        // A folder that isn't theirs is left out, like one that is gone.
        SmbProblem.denied || SmbProblem.gone => CloudProblem.gone,
        SmbProblem.lost => CloudProblem.network,
        SmbProblem.unsupported || SmbProblem.other => CloudProblem.other,
      },
      e.toString());

  /// Whose it is; also how the app asks whether it is there.
  @override
  Future<CloudAccount> account() async {
    await _with((smb) => smb.echo());
    final label = _login!.label;
    return (id: label, label: label);
  }

  /// What servers keep for themselves among people's folders.
  static bool _isShown(String name) =>
      !name.startsWith('.') &&
      !const {
        '@eadir',
        '@recycle',
        '#recycle',
        '#snapshot',
        r'$recycle.bin',
        'system volume information',
        'lost+found',
      }.contains(name.toLowerCase());

  @override
  Future<CloudListing> list(CloudFolder folder) async {
    CloudFolder at(String path) => CloudFolder(id: path, path: '/$path');
    if (folder.isWhole) {
      final shares = await _with((smb) async {
        final only = _login!.folder;
        if (only.isEmpty) return smb.shares();
        final (share, path) = _split(only);
        await smb.list(share, path); // says now that it isn't there
        return [only];
      });
      return (
        folders: [for (final s in shares) if (_isShown(s)) at(s)],
        files: <CloudFile>[]
      );
    }
    final (share, path) = _split(folder.id);
    final found = await _with((smb) => smb.list(share, path));
    final deep = '/'.allMatches(folder.id).length >= _deepest;
    final files = [
      for (final e in found)
        if (!e.isFolder && isCloudComic(e.name))
          CloudFile(
            id: idOf('${folder.id}/${e.name}'),
            name: e.name,
            size: e.size,
            stamp: '${e.size}-${e.modified.millisecondsSinceEpoch}',
            modified: e.modified,
          ),
    ];
    learn(folder, files);
    return (
      folders: [
        for (final e in found)
          if (e.isFolder && !e.isLink && !deep && _isShown(e.name))
            at('${folder.id}/${e.name}'),
      ],
      files: files
    );
  }

  @override
  Future<List<CloudFile>> comics(CloudFolder folder,
          {void Function(int found)? onProgress}) =>
      crawl(folder, onProgress: onProgress);

  @override
  Future<({Uint8List bytes, int total})> read(String id,
      {int? start, required int length}) async {
    final (share, path) = _split(await _path(id));
    return _with((smb) async {
      final f = await smb.open(share, path);
      try {
        final bytes = await smb.read(
            f,
            start ?? max(0, f.size - length),
            min(length, maxRangeBytes));
        return (bytes: bytes, total: f.size);
      } finally {
        smb.closeFile(f);
      }
    });
  }

  /// The whole file, a piece at a time.
  Stream<List<int>> _whole(String id, int size) async* {
    const piece = 1024 * 1024;
    for (var at = 0; at < size;) {
      final got = await read(id, start: at, length: piece);
      if (got.bytes.isEmpty || got.total != size) {
        throw const CloudException(CloudProblem.other, 'changed while read');
      }
      yield got.bytes;
      at += got.bytes.length;
    }
  }

  Future<http.StreamedResponse> _respond(http.BaseRequest request) async {
    final id = request.url.pathSegments.last;
    try {
      final size = (await read(id, start: 0, length: 1)).total;
      return http.StreamedResponse(_whole(id, size), 200,
          contentLength: size, request: request);
    } on CloudException catch (e) {
      return http.StreamedResponse(const Stream.empty(),
          e.problem == CloudProblem.gone ? 404 : 503,
          request: request);
    }
  }

  @override
  Future<CloudFileAddress> address(String id, {bool fresh = false}) async {
    await _path(id); // says now that it isn't there
    return (
      url: Uri(scheme: scheme, path: '/$sourceId/$id'),
      headers: const <String, String>{},
    );
  }
}

/// An HTTP client that also fetches a network drive's files, so downloads and
/// "open a CBR" work as they do everywhere else.
class NetworkFileClient extends http.BaseClient {
  NetworkFileClient(this._web);
  final http.Client _web;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.scheme != NetworkDrive.scheme) return _web.send(request);
    final drive = Clouds.opened(request.url.pathSegments.first);
    return drive is NetworkDrive
        ? drive._respond(request)
        : http.StreamedResponse(const Stream.empty(), 404, request: request);
  }

  @override
  void close() => _web.close();
}
