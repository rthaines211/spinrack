import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/flavor.dart';
import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../models/comic_info.dart';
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

/// LCS's own sentence on why a comic won't open, null when [e] has none.
String? comicProblem(Object e) {
  if (e is! ApiException) return null;
  try {
    return ComicInfo.problemIn(jsonDecode(e.message));
  } on FormatException {
    return null;
  }
}

/// Whether [host] is an address in someone's home: a private IP, a `.local`
/// name or a bare one.
bool isHomeHost(String host) {
  final ip = RegExp(r'^(\d+)\.(\d+)\.\d+\.\d+$').firstMatch(host);
  if (ip == null) {
    return host.endsWith('.local') ||
        host.isNotEmpty && !host.contains('.') && !host.contains(':');
  }
  final a = int.parse(ip[1]!), b = int.parse(ip[2]!);
  return a == 10 || a == 192 && b == 168 || a == 172 && b >= 16 && b < 32;
}

/// iOS keeps an app from the home network until it's allowed, and a server
/// there then looks switched off. Empty for an address elsewhere.
String localNetworkHint(String address) =>
    !isMac && !isAndroid && isHomeHost(Uri.tryParse(address)?.host ?? '')
        ? ' On your home Wi-Fi? Also check that $appName is on in Settings, '
            'Privacy & Security, Local Network.'
        : '';

/// Why a server didn't give what was asked, for a page that says so. [login]
/// when a new password is the fix.
typedef ServerProblem = ({String title, String line, bool login});

/// [e] from a request to the server called [name] at [address], in words that
/// say what to do about it.
ServerProblem serverProblem(Object? e,
    {required String name, required String address}) {
  final here = LayoutBreakpoint.deviceNoun;
  return switch (e) {
    ApiException(statusCode: 401 || 403) => (
        title: 'Sign in to $name again',
        line: "It answered, but didn't accept the saved login. The password "
            'or key may have changed.',
        login: true
      ),
    ApiException(:final statusCode) when statusCode >= 500 => (
        title: '$name has a problem',
        line: 'It answered with an error ($statusCode). Try again in a '
            'minute. If it goes on, restart the server.',
        login: false
      ),
    ApiException(:final statusCode) => (
        title: "$name didn't answer as expected",
        line: 'It said $statusCode. Check that the address is right and that '
            'the server is up to date.',
        login: false
      ),
    TlsException() => (
        title: "Couldn't connect to $name safely",
        line: "This $here doesn't trust its https certificate. If the server "
            'has no https, use an address that starts with http://.',
        login: false
      ),
    TimeoutException() => (
        title: '$name is taking too long',
        line: 'It may be busy or asleep. Check that it is awake, then try '
            'again.${localNetworkHint(address)}',
        login: false
      ),
    _ => (
        title: "Couldn't reach $name",
        line: "Check that the server is running and you're online."
            '${localNetworkHint(address)}',
        login: false
      ),
  };
}

/// For a page that couldn't be read from this device: nothing a person can
/// look up, so it says what to try. Personal builds keep the error itself.
String loadProblem(Object e) =>
    'Something went wrong. Try again, or close $appName and open it once '
    'more. If it goes on, tell us in Settings, Send feedback.'
    '${isStore ? '' : '\n$e'}';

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
