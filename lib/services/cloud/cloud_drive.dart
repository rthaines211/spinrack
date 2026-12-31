import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../models/server_source.dart' show SourceType;
import '../app_logger.dart';

/// Why a cloud didn't answer as hoped. [signIn]: its permission is gone, only
/// signing in again helps. [network]: nothing answered. [busy]: it asked for a
/// break and waiting didn't help. [gone]: the file or folder isn't there.
enum CloudProblem { signIn, network, busy, gone, other }

class CloudException implements Exception {
  final CloudProblem problem;

  /// For the log. Never a token.
  final String detail;
  const CloudException(this.problem, [this.detail = '']);
  @override
  String toString() => 'CloudException(${problem.name}, $detail)';
}

/// [problem] for a person. [cloud] is what they call it: Dropbox.
String cloudProblemText(CloudProblem problem, String cloud) =>
    switch (problem) {
      _ when cloud == SourceType.networkDrive.label =>
        networkProblemText(problem),
      CloudProblem.signIn =>
        '$cloud needs you to sign in again. Go to More, then Servers.',
      CloudProblem.network => 'Couldn\'t reach $cloud. Check your connection.',
      CloudProblem.busy => '$cloud is busy. Try again in a minute.',
      CloudProblem.gone => 'It isn\'t in $cloud any more.',
      CloudProblem.other => '$cloud didn\'t answer as expected. Try again.',
    };

/// The same for a shared folder at home, which has no company behind it.
String networkProblemText(CloudProblem problem) => switch (problem) {
      CloudProblem.signIn =>
        'Your network drive needs you to sign in again. Go to More, then '
            'Servers.',
      CloudProblem.network =>
        'Couldn\'t reach your network drive. Check that it\'s on, and that '
            'you\'re on the same Wi-Fi.',
      CloudProblem.busy => 'Your network drive is busy. Try again in a minute.',
      CloudProblem.gone => 
        'It isn\'t on your network drive any more, or you\'re not allowed to '
            'see it.',
      CloudProblem.other =>
        'Your network drive didn\'t answer as expected. Try again.',
    };

/// Whose cloud it is: [label] is the address or name the person knows.
typedef CloudAccount = ({String id, String label});

/// Where to GET a file's bytes. The address takes a `Range` header, and is
/// good for a while, not for ever.
typedef CloudFileAddress = ({Uri url, Map<String, String> headers});

/// A folder of a cloud. [path] is for showing ("/Comics/Saga", empty for the
/// whole cloud); the cloud knows it by [id].
class CloudFolder {
  final String id;
  final String path;
  const CloudFolder({required this.id, required this.path});

  bool get isWhole => path.isEmpty;
  String get name => isWhole ? '' : p.posix.basename(path);

  String encode() => jsonEncode({'id': id, 'path': path});

  static CloudFolder? decode(String? text) {
    try {
      final j = jsonDecode(text ?? '') as Map<String, dynamic>;
      return CloudFolder(id: j['id'] as String, path: j['path'] as String);
    } catch (_) {
      return null;
    }
  }
}

/// A comic file in a cloud. [folder] is where it is below the library folder
/// ("Image/Saga", empty at the top); [stamp] changes when the file does.
class CloudFile {
  final String id;
  final String name;
  final String folder;
  final int size;
  final String stamp;
  final DateTime? modified;

  const CloudFile({
    required this.id,
    required this.name,
    this.folder = '',
    this.size = 0,
    this.stamp = '',
    this.modified,
  });

  CloudFile inFolder(String folder) => CloudFile(
      id: id,
      name: name,
      folder: folder,
      size: size,
      stamp: stamp,
      modified: modified);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'folder': folder,
        'size': size,
        'stamp': stamp,
        'modified': modified?.toIso8601String(),
      };

  factory CloudFile.fromJson(Map<String, dynamic> j) => CloudFile(
        id: j['id'] as String,
        name: j['name'] as String,
        folder: j['folder'] as String,
        size: j['size'] as int,
        stamp: j['stamp'] as String,
        modified: DateTime.tryParse(j['modified'] as String? ?? ''),
      );
}

/// What is directly in a folder, comics and folders only.
typedef CloudListing = ({List<CloudFolder> folders, List<CloudFile> files});

