import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reader_settings.dart';
import 'providers.dart';
import 'series_reading_provider.dart';

const _prefsKey = 'reader_series_direction';

/// Per-series reading direction ('ltr' | 'rtl') over the global setting.
/// Kept on the device, and on the Mac in LCS too (`series_reading_provider.dart`),
/// whose word goes before the one here. On the Mac, Aa's
/// direction is always the series'; on the iPad and iPhone only a series that
/// has one here keeps its own, and it gets one from an ePUB that says it reads
/// right to left.
class SeriesDirectionNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() {
    final inLcs = ref.watch(keepsSeriesReadingProvider)
        ? ref.watch(seriesReadingProvider).value
        : null;
    return {
      ...onThisDevice,
      for (final MapEntry(:key, :value) in (inLcs ?? const {}).entries)
        if (value.direction.isNotEmpty) key: value.direction,
    };
  }

  /// Those kept here.
  Map<String, String> get onThisDevice {
    final raw = ref.read(sharedPrefsProvider).getString(_prefsKey);
    if (raw == null) return const {};
    try {
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {
      return const {};
    }
  }

  /// [picked]: someone chose it, so their other devices get it. False when a
  /// book said so, which it says to each of them.
  Future<void> set(String seriesId, String direction,
      {bool picked = true}) async {
    final here = {...onThisDevice, seriesId: direction};
    state = {...state, seriesId: direction};
    final saved =
        ref.read(sharedPrefsProvider).setString(_prefsKey, jsonEncode(here));
    if (picked && ref.read(keepsSeriesReadingProvider)) {
      await keepDirection(ref, seriesId, direction);
    }
    await saved;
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
