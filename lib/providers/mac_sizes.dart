import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// How big LCS draws its words, and the covers on its shelves. Each is kept on
/// this Mac.

enum TextSize {
  normal('Normal', 1),
  large('Large', 1.15),
  largest('Largest', 1.3);

  const TextSize(this.label, this.scale);
  final String label;
  final double scale;
}

enum CoverSize {
  small('Small', .72),
  medium('Medium', 1),
  large('Large', 1.45);

  const CoverSize(this.label, this.scale);
  final String label;

  /// Of the width a cover aims for (`ShelfGrid.target`).
  final double scale;
}

class TextSizeNotifier extends Notifier<TextSize> {
  static const _key = 'mac_text_size';

  @override
  TextSize build() =>
      TextSize.values.asNameMap()[
          ref.watch(sharedPrefsProvider).getString(_key)] ??
      TextSize.normal;

  void set(TextSize size) {
    state = size;
    ref.read(sharedPrefsProvider).setString(_key, size.name);
  }
}

final textSizeProvider =
    NotifierProvider<TextSizeNotifier, TextSize>(TextSizeNotifier.new);

class CoverSizeNotifier extends Notifier<CoverSize> {
  static const _key = 'mac_cover_size';

  @override
  CoverSize build() =>
      CoverSize.values.asNameMap()[
          ref.watch(sharedPrefsProvider).getString(_key)] ??
      CoverSize.medium;

  void set(CoverSize size) {
    state = size;
    ref.read(sharedPrefsProvider).setString(_key, size.name);
  }
}

final coverSizeProvider =
    NotifierProvider<CoverSizeNotifier, CoverSize>(CoverSizeNotifier.new);

/// Series as a list instead of covers.
class SeriesAsListNotifier extends Notifier<bool> {
  static const _key = 'mac_series_list';

  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_key) ?? false;

  void set(bool on) {
    state = on;
    ref.read(sharedPrefsProvider).setBool(_key, on);
  }
}

final seriesAsListProvider =
    NotifierProvider<SeriesAsListNotifier, bool>(SeriesAsListNotifier.new);

/// Settings' Text Size for everything in the window. What holds a line of words
/// asks `grown` for its height, so that it grows with them. The reader has its
/// own sizes (`readerRoute`).
class MacTextSize extends ConsumerWidget {
  final Widget child;
  const MacTextSize({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(ref.watch(textSizeProvider).scale)),
        child: child,
      );
}
