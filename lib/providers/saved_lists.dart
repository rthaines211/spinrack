import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import 'connectivity_provider.dart';
import 'mac_server_provider.dart';
import 'providers.dart';
import 'source_provider.dart';

/// The collections and smart lists LCS last had, kept for the times its server
/// is off: the window lists the series then too.
String savedCollectionsKey(String sourceId) => 'mac_collections_$sourceId';
String savedSmartListsKey(String sourceId) => 'mac_smart_lists_$sourceId';

/// What [fetch] answers, kept under [key] of the source. While LCS's server is
/// off, or when it doesn't answer, it is what was kept, and it is asked for again
/// once the server is there. SpinRack only fetches.
Future<List<T>> fetchOrSaved<T>(
  Ref ref, {
  required String Function(String sourceId) key,
  required Future<List<T>> Function() fetch,
  required T Function(Map<String, dynamic>) fromJson,
  required Map<String, dynamic> Function(T) toJson,
}) async {
  if (!isMac) return fetch();
  final prefs = ref.watch(sharedPrefsProvider);
  final at = key(ref.watch(activeSourceProvider.select((s) => s.id)));
  final up = ref.watch(macServerUpProvider);
  List<T>? saved;
  try {
    final text = prefs.getString(at);
    if (text != null) {
      saved = [
        for (final m in (jsonDecode(text) as List).cast<Map<String, dynamic>>())
          fromJson(m),
      ];
    }
  } catch (_) {
    // Not something this version can read.
  }
  if (saved != null && !up) return saved;
  try {
    final list = await fetch();
    if (ref.mounted) {
      unawaited(prefs.setString(at, jsonEncode([for (final l in list) toJson(l)])));
    }
    return list;
  } catch (_) {
    if (saved == null) rethrow;
    if (ref.mounted) {
      ref.listen(connectivityProvider, (_, online) {
        if (online) ref.invalidateSelf();
      });
      final again = Timer(const Duration(seconds: 10), ref.invalidateSelf);
      ref.onDispose(again.cancel);
    }
    return saved;
  }
}
