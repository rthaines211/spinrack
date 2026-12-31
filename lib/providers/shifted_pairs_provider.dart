import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

const _prefsKey = 'reader_shifted_pairs';

/// Mac, two pages: for each comic whose pairs were shifted, the pages that
/// stand alone for it (`shiftPoint`). Kept on the device, like the layout.
class ShiftedPairsNotifier extends Notifier<Map<String, Set<int>>> {
  @override
  Map<String, Set<int>> build() {
    final raw = ref.watch(sharedPrefsProvider).getString(_prefsKey);
    if (raw == null) return const {};
    try {
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(raw) as Map).entries)
          '$key': {...(value as List).cast<int>()},
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> toggle(String comicId, int page) async {
    final now = {...?state[comicId]};
    if (!now.remove(page)) now.add(page);
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != comicId) key: value,
      if (now.isNotEmpty) comicId: now,
    };
    await ref.read(sharedPrefsProvider).setString(
        _prefsKey,
        jsonEncode({
          for (final MapEntry(:key, :value) in state.entries)
            key: value.toList(),
        }));
  }
}

final shiftedPairsProvider =
    NotifierProvider<ShiftedPairsNotifier, Map<String, Set<int>>>(
        ShiftedPairsNotifier.new);