const _comicTypes = {'.cbz', '.cbr', '.cb7', '.cbt', '.pdf', '.epub'};

/// Whether [name] is a comic by its name. Not `.zip`: people keep other things
/// in those. Dot files are a Mac's leftovers ("._Saga 001.cbz").
bool isCloudComic(String name) =>
    !name.startsWith('.') &&
    _comicTypes.contains(p.extension(name).toLowerCase());

/// What makes one cloud different from another when signing in: public client
/// (PKCE), so there is no secret in the app.
class CloudOAuth {
  final String clientId;
  final Uri authorize;
  final Uri token;
  final String redirect;
  final String scope;

  /// Sent with the sign-in page's address.
  final Map<String, String> extra;

  const CloudOAuth({
    required this.clientId,
    required this.authorize,
    required this.token,
    required this.redirect,
    required this.scope,
    this.extra = const {},
  });

  String get redirectScheme => redirect.substring(0, redirect.indexOf(':'));
}

/// The refresh tokens, in the keychain under the source's id. Not part of
/// `ServerSource`: a cloud can hand out a new one at any time, and a changed
/// source would rebuild the sync around it.
class CloudTokenStore {
  const CloudTokenStore();
  static const _storage = FlutterSecureStorage(
      mOptions: MacOsOptions(useDataProtectionKeyChain: false));
  static String _key(String sourceId) => 'source_cred_${sourceId}_cloud';

  Future<String?> read(String sourceId) => _storage.read(key: _key(sourceId));
  Future<void> write(String sourceId, String token) =>
      _storage.write(key: _key(sourceId), value: token);
  Future<void> delete(String sourceId) => _storage.delete(key: _key(sourceId));
}

/// One sign-in: the page to open, and [finish] for what it sends back.
class CloudSignIn {
  final CloudOAuth oauth;
  final String _verifier;
  final String _state;
  CloudSignIn(this.oauth)
      : _verifier = _random(48),
        _state = _random(16);

  static String _random(int bytes) {
    final r = Random.secure();
    return base64Url
        .encode([for (var i = 0; i < bytes; i++) r.nextInt(256)])
        .replaceAll('=', '');
  }

  Uri get page => oauth.authorize.replace(queryParameters: {
        'client_id': oauth.clientId,
        'response_type': 'code',
        'redirect_uri': oauth.redirect,
        'scope': oauth.scope,
        'state': _state,
        'code_challenge': base64Url
            .encode(sha256.convert(ascii.encode(_verifier)).bytes)
            .replaceAll('=', ''),
        'code_challenge_method': 'S256',
        ...oauth.extra,
      });

  /// Trades [callback]'s code for tokens. Null when the person said no.
  Future<CloudTokens?> finish(Uri callback, http.Client client) async {
    final q = callback.queryParameters;
    // Checked first: an answer to somebody else's sign-in is never used.
    if (q['state'] != _state) {
      throw const CloudException(CloudProblem.other, 'state mismatch');
    }
    if (q['error'] == 'access_denied') return null;
    final code = q['code'];
    if (code == null) {
      throw CloudException(CloudProblem.other, 'no code: ${q['error']}');
    }
    return requestTokens(client, oauth, {
      'grant_type': 'authorization_code',
      'code': code,
      'code_verifier': _verifier,
      'redirect_uri': oauth.redirect,
    });
  }
}

typedef CloudTokens = ({String access, String? refresh, DateTime expires});

Future<CloudTokens> requestTokens(
    http.Client client, CloudOAuth oauth, Map<String, String> body) async {
  final http.Response res;
  try {
    res = await client.post(oauth.token, body: {
      'client_id': oauth.clientId,
      ...body
    }).timeout(const Duration(seconds: 30));
  } catch (e) {
    throw CloudException(CloudProblem.network, e.runtimeType.toString());
  }
  if (res.statusCode == 200) {
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    return (
      access: j['access_token'] as String,
      refresh: j['refresh_token'] as String?,
      // A minute early, so none runs out on its way.
      expires: DateTime.now().add(
          Duration(seconds: max(0, (j['expires_in'] as num? ?? 3600).toInt() - 60))),
    );
  }
  String? error;
  try {
    error = (jsonDecode(res.body) as Map<String, dynamic>)['error'] as String?;
  } catch (_) {}
  // Only this says the permission is gone; anything else can pass.
  throw CloudException(
      error == 'invalid_grant' || error == 'interaction_required'
          ? CloudProblem.signIn
          : CloudProblem.other,
      'token ${res.statusCode} $error');
}

