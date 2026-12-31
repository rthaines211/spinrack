import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:file/file.dart' as f;
import 'package:file/memory.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/platform.dart';
import 'cloud/clouds.dart';
import 'local_pages.dart';

/// Adds the active source's credentials to requests for that source's URLs
/// (same scheme, host, port and base path), and to nothing else. Image
/// loads (covers, pages, prefetch) and cover sync go through it, so no
/// widget has to pass headers.
class SourceAuthClient extends http.BaseClient {
  SourceAuthClient([http.Client? inner]) : _inner = inner ?? http.Client();
  final http.Client _inner;

  static Uri? _base;
  static Map<String, String> _headers = const {};

  /// Called whenever the active source (or its loaded credentials) changes.
  /// [localDir] is a local source's library (`<docs>/downloads/<sourceId>`).
  /// [cloud] answers a cloud's own `<cloud>:/comics/…` addresses.
  static void use(String baseUrl, Map<String, String> headers,
      {String? localDir, CloudPages? cloud}) {
    _cloud = cloud;
    _base = baseUrl.isEmpty ? null : Uri.parse(baseUrl);
    _headers = headers;
    _localDir = localDir;
  }

  static String? _localDir;
  static CloudPages? _cloud;

  /// A local source has no server: its `local:/comics/<id>/cover` and
  /// `local:/comics/<id>/pages/<n>` URLs are the imported page files, so
  /// every cover widget works unchanged.
  /// ponytail: the image cache keeps a second copy of each cover it shows.
  static http.StreamedResponse _local(http.BaseRequest request) {
    final seg = request.url.pathSegments;
    final dir = _localDir;
    File? file;
    if (dir != null &&
        seg.length >= 3 &&
        seg[0] == 'comics' &&
        p.basename(seg[1]) == seg[1] &&
        seg[1] != '..') {
      final page = seg[2] == 'cover'
          ? 0
          : (seg[2] == 'pages' && seg.length == 4 ? int.tryParse(seg[3]) : null);
      if (page != null) {
        file = localPageFile(p.join(dir, seg[1], 'pages'), page);
      }
    }
    if (file == null || !file.existsSync()) {
      return http.StreamedResponse(const Stream.empty(), 404, request: request);
    }
    final ext = p.extension(file.path).toLowerCase().replaceFirst('.', '');
    return http.StreamedResponse(file.openRead(), 200,
        request: request,
        contentLength: file.lengthSync(),
        headers: {'content-type': 'image/${ext == 'jpg' ? 'jpeg' : ext}'});
  }

  static bool _ownedBySource(Uri url) {
    final base = _base;
    if (base == null) return false;
    final basePath = base.path.endsWith('/') ? base.path : '${base.path}/';
    return url.scheme == base.scheme &&
        url.host == base.host &&
        url.port == base.port &&
        (url.path == base.path || url.path.startsWith(basePath));
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.url.scheme == 'local') return Future.value(_local(request));
    if (!request.url.scheme.startsWith('http')) {
      final cloud = _cloud;
      return cloud != null && request.url.scheme == _base?.scheme
          ? cloud.respond(request)
          : Future.value(
              http.StreamedResponse(const Stream.empty(), 404, request: request));
    }
    if (_headers.isNotEmpty && _ownedBySource(request.url)) {
      request.headers.addAll(_headers);
    }
    return _inner.send(request);
  }
}

/// The app-wide image cache (same store as the package default), fetching
/// through [SourceAuthClient]. On the Mac, what this Mac's own server sends
/// ([ownServer]) is only passed on: it reads the comics from this very disk, so
/// a copy of each page there would be a second one.
class SourceImageCacheManager extends CacheManager with ImageCacheManager {
  /// [http] and [config] are for tests.
  factory SourceImageCacheManager({http.Client? http, Config? config}) {
    final client = http ?? SourceAuthClient();
    return SourceImageCacheManager._(
        client,
        config ??
            Config(DefaultCacheManager.key,
                fileService: HttpFileService(httpClient: client)));
  }
  SourceImageCacheManager._(this._http, super.config);
  final http.Client _http;

  /// Whether [url] is an address of the server this Mac runs.
  static bool ownServer(String url) {
    if (!isMac) return false;
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'http' &&
        uri.host == '127.0.0.1' &&
        SourceAuthClient._ownedBySource(uri);
  }

  /// What is on its way, by address: asked for twice, it's fetched once.
  final _coming = <String, Future<FileInfo>>{};

  /// As many at once as the package's own queue lets through.
  static const _atOnce = 10;
  int _running = 0;
  final _waiting = Queue<Completer<void>>();

  Future<FileInfo> _pass(String url, Map<String, String>? headers) =>
      _coming[url] ??= _fetch(url, headers).whenComplete(() {
        _coming.remove(url);
      });

  Future<FileInfo> _fetch(String url, Map<String, String>? headers) async {
    if (_running >= _atOnce) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future; // whoever finished left its place to this one
    } else {
      _running++;
    }
    try {
      final uri = Uri.parse(url);
      final answer = await _http.get(uri, headers: headers);
      if (answer.statusCode != 200) {
        throw HttpExceptionWithStatus(
            answer.statusCode, 'Invalid statusCode: ${answer.statusCode}',
            uri: uri);
      }
      final file = MemoryFileSystem().file('page');
      await file.writeAsBytes(answer.bodyBytes);
      return FileInfo(file, FileSource.Online, DateTime.now(), url,
          statusCode: 200);
    } finally {
      _waiting.isEmpty ? _running-- : _waiting.removeFirst().complete();
    }
  }

  @override
  Stream<FileResponse> getFileStream(String url,
          {String? key,
          Map<String, String>? headers,
          bool withProgress = false}) =>
      ownServer(url)
          ? Stream.fromFuture(_pass(url, headers))
          : super.getFileStream(url,
              key: key, headers: headers, withProgress: withProgress);

  @override
  Future<f.File> getSingleFile(String url,
          {String? key, Map<String, String>? headers}) async =>
      ownServer(url)
          ? (await _pass(url, headers)).file
          : super.getSingleFile(url, key: key, headers: headers);

  @override
  Future<FileInfo> downloadFile(String url,
          {String? key,
          Map<String, String>? authHeaders,
          bool force = false}) =>
      ownServer(url)
          ? _pass(url, authHeaders)
          : super.downloadFile(url,
              key: key, authHeaders: authHeaders, force: force);
}

const _copiesGonePref = 'mac_page_copies_gone';

/// Deletes the copies an older LCS saved of its own pages and covers, once:
/// nothing looks at them any more, so they would stay for good.
Future<void> deleteOldPageCopies(
    SharedPreferences prefs, BaseCacheManager cache) async {
  if (prefs.getBool(_copiesGonePref) ?? false) return;
  try {
    await cache.emptyCache();
    await prefs.setBool(_copiesGonePref, true);
  } catch (e) {
    debugPrint('old page copies: $e'); // tried again at the next start
  }
}
