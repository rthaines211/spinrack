import 'package:flutter/widgets.dart' show StringCharacters;

/// Trims, adds `https://` when no scheme was typed, and drops trailing
/// slashes: `nas.local:8080/` → `https://nas.local:8080`.
String normalizeServerUrl(String input) {
  var url = input.trim();
  if (!url.contains('://')) url = 'https://$url';
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  return url;
}

/// What to probe, in order. A typed scheme is taken as is; without one try
/// https, then plain http, which most LAN servers speak.
List<String> serverUrlCandidates(String input) {
  final url = normalizeServerUrl(input);
  if (input.trim().contains('://')) return [url];
  return [url, 'http://${url.substring('https://'.length)}'];
}

/// Where an OPDS catalog may be when only the server's address was typed
/// (no path): the address itself, then BookOrbit's, Calibre-Web's and
/// Komga's catalog paths. A typed path is taken as is.
List<String> opdsCatalogCandidates(String url) {
  final u = Uri.tryParse(url);
  if (u == null || (u.path.isNotEmpty && u.path != '/') || u.hasQuery) {
    return [url];
  }
  final origin = u.origin;
  return [
    url,
    '$origin/api/v1/opds', // BookOrbit
    '$origin/opds', // Calibre-Web
    '$origin/opds/v1.2/catalog', // Komga
  ];
}

/// What LCS's code holds when it carries the password: its own `lcs://` link,
/// not a web address, so a camera app has nothing to open (a browser would
/// keep the password in its history). [name] is what the device then calls the
/// server.
String serverCodeText(String url, String password, {String name = ''}) {
  final short = _short(name);
  return Uri(scheme: 'lcs', host: 'connect', queryParameters: {
    'url': url,
    'password': password,
    if (short.isNotEmpty) 'name': short,
  }).toString();
}

/// A longer name makes a denser code, and doesn't fit in a list of servers.
String _short(String name) => name.characters.take(40).string.trim();

/// The server in a scanned QR code, or null when it isn't one. LCS's code is
/// its plain address (`http://192.168.1.5:8081`) or [serverCodeText]. An
/// address with anything else in it that a link can carry (a login, a query, a
/// fragment) is some other code.
({String url, String? password, String? name})? scannedServer(String text) {
  var u = Uri.tryParse(text.trim());
  String? password;
  var name = '';
  if (u != null && u.isScheme('lcs')) {
    if (u.host != 'connect') return null;
    final Map<String, String> query;
    try {
      query = u.queryParameters;
    } catch (_) {
      return null; // broken %-encoding
    }
    password = query['password'];
    name = _short((query['name'] ?? '').replaceAll(RegExp(r'\s+'), ' '));
    u = Uri.tryParse(query['url'] ?? '');
  }
  if (u == null ||
      !(u.isScheme('http') || u.isScheme('https')) ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment) {
    return null;
  }
  return (
    url: normalizeServerUrl(u.toString()),
    password: password == null || password.isEmpty ? null : password,
    name: name.isEmpty ? null : name,
  );
}
