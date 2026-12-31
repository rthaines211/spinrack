import 'package:http/http.dart' as http;

/// Where the id of the LCS behind a source is kept, by the source's id. It is
/// learned at every sync, so it is known before an address changes. Not in
/// `ServerSource`: a changed source restarts all that watches it.
String lcsIdKey(String sourceId) => 'lcs_id_$sourceId';

typedef LcsIdLookup = Future<String?> Function(String baseUrl,
    {Map<String, String> headers});

/// The id of the LCS at [baseUrl], from `/healthz`; null when nothing answers,
/// or it's an older LCS or something else. [headers] is for a proxy in front:
/// `/healthz` itself needs no login.
Future<String?> fetchLcsId(String baseUrl,
    {Map<String, String> headers = const {}}) async {
  final client = http.Client();
  try {
    final res = await client
        .get(Uri.parse('$baseUrl/healthz'), headers: headers)
        .timeout(const Duration(seconds: 5));
    // Whatever the status: with a folder away it answers 503, and says who it is.
    return RegExp(r'^server_id: ([0-9a-f]{32})$', multiLine: true)
        .firstMatch(res.body)
        ?.group(1);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}
