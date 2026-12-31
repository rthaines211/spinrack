import 'dart:convert';

import 'api_client.dart';

/// The server's own words for [e] when it sent any, else that it can't be
/// reached.
String apiErrorText(Object e) {
  if (e is! ApiException) return "Couldn't reach the server";
  try {
    final j = jsonDecode(e.message);
    if (j is Map && j['error'] is String) return j['error'] as String;
  } catch (_) {}
  return e.message;
}
