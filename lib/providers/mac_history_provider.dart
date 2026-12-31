import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/library_filter.dart';
import 'collection_provider.dart';
import 'library_provider.dart';
import 'mac_library_provider.dart';
import 'navigation_provider.dart';
import 'smart_filter_provider.dart';

/// Somewhere the Mac window can be: a page, and in Series the view, its
/// filters and the open series. How Series is sorted isn't part of it.
typedef MacPlace = ({
  NavDestination dest,
  String? series,
  String status,
  String query,
  String? publisher,
  String? genre,
  String? writer,
  String? penciller,
  int? yearMin,
  int? yearMax,
  int? collection,
  String smart,
});

/// Where the window is now.
final macPlaceProvider = Provider<MacPlace>((ref) {
  final dest = ref.watch(navigationProvider);
  final inSeries = dest == NavDestination.library;
  // Series keeps its view behind the other pages; that isn't a new place.
  final f = inSeries ? ref.watch(libraryFilterProvider) : const LibraryFilter();
  return (
    dest: dest,
    series: inSeries ? ref.watch(desktopSeriesProvider) : null,
    status: f.status,
    query: f.query,
    publisher: f.publisher,
    genre: f.genre,
    writer: f.writer,
    penciller: f.penciller,
    yearMin: f.yearMin,
    yearMax: f.yearMax,
    collection: inSeries ? ref.watch(activeCollectionProvider) : null,
    smart: inSeries ? ref.watch(librarySmartFilterProvider) : 'all',
  );
});

/// The shelves [p] lists: everything but the open series.
Object shelvesOf(MacPlace p) => (
      p.status,
      p.query,
      p.publisher,
      p.genre,
      p.writer,
      p.penciller,
      p.yearMin,
      p.yearMax,
      p.collection,
      p.smart,
    );

typedef MacHistory = ({List<MacPlace> back, List<MacPlace> forward});

/// Where the Mac window has been, for the back and forward arrows. The sidebar
/// watches it, so it follows along from the start. Not saved.
class MacHistoryNotifier extends Notifier<MacHistory> {
  static const _limit = 50;
  late MacPlace _now;

  /// Where an arrow led, while the window is still there: shelves come back
  /// as they were left, not at their top.
  MacPlace? get returnedTo => _returnedTo;
  MacPlace? _returnedTo;

  @override
  MacHistory build() {
    _now = ref.read(macPlaceProvider);
    ref.listen(macPlaceProvider, (_, next) => _moved(next));
    return (back: const [], forward: const []);
  }

  void _moved(MacPlace next) {
    final from = _now;
    if (next == from) return; // back and forward land here
    _now = next;
    _returnedTo = null;
    // Typing a search or picking filters changes the shelves you're on.
    if (_sameShelves(from, next)) return;
    // Closing a series (Esc, the Series link) is the back arrow's job done.
    if (from.series != null &&
        state.back.isNotEmpty &&
        next == state.back.last) {
      state = (
        back: state.back.sublist(0, state.back.length - 1),
        forward: [...state.forward, from],
      );
      return;
    }
    final back = [...state.back, from];
    state = (
      back: back.length > _limit ? back.sublist(1) : back,
      forward: const [],
    );
  }

  static bool _sameShelves(MacPlace a, MacPlace b) =>
      a.dest == NavDestination.library &&
      b.dest == NavDestination.library &&
      a.series == null &&
      b.series == null &&
      a.status == b.status &&
      a.collection == b.collection &&
      a.smart == b.smart;

  void back() => _go(-1);
  void forward() => _go(1);

  void _go(int way) {
    final from = [...(way < 0 ? state.back : state.forward)];
    final to = [...(way < 0 ? state.forward : state.back)];
    MacPlace? target;
    while (target == null && from.isNotEmpty) {
      final p = from.removeLast();
      if (p != _now && _exists(p)) target = p;
    }
    if (target != null) to.add(_now);
    state = way < 0 ? (back: from, forward: to) : (back: to, forward: from);
    if (target == null) return;
    _now = _returnedTo = target;
    _show(target);
  }

  /// Not a page that is hidden now, or a series, collection or smart list that
  /// is gone.
  bool _exists(MacPlace p) {
    if (ref.read(hiddenDestinationsProvider).contains(p.dest)) return false;
    if (p.series != null &&
        !ref.read(allSeriesProvider).any((s) => s.id == p.series)) {
      return false;
    }
    final collections = ref.read(collectionsProvider).value;
    if (p.collection != null &&
        !(collections?.any((c) => c.id == p.collection) ?? true)) {
      return false;
    }
    final lists = ref.read(smartFilterListProvider).value;
    return p.smart == 'all' ||
        (lists?.any((f) => 'smart:${f.id}' == p.smart) ?? true);
  }

  void _show(MacPlace p) {
    ref.read(navigationProvider.notifier).go(p.dest);
    if (p.dest != NavDestination.library) return;
    final filters = ref.read(libraryFilterProvider.notifier);
    final sorted = ref.read(libraryFilterProvider);
    filters.show(LibraryFilter(
      sort: sorted.sort,
      order: sorted.order,
      status: p.status,
      query: p.query,
      publisher: p.publisher,
      genre: p.genre,
      writer: p.writer,
      penciller: p.penciller,
      yearMin: p.yearMin,
      yearMax: p.yearMax,
    ));
    ref.read(activeCollectionProvider.notifier).select(p.collection);
    final smart = ref.read(librarySmartFilterProvider.notifier);
    final list = int.tryParse(p.smart.replaceFirst('smart:', ''));
    list == null ? smart.clear() : smart.select(list);
    final series = ref.read(desktopSeriesProvider.notifier);
    p.series == null ? series.close() : series.open(p.series!);
  }
}

final macHistoryProvider =
    NotifierProvider<MacHistoryNotifier, MacHistory>(MacHistoryNotifier.new);