/// One person's cloud. The three implementations say how to list and where a
/// file's bytes are; tokens, waiting and ranges are here.
abstract class CloudDrive {
  CloudDrive({
    required this.oauth,
    required this.sourceId,
    required this.client,
    this.tokens = const CloudTokenStore(),
    CloudTokens? signedIn,
  }) : _access = signedIn;

  final CloudOAuth oauth;
  final String sourceId;
  final http.Client client;
  final CloudTokenStore tokens;

  /// Told whether the cloud was reached, by every request: the app's idea of
  /// being online while this cloud is the active source.
  void Function(bool reached)? onOutcome;

  CloudTokens? _access;
  Future<String>? _refreshing;

  /// The whole cloud.
  CloudFolder get root;

  /// Whether all of it can be the library, not only a folder.
  bool get takesWhole => true;

  /// Reads the last listing and gives it to [learn], for a drive that needs it
  /// to find a file.
  Future<List<CloudFile>> Function()? recall;

  /// [files] are what [folder] holds.
  void learn(CloudFolder folder, List<CloudFile> files) {}

  /// Nothing more is asked of it.
  void close() {}

  Future<CloudAccount> account();

  /// What is directly in [folder].
  Future<CloudListing> list(CloudFolder folder);

  /// Every comic below [folder], with [CloudFile.folder] set.
  Future<List<CloudFile>> comics(CloudFolder folder,
      {void Function(int found)? onProgress});

  /// Where [id]'s bytes are. [fresh]: the last address was refused.
  Future<CloudFileAddress> address(String id, {bool fresh = false});

  /// Takes the app's permission back, where the cloud has a way to.
  Future<void> revoke() async {}

  /// The person signed in (again): what comes next uses [t].
  Future<void> use(CloudTokens t) async {
    if (t.refresh == null) {
      throw const CloudException(CloudProblem.other, 'no refresh token');
    }
    await tokens.write(sourceId, t.refresh!);
    _access = t;
  }

  /// A token that works now. [not]: one that was just refused.
  Future<String> accessToken({String? not}) {
    final a = _access;
    if (a != null && a.access != not && DateTime.now().isBefore(a.expires)) {
      return Future.value(a.access);
    }
    return _refreshing ??=
        _refresh().whenComplete(() => _refreshing = null);
  }

  String? _handedOut;

  /// A token to put in an address's headers. [fresh]: the one handed out last
  /// was refused.
  Future<String> bearer(bool fresh) async =>
      _handedOut = await accessToken(not: fresh ? _handedOut : null);

  Future<String> _refresh() async {
    final refresh = await tokens.read(sourceId);
    if (refresh == null) {
      throw const CloudException(CloudProblem.signIn, 'no refresh token');
    }
    try {
      final t = await requestTokens(client, oauth,
          {'grant_type': 'refresh_token', 'refresh_token': refresh});
      if (t.refresh != null && t.refresh != refresh) {
        await tokens.write(sourceId, t.refresh!);
      }
      _access = t;
      return t.access;
    } on CloudException catch (e) {
      onOutcome?.call(e.problem != CloudProblem.network);
      rethrow;
    }
  }

  /// Sends what [build] makes with a token in it, and again after a refused
  /// token or the break a busy cloud asks for. Throws [CloudException] for
  /// anything that isn't a success. With [redirects] being sent elsewhere is
  /// one.
  Future<http.StreamedResponse> send(
      http.BaseRequest Function(String token) build,
      {Duration timeout = const Duration(seconds: 30),
      bool redirects = false}) async {
    String? refused;
    var waits = 0;
    while (true) {
      final token = await accessToken(not: refused);
      final res = await sendOnce(build(token), timeout: timeout);
      final code = res.statusCode;
      if (code >= 200 && code < (redirects ? 400 : 300)) return res;
      if (code == 401 && refused == null) {
        unawaited(res.stream.drain<void>().catchError((_) {}));
        refused = token;
        continue;
      }
      if ((code == 429 || code == 503) && waits < 3) {
        unawaited(res.stream.drain<void>().catchError((_) {}));
        final asked = int.tryParse(res.headers['retry-after'] ?? '');
        // Longer than this is not worth a person's wait.
        if (asked != null && asked > 30) {
          throw CloudException(CloudProblem.busy, 'retry after $asked');
        }
        await pause(Duration(seconds: asked ?? 1 << waits));
        waits++;
        continue;
      }
      final e = await problemOf(res);
      // Said in the body, not in the number.
      if (e.problem == CloudProblem.busy && waits < 3) {
        await pause(Duration(seconds: 1 << waits));
        waits++;
        continue;
      }
      throw e;
    }
  }

