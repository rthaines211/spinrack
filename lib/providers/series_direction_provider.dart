import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reader_settings.dart';
import 'providers.dart';

const _prefsKey = 'reader_series_direction';

/// Per-series reading direction ('ltr' | 'rtl') over the global setting.
/// Kept on the device (the server has no column for it). On the Mac, Aa's
/// direction is always the series'; on the iPad and iPhone only a series that
/// has one here keeps its own: from Aa's "Direction just for this series", or from an ePUB
/// that says it reads right to left.
class SeriesDirectionNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    final raw = ref.watch(sharedPrefsProvider).getString(_prefsKey);
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {
      return const {};
    }
  }

  Future<void> set(String seriesId, String direction) async {
    state = {...state, seriesId: direction};
    await ref.read(sharedPrefsProvider).setString(_prefsKey, jsonEncode(state));
  }

  /// The series follows the global direction again.
  Future<void> clear(String seriesId) async {
    state = {...state}..remove(seriesId);
    await ref.read(sharedPrefsProvider).setString(_prefsKey, jsonEncode(state));
  }
}

final seriesDirectionProvider =
    NotifierProvider<SeriesDirectionNotifier, Map<String, String>>(
        SeriesDirectionNotifier.new);

/// [s] with the series' own direction, when it has one, or else the book's
/// ([bookIsRtl]: it says its pages turn right to left).
ReaderSettings effectiveReaderSettings(
    ReaderSettings s, String? seriesId, Map<String, String> overrides,
    {bool bookIsRtl = false}) {
  final d = overrides[seriesId] ?? (bookIsRtl ? 'rtl' : null);
  return d == null ? s : s.copyWith(readingDirection: d);
}
