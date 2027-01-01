import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/api_client.dart';
import 'mac_server_provider.dart';
import 'providers.dart';

/// A matching data file that LCS can't use.
class BadDataFile {
  final String path;

  /// What's wrong with it, in the server's own sentence, which names the file.
  final String text;
  const BadDataFile({required this.path, required this.text});
}

const dataFileAskAgain = Duration(seconds: 10);

/// The chosen matching data file when the server can't read it; null when it
/// can, when none is chosen and while the server is off. LCS takes a file up by
/// itself once it can be read, so a bad one is asked about again.
final macDataFileProvider = FutureProvider<BadDataFile?>((ref) async {
  final up = ref.watch(macServerProvider.select((s) => s?.isUp ?? false));
  final path = ref.watch(macServerProvider.select((s) => s?.matchingData));
  if (!up || path == null) return null;
  final Map<String, dynamic> j;
  try {
    j = await ref
        .watch(apiClientProvider)
        .requestJson('GET', '/admin/match/data') as Map<String, dynamic>;
  } on ApiException {
    return null; // an older server
  }
  final text = j['text'] as String? ?? '';
  if (text.isEmpty) return null;
  final again = Timer(dataFileAskAgain, ref.invalidateSelf);
  ref.onDispose(again.cancel);
  return BadDataFile(path: j['path'] as String? ?? path, text: text);
});
