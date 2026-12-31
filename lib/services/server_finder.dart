import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/server_url.dart';
import '../models/server_source.dart';
import 'opds_client.dart';

/// What [findServer] learned about an address. [type] is null when nothing it
/// knows is there; [answered] then says whether anything was.
class ServerFind {
  final SourceType? type;

  /// Where it is, scheme and all: the catalog itself for OPDS.
  final String url;
  final bool answered;

  /// OPDS only: the catalog wants a login.
  final bool needsLogin;

  const ServerFind(this.url,
      {this.type, this.answered = true, this.needsLogin = false});
}

typedef FindServer = Future<ServerFind> Function(String address);

/// An address whose path names its own catalog (Kavita's carries a key): OPDS,
/// with nothing to find out.
bool isOpdsAddress(String address) =>
    Uri.tryParse(normalizeServerUrl(address))
        ?.path
        .toLowerCase()
        .contains('opds') ??
    false;

/// Works out what kind of server is at [address] from what each answers to
/// anyone. **No login is ever sent**, not even one in the address, which is why
/// this may ask over http without being told to. An address without a scheme is
/// asked over https and http at once, and http counts only when https gave no
/// answer. Never throws.
Future<ServerFind> findServer(
  String address, {
  http.Client Function() client = http.Client.new,
  Duration limit = const Duration(seconds: 5),
}) async {
  final c = client();
  try {
    final bases = [
      for (final u in serverUrlCandidates(address)) ?_bare(u),
    ];
    if (bases.isEmpty) {
      return ServerFind(normalizeServerUrl(address), answered: false);
    }
    final finds = [for (final b in bases) _Look(c, limit).at(b)];
    ServerFind? last;
    for (final f in finds) {
      final found = await f;
      if (found.answered) return found;
      last ??= found;
    }
    return last!;
  } finally {
    c.close();
  }
}

/// [url] without a login, a query or a fragment. Null when it isn't one.
Uri? _bare(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !(u.isScheme('http') || u.isScheme('https')) || u.host.isEmpty) {
    return null;
  }
  return Uri(
      scheme: u.scheme,
      host: u.host,
      port: u.hasPort ? u.port : null,
      path: u.path.replaceAll(RegExp(r'/+$'), ''));
}

typedef _Answer = ({int status, String body, Map<String, String> headers});

class _Look {
  final http.Client client;
  final Duration limit;
  bool answered = false;

  /// Where a plain http address sends everyone: the same host over https.
  Uri? secure;

  _Look(this.client, this.limit);

  Future<ServerFind> at(Uri base) async {
    final found = await _under(base) ??
        // A page's address, copied out of a browser.
        (base.path.isEmpty ? null : await _under(base.replace(path: '')));
    if (found != null) return found;
    final next = secure;
    if (next != null && base.isScheme('http')) {
      final there = await _Look(client, limit).at(next);
      if (there.type != null) return there;
    }
    return ServerFind('$base', answered: answered);
  }

  Future<ServerFind?> _under(Uri base) async {
    final url = '$base';
    final answers = await Future.wait([
      _get('$url/api/v1/claim'),
      _get('$url/api/Admin/exists'),
      _get('$url/healthz'),
    ]);
    final [komga, kavita, lcs] = answers;
    if (_json(komga) case {'isClaimed': bool _}) {
      return ServerFind(url, type: SourceType.komga);
    }
    if (_json(kavita) is bool) return ServerFind(url, type: SourceType.kavita);
    if (_isLcs(lcs)) return ServerFind(url, type: SourceType.custom);
    // Nothing there at all: don't wait for four more to say so.
    if (answers.every((a) => a == null)) return null;

    final places = opdsCatalogCandidates(url);
    final feeds = await Future.wait([for (final p in places) _get(p)]);
    for (final (i, a) in feeds.indexed) {
      if (a?.status == 200 && _isFeed(a!.body)) {
        return ServerFind(places[i], type: SourceType.opds);
      }
    }
    // A site that wants a login for its front page wants one everywhere, which
    // says nothing about a catalog.
    if (feeds.first?.status == 401) return null;
    for (final (i, a) in feeds.indexed) {
      if (a?.status == 401 &&
          (a!.headers['www-authenticate'] ?? '')
              .toLowerCase()
              .startsWith('basic')) {
        return ServerFind(places[i], type: SourceType.opds, needsLogin: true);
      }
    }
    return null;
  }

  Future<_Answer?> _get(String url) async {
    try {
      return await (() async {
        final uri = Uri.parse(url);
        final res = await client
            .send(http.Request('GET', uri)..followRedirects = false);
        answered = true;
        final to = Uri.tryParse(res.headers['location'] ?? '');
        if (res.isRedirect && to != null && to.isScheme('https') && to.host == uri.host) {
          secure = Uri(
              scheme: 'https', host: to.host, port: to.hasPort ? to.port : null);
        }
        final bytes = <int>[];
        await for (final part in res.stream) {
          bytes.addAll(part);
          if (bytes.length > _maxBody) break;
        }
        return (
          status: res.statusCode,
          body: utf8.decode(bytes, allowMalformed: true),
          headers: res.headers,
        );
      })()
          .timeout(limit);
    } catch (_) {
      return null; // no answer, or not one of ours
    }
  }

  static const _maxBody = 2 << 20;

  Object? _json(_Answer? a) {
    if (a?.status != 200) return null;
    try {
      return jsonDecode(a!.body);
    } on FormatException {
      return null;
    }
  }

  /// `ok` alone is any program's (see `checkReadingServer`).
  bool _isLcs(_Answer? a) {
    if (a?.status != 200) return false;
    final lines = a!.body.split('\n').map((l) => l.trimRight()).toList();
    return lines.first == 'ok' &&
        lines.skip(1).any((l) =>
            RegExp('^(version|last_scan|writeback_errors):').hasMatch(l));
  }

  bool _isFeed(String body) {
    try {
      parseOpdsFeed(body);
      return true;
    } on FormatException {
      return false;
    }
  }
}
