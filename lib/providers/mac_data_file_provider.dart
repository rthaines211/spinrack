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

/// The chosen matching data file when the server can't read it; null when it
/// can, when none is chosen and while the server is off.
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
  return text.isEmpty
      ? null
      : BadDataFile(path: j['path'] as String? ?? path, text: text);
});
