import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/series.dart';
import 'collection_provider.dart';
import 'library_provider.dart';
import 'lock_provider.dart';
import 'smart_filter_provider.dart';

/// The series picked out on the Mac's shelves, by id, as Finder does it: ⌘-click
/// flips one, ⇧-click takes all from the last one to that one.
class SeriesSelection extends Notifier<Set<String>> {
  String? _anchor;

  /// The last one clicked or reached.
  String? _tip;

  /// What the last [extend] added, so the next one replaces only that.
  Set<String> _range = const {};

  @override
  Set<String> build() => const {};

  void toggle(String id) {
    _anchor = _tip = id;
    _range = const {};
    state = state.contains(id)
        ? ({...state}..remove(id))
        : {...state, id};
  }

  /// Selects as far as [id] in [shown], the ids on the shelves in their order.
  /// The arrow keys say which one they left ([from]): a new place starts a new
  /// range.
  void extend(String id, List<String> shown, {String? from}) {
    if (from != null && (from != _tip || _anchor == null)) {
      _anchor = from;
      _range = const {};
    }
    _tip = id;
    final to = shown.indexOf(id);
    if (to < 0) return;
    var start = shown.indexOf(_anchor ?? id);
    if (start < 0) start = to;
    _anchor = shown[start];
    final kept = state.difference(_range);
    _range = shown
        .sublist(start < to ? start : to, (start < to ? to : start) + 1)
        .where((s) => !kept.contains(s))
        .toSet();
    state = {...kept, ..._range};
  }

  void all(List<String> shown) {
    _range = const {};
    state = shown.toSet();
  }

  void clear() {
    _anchor = _tip = null;
    _range = const {};
    if (state.isNotEmpty) state = const {};
  }
}

final seriesSelectionProvider =
    NotifierProvider<SeriesSelection, Set<String>>(SeriesSelection.new);

/// What the Mac's shelves list now, in their order; null while it loads.
final shelfSeriesProvider = Provider.autoDispose<List<Series>?>((ref) {
  final smart = ref.watch(librarySmartFilterProvider);
  if (smart.startsWith('smart:')) {
    final id = int.tryParse(smart.substring(6));
    return id == null ? null : ref.watch(shownSmartFilterProvider(id)).value;
  }
  final list = ref.watch(libraryProvider).value;
  final collection = ref.watch(activeCollectionProvider);
  if (collection == null || list == null) return list;
  final ids = ref
      .watch(shownCollectionsProvider)
      .value
      ?.where((c) => c.id == collection)
      .firstOrNull
      ?.seriesIds
      .toSet();
  return ids == null
      ? null
      : [
          for (final s in list)
            if (ids.contains(s.id)) s,
        ];
});

/// The selected series that are on the shelves: a filter can hide some.
final pickedSeriesProvider = Provider.autoDispose<List<Series>>((ref) {
  final ids = ref.watch(seriesSelectionProvider);
  if (ids.isEmpty) return const [];
  return [
    for (final s in ref.watch(shelfSeriesProvider) ?? const <Series>[])
      if (ids.contains(s.id)) s,
  ];
});