  /// Every comic below [top] for a cloud with no listing that goes all the way
  /// down: folder by folder, a few at once.
  Future<List<CloudFile>> crawl(CloudFolder top,
      {void Function(int found)? onProgress, int atOnce = 4}) async {
    final found = <CloudFile>[];
    // A shortcut can lead back up.
    final seen = {top.id};
    var level = [(folder: top, below: '')];
    while (level.isNotEmpty) {
      final next = <({CloudFolder folder, String below})>[];
      for (var i = 0; i < level.length; i += atOnce) {
        final some = level.skip(i).take(atOnce).toList();
        final listings = await Future.wait([
          for (final f in some)
            list(f.folder).then<CloudListing>((l) => l, onError: (Object e) {
              // Deleted or locked since its parent was listed. Anything else
              // ends it: half a library would take the rest off the shelf.
              if (e is CloudException &&
                  e.problem == CloudProblem.gone &&
                  f.folder.id != top.id) {
                return (folders: <CloudFolder>[], files: <CloudFile>[]);
              }
              throw e;
            }),
        ]);
        for (final (n, l) in listings.indexed) {
          final below = some[n].below;
          found.addAll([for (final f in l.files) f.inFolder(below)]);
          for (final f in l.folders) {
            if (!seen.add(f.id)) continue;
            next.add((
              folder: f,
              below: below.isEmpty ? f.name : '$below/${f.name}'
            ));
          }
        }
        onProgress?.call(found.length);
      }
      level = next;
    }
    // Two ways to one file: it is one comic.
    final ids = <String>{};
    return [for (final f in found) if (ids.add(f.id)) f];
  }

  /// Tests don't wait.
  Future<void> pause(Duration d) => Future.delayed(d);

  Future<http.StreamedResponse> sendOnce(http.BaseRequest request,
      {Duration timeout = const Duration(seconds: 30)}) async {
    try {
      final res = await client.send(request).timeout(timeout);
      onOutcome?.call(true);
      return res;
    } catch (e) {
      onOutcome?.call(false);
      throw CloudException(CloudProblem.network, e.runtimeType.toString());
    }
  }

  /// What a refusal means; a cloud with its own error bodies says more.
  Future<CloudException> problemOf(http.StreamedResponse res) async {
    var body = '';
    try {
      body = await res.stream.bytesToString();
    } catch (_) {}
    AppLogger.instanceOrNull?.http(
        level: LogLevel.warn,
        message: 'cloud ${res.statusCode}',
        context: {
          'host': res.request?.url.host,
          'path': res.request?.url.path,
          'body': body.length > 300 ? body.substring(0, 300) : body,
        });
    return CloudException(
        problemFor(res.statusCode, body), '${res.statusCode}');
  }

  CloudProblem problemFor(int status, String body) => switch (status) {
        401 => CloudProblem.signIn,
        404 || 410 => CloudProblem.gone,
        429 || 503 => CloudProblem.busy,
        _ => CloudProblem.other,
      };

  Future<Map<String, dynamic>> json(
      http.BaseRequest Function(String token) build) async {
    final res = await send(build);
    try {
      return jsonDecode(await res.stream
          .bytesToString()
          .timeout(const Duration(seconds: 60))) as Map<String, dynamic>;
    } on FormatException {
      throw const CloudException(CloudProblem.other, 'not JSON');
    } catch (e) {
      throw CloudException(CloudProblem.network, e.runtimeType.toString());
    }
  }

  /// How long files were when they were last listed, by id: where [read] looks
  /// for a file's end.
  final sizes = <String, int>{};

