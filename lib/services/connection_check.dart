import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// What can keep a device from this Mac's server, in the order it is looked for.
enum ConnectionFault {
  noNetwork(
      "This Mac isn't on a network",
      'Connect it to the Wi-Fi your iPad or iPhone uses.'),
  noAnswer(
      "LCS doesn't answer at this address",
      'Restart the server, then check again.'),
  otherApp(
      'Another app answers at this address',
      'Quit that app, or change the port in Settings → Server.'),
  password(
      "LCS doesn't take this password",
      'Restart the server, then check again.'),
  firewall(
      "This Mac's firewall keeps devices out",
      'Open System Settings → Network → Firewall → Options and allow '
          'incoming connections for LCS.');

  final String title, line;
  const ConnectionFault(this.title, this.line);
}

/// Whether [healthz] is an LCS's answer. A bare `ok` is any program's; the lines
/// after it are the server's own. A 503 can be one too: a folder it can't read.
bool isServerHealth(String healthz) => healthz
    .split('\n')
    .any((l) => RegExp('^(version|last_scan|writeback_errors|server_id):')
        .hasMatch(l));

/// Whether macOS's firewall tool says that it blocks everything (State = 2) or
/// one of the apps asked about. Words it doesn't know mean no: a fault that
/// isn't there must never be named.
bool firewallBlocks(String report) {
  final state =
      RegExp(r'State\s*=\s*(\d)').firstMatch(report)?.group(1);
  if (state == '2') return true;
  if (state != '1') return false;
  return RegExp(r'\b(is|are) blocked\b', caseSensitive: false)
      .hasMatch(report);
}

/// Goes the way a device goes, from this Mac: the address, then the password.
/// Null when all of it works. The password goes only to something that answered
/// as LCS. What a device meets on the way here (guest Wi-Fi, a permission it
/// lacks) can't be seen from the Mac.
Future<ConnectionFault?> checkConnection(
  http.Client client, {
  required String? address,
  required String username,
  required String password,
  required Future<String> Function() firewall,
  @visibleForTesting Duration limit = const Duration(seconds: 6),
}) async {
  if (address == null) return ConnectionFault.noNetwork;
  Future<http.Response> get(String path, [Map<String, String>? headers]) async {
    final request = http.Request('GET', Uri.parse('$address$path'))
      ..followRedirects = false
      ..headers.addAll(headers ?? const {});
    return http.Response.fromStream(await client.send(request));
  }

  try {
    final health = await get('/healthz').timeout(limit);
    if (!isServerHealth(health.body)) return ConnectionFault.otherApp;
    final login = await get('/library/refresh/status', {
      'Authorization':
          'Basic ${base64.encode(utf8.encode('$username:$password'))}',
    }).timeout(limit);
    if (login.statusCode == 401) return ConnectionFault.password;
    if (login.statusCode != 200) return ConnectionFault.noAnswer;
  } catch (_) {
    return ConnectionFault.noAnswer;
  }
  try {
    if (firewallBlocks(await firewall().timeout(limit))) {
      return ConnectionFault.firewall;
    }
  } catch (e) {
    debugPrint('firewall not read: $e');
  }
  return null;
}
