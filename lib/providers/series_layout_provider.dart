import 'dart:convert';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reader_settings.dart';
import '../services/page_cleanup.dart' show stripAspect;
import 'providers.dart';

const _prefsKey = 'reader_series_layout';

/// Mac: the layout picked for each series ('single' | 'double' | 'scroll'),
/// over the one in Settings. Kept on this Mac.
class SeriesLayoutNotifier extends Notifier<Map<String, String>> {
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

  Future<void> set(String seriesId, String layout) async {
    state = {...state, seriesId: layout};
    await ref.read(sharedPrefsProvider).setString(_prefsKey, jsonEncode(state));
  }
}

final seriesLayoutProvider =
    NotifierProvider<SeriesLayoutNotifier, Map<String, String>>(
        SeriesLayoutNotifier.new);

/// A comic drawn as one long strip (a webtoon), going by its pages' [sizes]:
/// most of them are much taller than a page of a book.
bool isStripComic(List<Size?>? sizes) {
  final known = [...?sizes?.nonNulls];
  return known.isNotEmpty &&
      known.where((s) => s.height > stripAspect * s.width).length * 2 >
          known.length;
}

/// The layout [s] shows on the Mac.
String layoutOf(ReaderSettings s) =>
    s.readingMode == 'scroll' ? 'scroll' : s.pageLayout;

/// Mac: [s] as a comic shows: in its series' [own] layout, else one long strip
/// scrolls, else as Settings says. Two Pages has no zoom steps.
ReaderSettings withLayout(ReaderSettings s,
    {required String? own, required bool strip}) {
  final layout = own ?? (strip ? 'scroll' : layoutOf(s));
  return switch (layout) {
    'scroll' => s.copyWith(readingMode: 'scroll'),
    'double' =>
      s.copyWith(readingMode: 'page', pageLayout: 'double', zoomMode: 'off'),
    _ => s.copyWith(readingMode: 'page', pageLayout: 'single'),
  };
}
