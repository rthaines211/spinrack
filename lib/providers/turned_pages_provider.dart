import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

const _prefsKey = 'reader_turned_pages';

/// Mac: the pages scanned on their side that someone turned, by comic: how many
/// quarter turns to the right each is shown with (1 to 3). Kept on the device;
/// the comic's file stays as it is.
class TurnedPagesNotifier extends Notifier<Map<String, Map<int, int>>> {
  @override
  Map<String, Map<int, int>> build() {
    final raw = ref.watch(sharedPrefsProvider).getString(_prefsKey);
    if (raw == null) return const {};
    try {
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(raw) as Map).entries)
          '$key': {
            for (final e in (value as Map).entries)
              int.parse('${e.key}'): e.value as int,
          },
      };
    } catch (_) {
      return const {};
    }
  }

  /// One more quarter turn to the right; the fourth is the page as it was.
  Future<void> turn(String comicId, int page) async {
    final now = {...?state[comicId]};
    final turns = ((now.remove(page) ?? 0) + 1) % 4;
    if (turns != 0) now[page] = turns;
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != comicId) key: value,
      if (now.isNotEmpty) comicId: now,
    };
    await ref.read(sharedPrefsProvider).setString(
        _prefsKey,
        jsonEncode({
          for (final MapEntry(:key, :value) in state.entries)
            key: {for (final e in value.entries) '${e.key}': e.value},
        }));
  }
}

final turnedPagesProvider =
    NotifierProvider<TurnedPagesNotifier, Map<String, Map<int, int>>>(
        TurnedPagesNotifier.new);
