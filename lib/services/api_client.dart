import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;
import 'package:http/http.dart' as http;
import '../models/other_apps.dart';
import '../models/comic_file.dart';
import '../models/series.dart';
import '../models/comic_info.dart';
import '../models/reading_progress.dart';
import '../models/bookmark.dart';
import '../models/chapter.dart';
import '../models/reader_settings.dart';
import '../models/collection.dart';
import '../models/facet_value.dart';
import '../models/lending.dart';
import '../models/smart_filter.dart';
import '../models/reading_session.dart';
import '../models/stats_summary.dart';
import '../models/scan_status.dart';
import '../models/seen_device.dart';
import '../models/sync_response.dart';
import '../models/review_item.dart';
import '../models/reading_queue.dart';
import '../models/chapter_candidate.dart';
import '../models/template_rename_result.dart';
import '../models/creator.dart';
import '../models/hidden_series.dart';
import '../models/creator_profile.dart';
import 'app_logger.dart';

typedef RequestOutcomeCallback = void Function(bool reachedServer);

class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// What [ApiClient.fetchReviewQueue] answers.
typedef ReviewAnswer = ({
  int count,
  List<ReviewItem> items,
  int waiting,
  String? problem,
  int setAside,
  MatchingNow? matching,
});

class ApiClient {
  final String baseUrl;
  final String deviceId;

  /// What LCS calls this device where it lists the ones connected ("iPad").
  final String? deviceName;
  final http.Client _httpClient;
  final RequestOutcomeCallback? onRequestOutcome;

  /// Told each time the server has taken what was read, or unread.
  final void Function()? onProgressSaved;

  /// The source's credentials, sent on every request.
  final Map<String, String> authHeaders;

