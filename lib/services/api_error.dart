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

/// Why a rename was refused, as a sentence: the server's own words, or [taken]
/// from one that only said that something has the name already.
String renameErrorText(Object e, {String taken = ''}) {
  if (e is ApiException && e.statusCode == 409 && taken.isNotEmpty) {
    final said = apiErrorText(e);
    if (said == e.message) return taken;
  }
  final text = apiErrorText(e);
  if (text.isEmpty) return "The server couldn't rename it";
  return text[0].toUpperCase() + text.substring(1);
}
