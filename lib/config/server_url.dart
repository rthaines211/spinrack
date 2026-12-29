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

/// The server address in a scanned QR code, or null when it isn't one. LCS's
/// code is its plain address (`http://192.168.1.5:8081`), so anything else a
/// link can carry (a login, a query, a fragment) means it's some other code.
String? scannedServerUrl(String text) {
  final u = Uri.tryParse(text.trim());
  if (u == null ||
      !(u.isScheme('http') || u.isScheme('https')) ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment) {
    return null;
  }
  return normalizeServerUrl(u.toString());
}