  ApiClient({
    required this.baseUrl,
    required this.deviceId,
    this.deviceName,
    http.Client? httpClient,
    this.onRequestOutcome,
    this.onProgressSaved,
    this.authHeaders = const {},
  }) : _httpClient = httpClient ?? http.Client();

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'X-Device-ID': deviceId,
        'X-Device-Name': ?deviceName,
        ...authHeaders,
      };

  Future<http.Response> _request({
    required String method,
    required String path,
    Object? body,
    Duration timeout = const Duration(seconds: 30),
    bool quiet = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final stopwatch = Stopwatch()..start();
    if (!quiet) {
      AppLogger.instance.http(
        level: LogLevel.debug,
        message: '$method start',
        context: {'method': method, 'url': uri.toString()},
      );
    }
    try {
      late http.Response response;
      switch (method) {
        case 'GET':
          final req = http.Request('GET', uri)..headers.addAll(_headers);
          // One timeout over send + body: timing send() alone let a stalled
          // body hang forever, wedging the sync drain until relaunch.
          response = await _httpClient
              .send(req)
              .then(http.Response.fromStream)
              .timeout(timeout);
          break;
        case 'PUT':
          response = await _httpClient
              .put(uri, headers: _headers, body: jsonEncode(body))
              .timeout(timeout);
          break;
        case 'POST':
          response = await _httpClient
              .post(uri, headers: _headers, body: jsonEncode(body))
              .timeout(timeout);
          break;
        case 'DELETE':
          response = await _httpClient
              .delete(uri, headers: _headers)
              .timeout(timeout);
          break;
        case 'PATCH':
          final req = http.Request('PATCH', uri)
            ..headers.addAll(_headers)
            ..body = jsonEncode(body);
          // One timeout over send + body: timing send() alone let a stalled
          // body hang forever, wedging the sync drain until relaunch.
          response = await _httpClient
              .send(req)
              .then(http.Response.fromStream)
              .timeout(timeout);
          break;
        default:
          throw ArgumentError('Unsupported method: $method');
      }
      stopwatch.stop();
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      if (!ok || !quiet) {
        AppLogger.instance.http(
          level: ok ? LogLevel.info : LogLevel.warn,
          message: '$method ${response.statusCode}',
          context: {
            'method': method,
            'url': uri.toString(),
            'status': response.statusCode,
            'durationMs': stopwatch.elapsedMilliseconds,
            if (!ok) 'body': _truncate(response.body, 500),
          },
        );
      }
      _safeFireOutcome(true);
      return response;
    } catch (e) {
      if (e is SocketException ||
          e is TimeoutException ||
          e is HandshakeException ||
          e is http.ClientException) {
        _safeFireOutcome(false);
      }
      stopwatch.stop();
      AppLogger.instance.http(
        level: LogLevel.error,
        message: '$method failed',
        context: {
          'method': method,
          'url': uri.toString(),
          'durationMs': stopwatch.elapsedMilliseconds,
          'error': e.toString(),
          'errorType': e.runtimeType.toString(),
        },
      );
      rethrow;
    }
  }

  void _safeFireOutcome(bool reachedServer) {
    final cb = onRequestOutcome;
    if (cb == null) return;
    try {
      cb(reachedServer);
    } catch (_) {
      // Swallow caller-supplied callback errors — they must not affect
      // the HTTP request path or get logged as HTTP failures.
    }
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  Future<dynamic> _get(String path,
      {Duration timeout = const Duration(seconds: 60)}) async {
    final response = await _request(
      method: 'GET',
      path: path,
      timeout: timeout,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(response.body);
    }
    throw ApiException(response.statusCode, response.body);
  }

  /// For server adapters ([KomgaClient]): any method, JSON body in, decoded
  /// JSON (or null for an empty body) out; non-2xx throws [ApiException].
  Future<dynamic> requestJson(String method, String path,
      {Object? body, Duration timeout = const Duration(seconds: 60)}) async {
    final response =
        await _request(method: method, path: path, body: body, timeout: timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    return response.body.isEmpty ? null : jsonDecode(response.body);
  }

  /// For non-JSON adapters ([OpdsClient]): GET [path], the body as UTF-8
  /// text; non-2xx throws [ApiException].
  Future<String> requestText(String path,
      {Duration timeout = const Duration(seconds: 60)}) async {
    final response =
        await _request(method: 'GET', path: path, timeout: timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  Future<void> _put(String path, Map<String, dynamic> body) async {
    final response = await _request(method: 'PUT', path: path, body: body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
  }

  Future<dynamic> _postWithBody(String path, Map<String, dynamic> body) async {
    final response = await _request(method: 'POST', path: path, body: body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    return jsonDecode(response.body);
  }

  /// OK to one of the server's [ScanStatus.notices].
  Future<void> dismissNotice(String id) =>
      _delete('/admin/notices/${Uri.encodeComponent(id)}');

  /// Gives the answer; null when it says nothing.
  Future<dynamic> _delete(String path) async {
    final response = await _request(method: 'DELETE', path: path);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  Future<List<ComicFile>> browse({String path = ''}) async {
    final query = path.isNotEmpty ? '?path=${Uri.encodeComponent(path)}' : '';
    final data = await _get('/browse$query') as List<dynamic>;
    return data
        .map((e) => ComicFile.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<ComicFile>> search(String query) async {
    final data = await _get('/search?q=${Uri.encodeComponent(query)}') as List<dynamic>;
    return data
        .map((e) => ComicFile.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  static void _validateRenameName(String name) {
    if (name.isEmpty) throw ArgumentError('Name must not be empty');
    if (name.contains('/') || name.contains('\\')) {
      throw ArgumentError('Name must not contain path separators: $name');
    }
    // A leading dot hides the file, so LCS would lose it. Dots further on are
    // fine: "What If... 001".
    if (name.startsWith('.')) {
      throw ArgumentError('Name must not start with a dot: $name');
    }
    if (name.contains('\x00')) throw ArgumentError('Name must not contain null bytes');
  }

  Future<ComicInfo> getComicInfo(String comicId) async {
    final data = await _get('/comics/${Uri.encodeComponent(comicId)}/info');
    return ComicInfo.fromJson(data as Map<String, dynamic>);
  }

  /// Page sizes in reading order from a Gutter server; a {0,0} entry
  /// (unknown) is null.
  Future<List<Size?>> fetchPageManifest(String comicId) async =>
      (await fetchManifest(comicId)).sizes;

  /// [fetchPageManifest], and whether the server draws a page larger when it
  /// is asked for with `?zoom=2`: a PDF's, by a newer LCS.
  Future<({List<Size?> sizes, bool larger})> fetchManifest(
      String comicId) async {
    final data =
        await _get('/comics/${Uri.encodeComponent(comicId)}/manifest');
    data as Map<String, dynamic>;
    return (
      sizes: [
        for (final p in data['pages'] as List)
          (p['width'] as num) > 0 && (p['height'] as num) > 0
              ? Size((p['width'] as num).toDouble(),
                  (p['height'] as num).toDouble())
              : null
      ],
      larger: data['zoom'] == 2,
    );
  }

  String pageUrl(String comicId, int pageNum) =>
      '$baseUrl/comics/${Uri.encodeComponent(comicId)}/pages/$pageNum';

  /// Bubble-zoom sidecar for a page, or null when the host job hasn't processed it (404).
  Future<Map<String, dynamic>?> getPageBubbles(String comicId, int page) async {
    try {
      return await _get('/comics/${Uri.encodeComponent(comicId)}/pages/$page/bubbles',
          timeout: const Duration(seconds: 15)) as Map<String, dynamic>;
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> putBubbleOrder(String comicId, int page, List<int> labels) =>
      _put('/comics/${Uri.encodeComponent(comicId)}/pages/$page/bubbles/order', {'labels': labels});

  /// Marks a page whose panels or balloons came out wrong, for the
  /// detector's labelling set. [reason] is one offered in [zoom] mode
  /// (see flagReasons).
  Future<void> flagPage(String comicId, int page, {required String reason, required String zoom}) =>
      _put('/comics/${Uri.encodeComponent(comicId)}/pages/$page/flag', {'reason': reason, 'zoom': zoom});

  String coverUrl(String comicId) => '$baseUrl/comics/${Uri.encodeComponent(comicId)}/cover';

  Future<List<ReadingProgress>> getReadingList() async {
    final data = await _get('/reading') as Map<String, dynamic>;
    final inProgress = data['in_progress'] as List<dynamic>? ?? [];
    return inProgress
        .map((e) => ReadingProgress.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> updateProgress({
    required String comicId,
    required int currentPage,
    required int totalPages,
    List<Bookmark>? bookmarks,
    List<Chapter>? chapters,
    int? readAtMs,
  }) async {
    final body = <String, dynamic>{
      'current_page': currentPage,
      'total_pages': totalPages,
      'bookmarks': (bookmarks ?? []).map((b) => b.toJson()).toList(),
      'read_at': readAtMs ?? DateTime.now().millisecondsSinceEpoch,
    };
    // Only send chapters when explicitly provided. Omitting the field tells the
    // backend to leave the chapter set untouched, so a routine progress save
    // never wipes chapters written out-of-band (or by a chapter mutation).
    if (chapters != null) {
      body['chapters'] = chapters.map((c) => c.toJson()).toList();
    }
    await _put('/reading/${Uri.encodeComponent(comicId)}', body);
    onProgressSaved?.call();
  }

  Future<ReaderSettings> getSettings() async {
    final data = await _get('/settings');
    return ReaderSettings.fromJson(data as Map<String, dynamic>);
  }

  Future<void> updateSettings(ReaderSettings settings) async {
    await _put('/settings', settings.toJson());
  }

  Future<List<Series>> fetchLibrary({
    String sort = 'name',
    String order = 'asc',
    String status = 'all',
    String? query,
    String? publisher,
    String? genre,
    String? writer,
    String? penciller,
    int? yearMin,
    int? yearMax,
  }) async {
    final params = <String, String>{
      'sort': sort,
      'order': order,
    };
    if (status != 'all') params['status'] = status;
    if (query != null && query.isNotEmpty) params['q'] = query;
    if (publisher != null) params['publisher'] = publisher;
    if (genre != null) params['genre'] = genre;
    if (writer != null) params['writer'] = writer;
    if (penciller != null) params['penciller'] = penciller;
    if (yearMin != null) params['year_min'] = yearMin.toString();
    if (yearMax != null) params['year_max'] = yearMax.toString();

    final queryString = params.entries
        .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
        .join('&');
    final data = await _get('/library?$queryString') as List<dynamic>;
    return data
        .map((e) => Series.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Delta sync: everything changed since the given server watermark
  /// (unix milliseconds; 0 = full sync). [onSeries] reports per-series
  /// progress where the pull reads series one by one (Komga, Kavita).
  /// Set to have [fetchSync] bring the directions and stars given to series
  /// since then too. An older LCS leaves them out.
  int? readingSince;

  Future<SyncResponse> fetchSync(
      {required int since, void Function(int done, int total)? onSeries}) async {
    // The first sync of a fresh mirror is `since=0`: every series with inline
    // issues in one payload, which can take well over the default 60s on a
    // large library. Incremental syncs (since>0) return quickly, so the long
    // ceiling only ever applies to the one-time bootstrap.
    final reading = readingSince;
    final data = await _get(
        '/sync?since=$since'
        '${reading == null ? '' : '&with=reading&reading_since=$reading'}',
        timeout: const Duration(minutes: 4)) as Map<String, dynamic>;
    return SyncResponse.fromJson(data);
  }

  /// Keeps the direction or the stars of a series. The later of two wins: [at],
  /// unix ms, is when it was chosen.
  Future<void> putSeriesReading(String seriesId,
          {String? direction, int? stars, required int at}) =>
      _put('/library/${Uri.encodeComponent(seriesId)}/reading',
          {'direction': ?direction, 'stars': ?stars, 'at': at});

  /// What a device that LCS hasn't seen starts with.
  Future<Map<String, String>> fetchStartingSettings() async =>
      (await _get('/settings/starting') as Map).cast<String, String>();

  Future<void> putStartingSettings(Map<String, String> chosen) =>
      _put('/settings/starting', chosen);

  Future<SeriesDetail> fetchSeriesDetail(String seriesId) async {
    final data = await _get('/library/${Uri.encodeComponent(seriesId)}');
    return SeriesDetail.fromJson(data as Map<String, dynamic>);
  }

  Future<List<CreatorSummary>> fetchCreators() async {
    final data = await _get('/creators') as List<dynamic>;
    return data
        .map((e) => CreatorSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Full creator profile, or null when the creator id is unknown (404).
  Future<CreatorProfile?> fetchCreator(int id) async {
    try {
      final data = await _get('/creators/$id');
      return CreatorProfile.fromJson(data as Map<String, dynamic>);
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  Future<List<PersonMatch>> lookupCreator(String name) async {
    final data = await _get('/creators/lookup?name=${Uri.encodeComponent(name)}')
        as List<dynamic>;
    return data
        .map((e) => PersonMatch.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<VolumeInfo> fetchVolumeInfo(int id) async {
    final data = await _get('/creators/volumes/$id');
    return VolumeInfo.fromJson(data as Map<String, dynamic>);
  }

  /// Issue-level creator credits, or null when the comic has no ComicVine
  /// id (404).
  Future<List<Creator>?> fetchIssueCredits(String comicId) async {
    try {
      final data =
          await _get('/creators/issues/${Uri.encodeComponent(comicId)}') as List<dynamic>;
      return data.map((e) => Creator.fromJson(e as Map<String, dynamic>)).toList();
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }

  /// Raw series JSON (issues inline) — same element shape as a `/sync` series
  /// entry. Used by the mirror self-heal to backfill a series that's on the
  /// server keep-list but missing from the local mirror.
  Future<Map<String, dynamic>> fetchSeriesRaw(String seriesId) async {
    final data = await _get('/library/${Uri.encodeComponent(seriesId)}');
    return data as Map<String, dynamic>;
  }

  /// Triggers an async library rescan.
  /// Returns true if scan was started, false if one is already running.
  Future<bool> refreshLibrary() async {
    final uri = Uri.parse('$baseUrl/library/refresh');
    final response = await _httpClient
        .post(uri, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 409) {
      return false; // scan already in progress
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    return true;
  }

  /// Ends the scan that runs. What it found stays. False when none runs.
  Future<bool> stopScan() async {
    try {
      await requestJson('DELETE', '/library/refresh');
      return true;
    } on ApiException catch (e) {
      if (e.statusCode == 409) return false;
      rethrow;
    }
  }

  /// Has the server look through one comics folder. [getScanStatus]'s
  /// folderScan says how it goes.
  Future<void> scanFolder(String path) => requestJson(
      'POST', '/library/refresh?folder=${Uri.encodeQueryComponent(path)}');

  /// Devices that have signed in to this LCS, last seen first. Asked every few
  /// seconds while a page shows them, so a good answer isn't logged.
  Future<List<SeenDevice>> fetchSeenDevices() => _devices('/devices/seen');

  /// The same devices with what each read last. More work for the server.
  Future<List<SeenDevice>> fetchReadingDevices() => _devices('/now');

  /// A key of its own for one device, for a code or a link. It works until the
  /// device is removed, or for a quarter of an hour when nobody uses it. Null
  /// from an LCS that has no keys: then the password goes in the code. Like
  /// every answer that is fine, it isn't logged.
  Future<({String id, String key})?> makeDeviceKey() async {
    try {
      final data = await requestJson('POST', '/devices/keys',
          timeout: const Duration(seconds: 10)) as Map<String, dynamic>;
      return (id: data['id'] as String, key: data['key'] as String);
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) return null;
      rethrow;
    }
  }

  /// Six digits that let one device in, for one that can't scan; they are typed
  /// on the server's page `/connect`. Null from an LCS that has none. They are
  /// as secret as a key.
  Future<({String code, DateTime until})?> makeConnectCode() async {
    try {
      final data = await requestJson('POST', '/devices/code',
          timeout: const Duration(seconds: 10)) as Map<String, dynamic>;
      return (
        code: data['code'] as String,
        until: DateTime.parse(data['expires_at'] as String).toLocal()
      );
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) return null;
      rethrow;
    }
  }

  /// What became of them: `waiting`, `used`, `too_many_tries`, `expired` or
  /// `none`.
  Future<String> connectCodeState() async =>
      (await requestJson('GET', '/devices/code',
          timeout: const Duration(seconds: 10)) as Map)['state'] as String;

  /// They no longer show, so they no longer work.
  Future<void> dropConnectCode() => requestJson('DELETE', '/devices/code',
      timeout: const Duration(seconds: 10));

  Future<void> removeDeviceKey(String id) async {
    try {
      await requestJson('DELETE', '/devices/keys/${Uri.encodeComponent(id)}',
          timeout: const Duration(seconds: 10));
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow; // gone already
    }
  }

  /// A guest code for one collection, for a week. Its [key] goes in a scan code
  /// like a device's own. Null from an LCS that can't lend yet.
  Future<({String id, String key, DateTime endsAt})?> lend(
      int collectionId) async {
    try {
      final data = await requestJson('POST', '/lending',
          body: {'collection_id': collectionId},
          timeout: const Duration(seconds: 10)) as Map<String, dynamic>;
      return (
        id: data['id'] as String,
        key: data['key'] as String,
        endsAt: DateTime.parse(data['ends_at'] as String).toLocal()
      );
    } on ApiException catch (e) {
      // An older LCS has no such address; this one says 404 for a collection
      // that is gone, with a sentence.
      if (e.statusCode == 405 ||
          e.statusCode == 404 && !e.message.startsWith('{')) {
        return null;
      }
      rethrow;
    }
  }

  /// What is lent now. Asked every few seconds while a panel shows it.
  Future<List<Lending>> fetchLendings() async {
    final response = await _request(
        method: 'GET',
        path: '/lending',
        timeout: const Duration(seconds: 10),
        quiet: true);
    if (response.statusCode != 200) {
      throw ApiException(response.statusCode, response.body);
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return [
      for (final l in data['lendings'] as List? ?? const [])
        Lending.fromJson(l as Map<String, dynamic>),
    ];
  }

  Future<void> endLending(String id) async {
    try {
      await requestJson('DELETE', '/lending/${Uri.encodeComponent(id)}',
          timeout: const Duration(seconds: 10));
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow; // ended already
    }
  }

  Future<List<SeenDevice>> _devices(String path) async {
    final response = await _request(
        method: 'GET',
        path: path,
        timeout: const Duration(seconds: 10),
        quiet: true);
    if (response.statusCode != 200) {
      throw ApiException(response.statusCode, response.body);
    }
    return [
      for (final d in (jsonDecode(response.body) as Map)['devices'] as List)
        SeenDevice.fromJson(d as Map<String, dynamic>),
    ];
  }

  Future<ScanStatus> getScanStatus() async {
    final data = await _get('/library/refresh/status');
    return ScanStatus.fromJson(data as Map<String, dynamic>);
  }

  /// Has the server look through the folders of one series. [getScanStatus]'s
  /// seriesScan says how it goes.
  Future<void> rescanSeries(String seriesId) => requestJson(
      'POST', '/library/${Uri.encodeComponent(seriesId)}/refresh');

  /// How the check of every page goes (GET), or start or go on with it (POST),
  /// or stop it (DELETE).
  Future<PageCheck> pageCheck([String method = 'GET']) async =>
      PageCheck.fromJson(
          await requestJson(method, '/library/check') as Map<String, dynamic>);

  /// Why the file or folder at [path], on the server's computer, isn't in the
  /// library. A folder can take the server some seconds.
  Future<NotListed> whyNotListed(String path) async {
    final data = await _get('/library/why?path=${Uri.encodeQueryComponent(path)}');
    return NotListed.fromJson(data as Map<String, dynamic>);
  }

  /// Renames a comic file on disk. Returns the new comic ID and filename.
  Future<Map<String, String>> renameComic(String comicId, String newName) async {
    _validateRenameName(newName);
    final uri = Uri.parse('$baseUrl/comics/${Uri.encodeComponent(comicId)}/rename');
    final response = await _httpClient.put(
      uri,
      headers: _headers,
      body: jsonEncode({'name': newName}),
    ).timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return {
      'id': data['id'] as String,
      'name': data['name'] as String,
    };
  }

  Future<List<FacetValue>> fetchFacet(
    String facet, {
    String status = 'all',
    String? publisher,
    String? genre,
    String? writer,
    String? penciller,
    int? yearMin,
    int? yearMax,
  }) async {
    final params = <String, String>{};
    if (status != 'all') params['status'] = status;
    if (publisher != null) params['publisher'] = publisher;
    if (genre != null) params['genre'] = genre;
    if (writer != null) params['writer'] = writer;
    if (penciller != null) params['penciller'] = penciller;
    if (yearMin != null) params['year_min'] = yearMin.toString();
    if (yearMax != null) params['year_max'] = yearMax.toString();

    var path = '/facets/${Uri.encodeComponent(facet)}';
    if (params.isNotEmpty) {
      final queryString = params.entries
          .map((e) => '${e.key}=${Uri.encodeComponent(e.value)}')
          .join('&');
      path += '?$queryString';
    }
    final data = await _get(path) as List<dynamic>;
    return data
        .map((e) => FacetValue.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // Smart Filters
  Future<List<SmartFilter>> fetchSmartFilters() async {
    final data = await _get('/smart-filters') as List<dynamic>;
    return data
        .map((e) => SmartFilter.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int> createSmartFilter(SmartFilter filter) async {
    final data = await _postWithBody('/smart-filters', filter.toCreateJson());
    return (data as Map<String, dynamic>)['id'] as int;
  }

  Future<void> updateSmartFilter(int id, SmartFilter filter) async {
    await _put('/smart-filters/$id', filter.toCreateJson());
  }

  /// Gives what [restoreSmartFilter] takes; null from an LCS that can't put a
  /// list back.
  Future<Map<String, dynamic>?> deleteSmartFilter(int id) async =>
      _deleted(await _delete('/smart-filters/$id'));

  /// Puts a deleted smart list back as it was, in its place.
  Future<void> restoreSmartFilter(Map<String, dynamic> deleted) async {
    await _postWithBody('/smart-filters/restore', deleted);
  }

  /// How many series [conditions] fit now, before they're saved: all of them,
  /// or [any].
  Future<int> countSmartFilter(List<FilterCondition> conditions,
      {bool any = false}) async {
    final data = await _postWithBody('/smart-filters/preview', {
      'match': any ? 'any' : 'all',
      'conditions': [for (final c in conditions) c.toJson()],
    });
    return (data as Map<String, dynamic>)['count'] as int;
  }

  static Map<String, dynamic>? _deleted(dynamic answer) => switch (answer) {
        {'deleted': final Map<String, dynamic> it} => it,
        _ => null,
      };

  Future<List<Series>> fetchSmartFilterSeries(int id) async {
    final data = await _get('/smart-filters/$id/series') as List<dynamic>;
    return data
        .map((e) => Series.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<bool> checkConnection() async =>
      switch (await probeStatus()) {
        final s? when s >= 200 && s < 300 => true,
        _ => false,
      };

  /// Whether the server itself answers now, and not something in front of it:
  /// a proxy can answer for a server that sleeps, with its own error or a
  /// "starting" page.
  Future<bool> answersItself() async {
    try {
      await requestJson('GET', '/browse', timeout: const Duration(seconds: 5));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// HTTP status of GET /browse, or null on a network error. A 401 means the
  /// server was reached but rejected our credentials.
  Future<int?> probeStatus() async {
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _request(
        method: 'GET',
        path: '/browse',
        timeout: const Duration(seconds: 5),
      );
      stopwatch.stop();
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      AppLogger.instance.connectivity(
        level: ok ? LogLevel.debug : LogLevel.warn,
        message: 'health check ${response.statusCode}',
        context: {
          'url': '$baseUrl/browse',
          'status': response.statusCode,
          'durationMs': stopwatch.elapsedMilliseconds,
        },
      );
      return response.statusCode;
    } catch (e) {
      stopwatch.stop();
      AppLogger.instance.connectivity(
        level: LogLevel.warn,
        message: 'health check failed',
        context: {
          'url': '$baseUrl/browse',
          'durationMs': stopwatch.elapsedMilliseconds,
          'error': e.toString(),
        },
      );
      return null;
    }
  }

  String seriesCoverUrl(String seriesId) => '$baseUrl/library/${Uri.encodeComponent(seriesId)}/cover';

  // Collections
  Future<List<Collection>> fetchCollections() async {
    final data = await _get('/collections') as List<dynamic>;
    return data
        .map((e) => Collection.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<int> createCollection({
    required String name,
    String icon = 'bookmark',
    String color = '#FFB74D',
  }) async {
    final data = await _postWithBody('/collections', {
      'name': name,
      'icon': icon,
      'color': color,
    });
    return (data as Map<String, dynamic>)['id'] as int;
  }

  Future<void> updateCollection({
    required int id,
    required String name,
    required String icon,
    required String color,
  }) async {
    await _put('/collections/$id', {
      'name': name,
      'icon': icon,
      'color': color,
    });
  }

  /// Gives what [restoreCollection] takes; null from an LCS that can't put a
  /// collection back.
  Future<Map<String, dynamic>?> deleteCollection(int id) async =>
      _deleted(await _delete('/collections/$id'));

  /// Puts a deleted collection back as it was: color, place and series.
  Future<void> restoreCollection(Map<String, dynamic> deleted) async {
    await _postWithBody('/collections/restore', deleted);
  }

  Future<void> addSeriesToCollection(int collectionId, String seriesId) async {
    await _postWithBody('/collections/$collectionId/series', {
      'series_id': seriesId,
    });
  }

  Future<void> removeSeriesFromCollection(int collectionId, String seriesId) async {
    await _delete('/collections/$collectionId/series/$seriesId');
  }

  Future<void> reorderCollectionSeries(int collectionId, List<String> seriesIds) async {
    await _put('/collections/$collectionId/series', {
      'series_ids': seriesIds,
    });
  }

  /// The series hidden from every shelf and device; none from an LCS that can't
  /// hide any.
  Future<List<HiddenSeriesEntry>> fetchHiddenSeries() async {
    try {
      final data = await _get('/library/hidden') as Map<String, dynamic>;
      return [
        for (final s in data['series'] as List)
          HiddenSeriesEntry.fromJson(s as Map<String, dynamic>),
      ];
    } on ApiException catch (e) {
      if (e.statusCode == 404) return const [];
      rethrow;
    }
  }

  Future<void> setSeriesHidden(List<String> seriesIds, bool hidden) async {
    await _put('/library/hidden', {'series_ids': seriesIds, 'hidden': hidden});
  }

  // Reading Queues (snapshot upsert; id is client-generated)
  Future<void> putQueue(ReadingQueue queue) async {
    await _put('/queues/${Uri.encodeComponent(queue.id)}', {
      'name': queue.name,
      'icon': queue.icon,
      'color': queue.color,
      'position': queue.position,
      'series_ids': queue.seriesIds,
    });
  }

  Future<void> deleteQueue(String id) async {
    await _delete('/queues/${Uri.encodeComponent(id)}');
  }

  // User-made arcs (reading orders); id is client-generated.
  Future<void> putUserArc(String id, String name, List<String> issueIds) async {
    await _put('/arcs/${Uri.encodeComponent(id)}', {
      'name': name,
      'issue_ids': issueIds,
    });
  }

  Future<void> deleteUserArc(String id) async {
    await _delete('/arcs/${Uri.encodeComponent(id)}');
  }

  // Batch reading progress
  Future<void> batchUpdateProgress(List<Map<String, dynamic>> items) async {
    await _put('/reading/batch', {'items': items});
    onProgressSaved?.call();
  }

  /// [readAtMs]: when the comics were marked unread, for a mark sent later. A
  /// server that knows it leaves a place saved after that alone.
  Future<void> batchDeleteProgress(List<String> comicIds, {int? readAtMs}) async {
    final uri = Uri.parse('$baseUrl/reading/batch');
    final request = http.Request('DELETE', uri);
    request.headers.addAll(_headers);
    request.body = jsonEncode(
        {'comic_ids': comicIds, 'read_at': ?readAtMs});
    final response = await _httpClient
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    onProgressSaved?.call();
  }

  Future<void> postReadingSession({
    required String comicId,
    required String seriesId,
    required DateTime startedAt,
    required int pagesRead,
    required int durationS,
  }) async {
    await _postWithBody('/reading/sessions', {
      'comic_id': comicId,
      'series_id': seriesId,
      'started_at': startedAt.toUtc().toIso8601String(),
      'pages_read': pagesRead,
      'duration_s': durationS,
    });
  }

  /// Takes back a session that [postReadingSession] recorded. Only sessions
  /// kept on the device can be: a Gutter server has no way to delete one.
  Future<void> takeBackSession(String comicId, DateTime startedAt) async {}

  Future<StatsSummary> fetchStatsSummary() async {
    final data = await _get('/stats/summary');
    return StatsSummary.fromJson(data as Map<String, dynamic>);
  }

  Future<({List<ReadingSession> sessions, int total})> fetchStatsHistory({
    int page = 1,
    int limit = 20,
  }) async {
    final data = await _get('/stats/history?page=$page&limit=$limit');
    final map = data as Map<String, dynamic>;
    final sessions = (map['sessions'] as List<dynamic>)
        .map((e) => ReadingSession.fromJson(e as Map<String, dynamic>))
        .toList();
    return (sessions: sessions, total: map['total'] as int);
  }

  /// The Inbox: series a person has to match. [waiting] more haven't been
  /// looked up yet; [problem] is 'key' when ComicVine refuses the API key.
  /// [setAside] of them were said to have no match, and [matching] is how far
  /// a run through the data file is; older servers say neither.
  Future<ReviewAnswer> fetchReviewQueue() async {
    final map = await _get('/review') as Map<String, dynamic>;
    final items = (map['items'] as List<dynamic>? ?? [])
        .map((e) => ReviewItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return (
      count: map['count'] as int? ?? items.length,
      items: items,
      waiting: map['waiting'] as int? ?? 0,
      problem: map['problem'] as String?,
      setAside: map['set_aside'] as int? ?? 0,
      matching: matchingFrom(map['matching']),
    );
  }

  /// What a series is matched to.
  Future<SeriesMatch> fetchSeriesMatch(String seriesId) async =>
      SeriesMatch.fromJson(
          await _get('/review/${Uri.encodeComponent(seriesId)}')
              as Map<String, dynamic>);

  /// With [seriesId] the likeliest for that series come first.
  Future<List<VolumeHit>> searchReviewVolumes(String query,
      {String? seriesId}) async {
    if (query.trim().isEmpty) return [];
    final data = await _get('/review/search'
            '?q=${Uri.encodeQueryComponent(query.trim())}'
            '${seriesId == null ? '' : '&series=${Uri.encodeQueryComponent(seriesId)}'}')
        as List<dynamic>;
    return data
        .map((e) => VolumeHit.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// What ComicVine has beyond the matching data file. From a server without
  /// this it's the same as [searchReviewVolumes].
  Future<List<VolumeHit>> searchOnlineVolumes(String query,
          {required String seriesId}) async =>
      [
        for (final h in await requestJson(
            'GET',
            '/review/search?q=${Uri.encodeQueryComponent(query.trim())}'
                '&series=${Uri.encodeQueryComponent(seriesId)}'
                '&online=only') as List)
          VolumeHit.fromJson(h as Map<String, dynamic>),
      ];

  /// The series LCS matched by itself, newest first.
  Future<List<MatchedItem>> fetchMatched() async => [
        for (final i in ((await requestJson('GET', '/review/matched')
                as Map<String, dynamic>)['items'] as List? ??
            const []))
          MatchedItem.fromJson(i as Map<String, dynamic>),
      ];

  /// How far a run through the matching data file is; null when none goes on.
  Future<MatchingNow?> fetchMatching() async => matchingFrom(
      (await requestJson('GET', '/review/matching') as Map)['matching']);

  /// The series a person said have no match.
  Future<List<SetAsideItem>> fetchSetAside() async => [
        for (final i in ((await requestJson('GET', '/review/set-aside')
                as Map<String, dynamic>)['items'] as List? ??
            const []))
          SetAsideItem.fromJson(i as Map<String, dynamic>),
      ];

  /// The last changes to matches and details, newest first.
  Future<List<LibraryChange>> fetchChanges() async => [
        for (final i in ((await requestJson('GET', '/changes')
                as Map<String, dynamic>)['items'] as List? ??
            const []))
          LibraryChange.fromJson(i as Map<String, dynamic>),
      ];

  Future<void> undoChange(int id) =>
      requestJson('POST', '/changes/$id/undo', body: const {});

  /// Gives all of [seriesIds] the same [fields] in one step; the id of that
  /// change, for [undoChange].
  Future<int> patchManySeries(
          List<String> seriesIds, Map<String, dynamic> fields) async =>
      ((await requestJson('POST', '/series/metadata',
              body: {'series_ids': seriesIds, ...fields})
          as Map<String, dynamic>)['change'] as num)
          .toInt();

  /// What the library doesn't say about its comics.
  Future<MissingDetails> fetchMissingDetails() async => MissingDetails.fromJson(
      await requestJson('GET', '/library/missing') as Map<String, dynamic>);

  /// The whole library as a table, a file for Numbers or Excel.
  Future<Uint8List> fetchLibraryTable() async {
    final response = await _request(
        method: 'GET',
        path: '/library/table',
        timeout: const Duration(seconds: 90));
    if (response.statusCode != 200) {
      throw ApiException(response.statusCode, response.body);
    }
    return response.bodyBytes;
  }

  /// The whole reading history as a table, and how many comics of hidden
  /// series it leaves out.
  Future<({Uint8List bytes, int leftOut})> fetchHistoryTable() async {
    final response = await _request(
        method: 'GET',
        path: '/stats/table',
        timeout: const Duration(seconds: 90));
    if (response.statusCode != 200) {
      throw ApiException(response.statusCode, response.body);
    }
    return (
      bytes: response.bodyBytes,
      leftOut: int.tryParse(response.headers['x-left-out'] ?? '') ?? 0,
    );
  }

  /// Sends a file as it is, and the JSON of the answer.
  Future<Map<String, dynamic>> sendFile(
      String method, String path, Uint8List file) async {
    final response = await http.Response.fromStream(await _httpClient
            .send(http.Request(method, Uri.parse('$baseUrl$path'))
              ..headers.addAll(_headers)
              ..headers['Content-Type'] = 'application/octet-stream'
              ..bodyBytes = file)
            .timeout(const Duration(minutes: 3)))
        .timeout(const Duration(minutes: 3));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// What was brought from other apps before, and the comics folders that have
  /// a YACReader library in them. LCS only, as all below.
  Future<BroughtPlaces> fetchBroughtPlaces() async => BroughtPlaces.fromJson(
      await requestJson('GET', '/imports/places') as Map<String, dynamic>);

  /// What the places in another app's [file], or in the YACReader library of a
  /// comics [folder], would change. Nothing is changed yet.
  Future<PlacesFound> readOtherPlaces({Uint8List? file, String? folder}) async =>
      PlacesFound.fromJson(await sendFile(
          'POST',
          '/imports/places${folder == null ? '' : '?folder=${Uri.encodeQueryComponent(folder)}'}',
          file ?? Uint8List(0)));

  /// Brings in what [readOtherPlaces] found: how many, and the id for
  /// [unbringPlaces].
  Future<({int id, int brought})> bringPlaces(String id) async {
    final m = await requestJson(
        'POST', '/imports/places/${Uri.encodeComponent(id)}',
        timeout: const Duration(minutes: 3)) as Map;
    return (id: m['id'] as int, brought: m['brought'] as int);
  }

  /// Puts the places back as they were. The ones read on since stay.
  Future<({int back, int left})> unbringPlaces(int id) async {
    final m = await requestJson('DELETE', '/imports/places/$id') as Map;
    return (back: m['back'] as int? ?? 0, left: m['left'] as int? ?? 0);
  }

  /// Which comics of a ComicRack reading list are in the library.
  Future<ComicList> readComicList(String name, Uint8List file) async =>
      ComicList.fromJson(await sendFile(
          'POST', '/lists/read?name=${Uri.encodeQueryComponent(name)}', file));

  /// Gives a comic, or with [series] a series, [picture] as its cover; null
  /// takes it away. Answers the picture it had before.
  Future<Uint8List?> setCoverPicture(String id, Uint8List? picture,
      {required bool series}) async {
    final path = series
        ? '/library/${Uri.encodeComponent(id)}/cover/picture'
        : '/comics/${Uri.encodeComponent(id)}/cover';
    final answer = picture == null
        ? await requestJson('DELETE', path)
        : await sendFile('PUT', path, picture);
    final was = (answer as Map?)?['was'] as String? ?? '';
    return was.isEmpty ? null : base64Decode(was);
  }

  /// Who made a comic, by the server's names for the fields.
  Future<Map<String, String>> fetchPeople(String comicId) async => {
        for (final MapEntry(:key, :value) in (await requestJson(
                    'GET', '/comics/${Uri.encodeComponent(comicId)}/people')
                as Map<String, dynamic>)
            .entries)
          key: '$value',
      };

  /// Where a series' details come from.
  Future<DetailSources> fetchDetailSources(String seriesId) async =>
      DetailSources.fromJson(await requestJson(
              'GET', '/series/${Uri.encodeComponent(seriesId)}/details')
          as Map<String, dynamic>);

  /// Lets go of what someone typed in [field]: the match's own comes back, or
  /// the comic file's. Of a comic with [comicId], else of the series.
  Future<void> handBackDetail(String field,
          {required String seriesId, String? comicId}) =>
      _postNoContent(
          '${comicId == null ? '/series/${Uri.encodeComponent(seriesId)}' : '/comics/${Uri.encodeComponent(comicId)}'}'
          '/metadata/reset',
          {
            'fields': [field],
          },
          const Duration(seconds: 90));

  /// Takes the match's own name for a series ('yes'), or doesn't ('no'), or
  /// brings the old one back ('undo').
  Future<void> answerMatchName(String seriesId, String answer) => requestJson(
      'POST', '/series/${Uri.encodeComponent(seriesId)}/match-name',
      body: {'answer': answer});

  /// The issues a comic can be: of the series [volume], of the one at the
  /// ComicVine [address], else of its series' match.
  Future<IssueChoices> fetchIssueChoices(String comicId,
          {String? volume, String? address}) async =>
      IssueChoices.fromJson(await requestJson(
          'GET',
          '/comics/${Uri.encodeComponent(comicId)}/match'
              '${address != null ? '?address=${Uri.encodeQueryComponent(address)}' : volume != null ? '?volume=$volume' : ''}',
          timeout: const Duration(seconds: 90)) as Map<String, dynamic>);

  /// Says which issue a comic is; 0 for none.
  Future<void> pickIssue(String comicId,
          {required int volumeId, required int issueId}) =>
      requestJson('PUT', '/comics/${Uri.encodeComponent(comicId)}/match',
          body: {'volume_id': volumeId, 'issue_id': issueId},
          timeout: const Duration(seconds: 90));

  /// Back to the issue that LCS finds for it.
  Future<void> unpickIssue(String comicId) => requestJson(
      'DELETE', '/comics/${Uri.encodeComponent(comicId)}/match',
      timeout: const Duration(seconds: 90));

  Future<void> confirmReview(String seriesId) =>
      _postNoContent('/review/${Uri.encodeComponent(seriesId)}/confirm');

  /// [replace] lets the pick take the place of a confirmed match.
  Future<void> pinReviewVolume(String seriesId, VolumeHit hit,
          {bool replace = false}) =>
      _postNoContent(
          '/review/${Uri.encodeComponent(seriesId)}/volume',
          {
            'source': hit.source,
            'volume_id': hit.volumeId,
            if (replace) 'replace': true,
          },
          // A long run's issues come from ComicVine a hundred at a time.
          const Duration(seconds: 90));

  /// Accepts the guesses of [items] as they are here, at most 100, or with
  /// [undo] takes that back. The ids of the series it was done for: one whose
  /// guess changed since is left alone.
  Future<Set<String>> acceptReviews(List<ReviewItem> items,
      {bool undo = false}) async {
    final r = await requestJson(
        'POST', undo ? '/review/accept/undo' : '/review/accept',
        body: {
          'items': [
            for (final i in items)
              {
                'series_id': i.seriesId,
                'source': i.guessSource,
                'volume_id': i.guessVolumeId,
              },
          ],
        },
        timeout: const Duration(seconds: 90)) as Map<String, dynamic>;
    return {...(r['done'] as List).cast<String>()};
  }

  Future<void> dontMatchReview(String seriesId) =>
      _postNoContent('/review/${Uri.encodeComponent(seriesId)}/dont-match');

  /// Takes the match off and puts the series back in the Inbox.
  Future<void> resetMatch(String seriesId) =>
      _postNoContent('/review/${Uri.encodeComponent(seriesId)}/reset');

  // 204 responses have no body, so _postWithBody's jsonDecode can't be used.
  Future<void> _postNoContent(String path,
      [Map<String, dynamic> body = const {},
      Duration timeout = const Duration(seconds: 30)]) async {
    final response = await _request(
        method: 'POST', path: path, body: body, timeout: timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
  }

  Future<({List<ChapterCandidate> candidates, bool ocrPending, String? jobId})>
      detectChapters(
    String comicId, {
    int? exemplarPage,
  }) async {
    final body = <String, dynamic>{};
    if (exemplarPage != null) body['exemplarPage'] = exemplarPage;
    final data = await _postWithBody(
      '/comics/${Uri.encodeComponent(comicId)}/detect-chapters',
      body,
    ) as Map<String, dynamic>;
    final list = (data['candidates'] as List<dynamic>? ?? [])
        .map((e) => ChapterCandidate.fromJson(e as Map<String, dynamic>))
        .toList();
    return (
      candidates: list,
      ocrPending: data['ocrPending'] as bool? ?? false,
      jobId: data['jobId'] as String?,
    );
  }

  Future<({String state, int scanned, int total, List<ChapterCandidate> candidates})>
      detectChaptersStatus(String comicId, String jobId) async {
    final data = await _get(
      '/comics/${Uri.encodeComponent(comicId)}/detect-chapters/status?job=$jobId',
    ) as Map<String, dynamic>;
    final list = (data['candidates'] as List<dynamic>? ?? [])
        .map((e) => ChapterCandidate.fromJson(e as Map<String, dynamic>))
        .toList();
    // Prefer explicit state; fall back to legacy done:bool for older servers.
    final state = (data['state'] as String?) ??
        ((data['done'] as bool? ?? false) ? 'done' : 'running');
    return (
      state: state,
      scanned: data['scanned'] as int? ?? 0,
      total: data['total'] as int? ?? 0,
      candidates: list,
    );
  }

  // ── Metadata editing ────────────────────────────────────────────────────────

  Future<void> patchComicMetadata(
      String comicId, Map<String, dynamic> fields) async {
    final response = await _request(
      method: 'PATCH',
      path: '/comics/${Uri.encodeComponent(comicId)}/metadata',
      body: fields,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
  }

  Future<void> patchSeriesMetadata(
      String seriesId, Map<String, dynamic> fields) async {
    final response = await _request(
      method: 'PATCH',
      path: '/series/${Uri.encodeComponent(seriesId)}/metadata',
      body: fields,
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
  }

  /// Shows the annual series [annualId] inside [seriesId], or by itself when
  /// null. LCS only.
  Future<void> setAnnualOf(String annualId, String? seriesId) =>
      _putNoContent('/library/${Uri.encodeComponent(annualId)}/annual-of',
          {'series_id': seriesId});

  /// Shows the series [seriesId] as part of [into], or by itself again when
  /// null. No file moves, and both keep their match. LCS only.
  Future<void> setJoinedTo(String seriesId, String? into) {
    final path = '/library/${Uri.encodeComponent(seriesId)}/joined-to';
    return into == null
        ? requestJson('DELETE', path)
        : requestJson('PUT', path, body: {'series_id': into});
  }

  /// Makes the cover of [comicId] the series' own, or has LCS pick it again when
  /// null. Answers the comic chosen before, or null. LCS only.
  Future<String?> setSeriesCover(String seriesId, String? comicId) async {
    final path = '/library/${Uri.encodeComponent(seriesId)}/cover';
    final answer = comicId == null
        ? await requestJson('DELETE', path)
        : await requestJson('PUT', path, body: {'comic_id': comicId});
    final was = answer is Map ? answer['was'] as String? : null;
    return (was ?? '').isEmpty ? null : was;
  }

  /// Puts an annual after another issue in the reading order: that issue's
  /// id, [SeriesIssue.atEnd], or '' to go by when it came out. LCS only.
  Future<void> setReadAfter(String comicId, String after) =>
      _putNoContent('/comics/${Uri.encodeComponent(comicId)}/read-after',
          {'after': after});

  Future<void> _putNoContent(String path, Map<String, dynamic> body) async {
    final response = await _request(method: 'PUT', path: path, body: body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
  }

  /// Renames a series folder on disk. Returns the new series id and name.
  /// Throws [ApiException] with statusCode 409 if a folder with that name
  /// already exists (mirrors [renameComic] behaviour).
  Future<Map<String, String>> renameSeriesFolder(
      String seriesId, String newName) async {
    final response = await _request(
      method: 'PUT',
      path: '/series/${Uri.encodeComponent(seriesId)}/rename-folder',
      body: {'name': newName},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return {
      'id': (data['id'] as String?) ?? '',
      'name': (data['name'] as String?) ?? '',
    };
  }

  Future<List<TemplateRenameResult>> applyTemplate(
    String seriesId, {
    required bool dryRun,
  }) async {
    final query = dryRun ? '?dry_run=1' : '';
    final response = await _request(
      method: 'POST',
      path: '/series/${Uri.encodeComponent(seriesId)}/apply-template$query',
      body: const <String, dynamic>{},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['results'] as List<dynamic>)
        .map((e) => TemplateRenameResult.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// The latest renames that can be undone, or null. Null too from an LCS that
  /// can't undo any.
  Future<({int id, int count})?> lastRenames() async {
    final response = await _request(method: 'GET', path: '/renames/last');
    if (response.statusCode != 200) return null;
    final batch = (jsonDecode(response.body) as Map<String, dynamic>)['batch'];
    if (batch is! Map<String, dynamic>) return null;
    return (id: batch['id'] as int, count: batch['count'] as int);
  }

  /// Puts the old names of [batch] back. Returns how many, and a line for each
  /// that couldn't be.
  Future<({int undone, List<String> errors})> undoRenames(int batch) async {
    final response = await _request(
        method: 'POST', path: '/renames/undo', body: {'id': batch});
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (
      undone: data['undone'] as int,
      errors: (data['errors'] as List<dynamic>).cast<String>(),
    );
  }

  Future<Map<String, String>> fetchRenameTemplates() async {
    final data =
        await _get('/rename-templates') as Map<String, dynamic>;
    return (data['templates'] as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, v as String));
  }

  Future<void> saveRenameTemplates(Map<String, String> templates) async {
    await _put('/rename-templates', {'templates': templates});
  }
}
