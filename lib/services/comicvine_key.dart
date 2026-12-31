import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// The key in whatever was pasted: a whole line of ComicVine's page, a web
/// address with the key in it, or the key with spaces or a line break inside. ComicVine's
/// keys are 40 letters (a to f) and digits. Text without one comes back
/// trimmed, for ComicVine to say no to.
String pickVineKey(String pasted) {
  final whole =
      RegExp(r'(?<![0-9a-zA-Z])[0-9a-fA-F]{40}(?![0-9a-zA-Z])');
  if (whole.firstMatch(pasted) case final m?) return m[0]!;
  final joined = pasted.replaceAll(RegExp('[\\s\\u200B-\\u200D\\u2060\\uFEFF"\'“”‘’]'), '');
  // After "Your API key:", or by itself.
  if (RegExp(r'(?:^|[^0-9a-zA-Z])([0-9a-fA-F]{40})$').firstMatch(joined)
      case final m?) {
    return m[1]!;
  }
  return pasted.trim();
}

/// What ComicVine said about an API key.
enum VineAnswer { accepted, refused, none }

/// Asks ComicVine whether it takes [key], with one small search, before
/// anything is saved. Never throws, and logs nothing: the key is in the
/// address, which the errors repeat.
Future<VineAnswer> checkComicVineKey(http.Client client, String key,
    {Duration limit = const Duration(seconds: 15)}) async {
  try {
    final r = await client.get(
      Uri.https('comicvine.gamespot.com', '/api/search/', {
        'api_key': key,
        'format': 'json',
        'resources': 'volume',
        'query': 'comics',
        'limit': '1',
        'field_list': 'id',
      }),
      // As the server's lookups do; ComicVine turns some clients away.
      headers: const {'User-Agent': 'gutter-enrichment/1.0 (self-hosted)'},
    ).timeout(limit);
    if (r.statusCode == 401) return VineAnswer.refused;
    // Only a key it knows can be over its limit.
    if (r.statusCode == 420 || r.statusCode == 429) return VineAnswer.accepted;
    if (r.statusCode != 200) return VineAnswer.none;
    final body = jsonDecode(utf8.decode(r.bodyBytes));
    return switch (body is Map ? body['status_code'] : null) {
      1 || 107 => VineAnswer.accepted,
      100 => VineAnswer.refused,
      _ => VineAnswer.none,
    };
  } catch (_) {
    return VineAnswer.none;
  }
}