  /// [length] bytes of [id] from [start], or its last [length] when [start] is
  /// null, and how long the file is. A file shorter than that gives what it
  /// has.
  Future<({Uint8List bytes, int total})> read(String id,
      {int? start, required int length}) async {
    if (start != null) return _range(id, start, length);
    // Not a `bytes=-n` range: a cloud that doesn't do those sends it all.
    var size = sizes[id] ?? 0;
    while (true) {
      final got = size == 0
          ? await _range(id, 0, 1) // only to learn how long it is
          : await _range(id, max(0, size - length), length);
      if (got.total == size) return got;
      size = sizes[id] = got.total;
      if (size == 0) return got;
    }
  }

  Future<({Uint8List bytes, int total})> _range(
      String id, int start, int length) async {
    final range = 'bytes=$start-${start + length - 1}';
    var fresh = false, waited = false;
    while (true) {
      final a = await address(id, fresh: fresh);
      final res = await sendOnce(http.Request('GET', a.url)
        ..headers.addAll({...a.headers, 'Range': range}));
      final code = res.statusCode;
      if (code == 206 || code == 200) {
        final Uint8List bytes;
        try {
          bytes = await res.stream
              .timeout(const Duration(seconds: 30))
              .toBytesWithin(maxRangeBytes);
        } on CloudException {
          rethrow;
        } catch (e) {
          onOutcome?.call(false);
          throw CloudException(CloudProblem.network, e.runtimeType.toString());
        }
        if (code == 200) {
          // The range was ignored: this is the whole file.
          final to = min(bytes.length, start + length);
          return (
            bytes: Uint8List.sublistView(bytes, min(start, to), to),
            total: bytes.length
          );
        }
        final total = int.tryParse(
            res.headers['content-range']?.split('/').last ?? '');
        return (bytes: bytes, total: total ?? start + bytes.length);
      }
      if (code == 416) {
        // Past its end: it got shorter, or is empty.
        unawaited(res.stream.drain<void>().catchError((_) {}));
        final total = int.tryParse(
            res.headers['content-range']?.split('/').last ?? '');
        if (total != null) return (bytes: Uint8List(0), total: total);
        if (start == 0) return (bytes: Uint8List(0), total: 0);
        return _range(id, 0, 1).then((r) => (bytes: Uint8List(0), total: r.total));
      }
      // A token or an address that ran out: once more with a new one.
      if (!fresh && const {401, 404, 410}.contains(code)) {
        unawaited(res.stream.drain<void>().catchError((_) {}));
        fresh = true;
        continue;
      }
      if (code == 429 || code == 503) {
        unawaited(res.stream.drain<void>().catchError((_) {}));
        final asked = int.tryParse(res.headers['retry-after'] ?? '') ?? 2;
        if (waited || asked > 30) {
          throw const CloudException(CloudProblem.busy, 'read');
        }
        await pause(Duration(seconds: asked));
        waited = true;
        continue;
      }
      final e = await problemOf(res);
      if (e.problem == CloudProblem.busy && !waited) {
        await pause(const Duration(seconds: 2));
        waited = true;
        continue;
      }
      if (code == 403 && !fresh && e.problem != CloudProblem.busy) {
        fresh = true;
        continue;
      }
      throw e;
    }
  }
}

/// The most one read may bring back: a page is a few MB, and a server that
/// ignores ranges must not fill the memory with a whole omnibus.
const maxRangeBytes = 256 * 1024 * 1024;

extension on Stream<List<int>> {
  Future<Uint8List> toBytesWithin(int most) async {
    final out = BytesBuilder(copy: false);
    await for (final chunk in this) {
      out.add(chunk);
      if (out.length > most) {
        throw const CloudException(CloudProblem.other, 'answer too large');
      }
    }
    return out.takeBytes();
  }
}

/// JSON that is safe in an HTTP header: every character above ASCII escaped.
String asciiJson(Object value) => jsonEncode(value).replaceAllMapped(
    RegExp(r'[\u007f-\uffff]'),
    (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}');

/// `application/json` POST with a token.
http.Request jsonPost(Uri url, String token, Object? body) =>
    http.Request('POST', url)
      ..headers[HttpHeaders.authorizationHeader] = 'Bearer $token'
      ..headers[HttpHeaders.contentTypeHeader] = 'application/json'
      ..body = jsonEncode(body);
