import 'dart:async';

import 'package:flutter/widgets.dart' show FocusNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/platform.dart';
import '../models/library_filter.dart';
import '../models/series.dart';
import '../services/library_search.dart';
import '../services/mirror/library_view.dart';
import 'annuals_provider.dart';
import 'mac_server_provider.dart';
import 'download_provider.dart';
import 'mac_library_provider.dart' show newIssueSeriesProvider;
import 'mirror_provider.dart';
import 'providers.dart';
import 'series_reading_provider.dart';

/// The Library search field's focus, so ⌘F can focus it from the menus.
final librarySearchFocusProvider = Provider<FocusNode>((ref) {
  final node = FocusNode(debugLabel: 'library search');
  ref.onDispose(node.dispose);
  return node;
});

class LibraryFilterNotifier extends Notifier<LibraryFilter> {
  static const _macSortKey = 'mac_series_sort';

  /// LCS opens Series sorted as it was left. SpinRack starts at Name.
  @override
  LibraryFilter build() {
    if (!isMac) return const LibraryFilter();
    final saved = ref.read(sharedPrefsProvider).getStringList(_macSortKey);
    return switch (saved) {
      [final sort, final order && ('asc' || 'desc')] =>
        LibraryFilter(sort: sort, order: order),
      _ => const LibraryFilter(),
    };
  }

  void setSort(String sort) => _sorted(state.copyWith(sort: sort));
  void setOrder(String order) => _sorted(state.copyWith(order: order));

  void _sorted(LibraryFilter filter) {
    state = filter;
    if (!isMac) return;
    ref
        .read(sharedPrefsProvider)
        .setStringList(_macSortKey, [filter.sort, filter.order]);
  }

  void setStatus(String status) => state = state.copyWith(status: status);
  void setQuery(String query) => state = state.copyWith(query: query);

  void setPublisher(String? publisher) => state = publisher == null
      ? state.copyWith(clearPublisher: true)
      : state.copyWith(publisher: publisher);

  void setGenre(String? genre) => state = genre == null
      ? state.copyWith(clearGenre: true)
      : state.copyWith(genre: genre);

  void setWriter(String? writer) => state = writer == null
      ? state.copyWith(clearWriter: true)
      : state.copyWith(writer: writer);

  void setPenciller(String? penciller) => state = penciller == null
      ? state.copyWith(clearPenciller: true)
      : state.copyWith(penciller: penciller);

  /// Picks [value] of a kind beside the others of it, or drops it again.
  void toggleValue(String kind, String value) {
    final now = state.valuesOf(kind);
    state = state.withValues(kind,
        now.contains(value) ? ([...now]..remove(value)) : [...now, value]);
  }

  void clearKind(String kind) => state = state.withValues(kind, const []);

  void setYearRange(int? min, int? max) {
    var updated = state;
    if (min == null) {
      updated = updated.copyWith(clearYearMin: true);
    } else {
      updated = updated.copyWith(yearMin: min);
    }
    if (max == null) {
      updated = updated.copyWith(clearYearMax: true);
    } else {
      updated = updated.copyWith(yearMax: max);
    }
    state = updated;
  }

  void clearMetadataFilters() => state = state.copyWith(
        clearPublisher: true,
        clearGenre: true,
        clearWriter: true,
        clearPenciller: true,
        clearYearMin: true,
        clearYearMax: true,
      );

  /// Drops the search and the filters; the view and its sort stay.
  void clearSearchAndFilters() {
    setQuery('');
    clearMetadataFilters();
  }

  /// Everything at once: the Mac's arrows, and its links on a series page.
  void show(LibraryFilter filter) => state = filter;

  void reset() => state = const LibraryFilter();
}

final libraryFilterProvider =
    NotifierProvider<LibraryFilterNotifier, LibraryFilter>(
        LibraryFilterNotifier.new);

/// The series in a view that isn't about how far each is read: those with a
/// download for "On iPad", those with a new comic for New Issues. Null in the
/// other views, so that download progress doesn't run the library again there.
final listedByStatusProvider = Provider.autoDispose<Set<String>?>((ref) =>
    switch (ref.watch(libraryFilterProvider.select((f) => f.status))) {
      'on_device' => ref.watch(onDeviceProvider).perSeries.keys.toSet(),
      'new_issues' => ref.watch(newIssueSeriesProvider).value ?? const {},
      _ => null,
    });

/// Library straight from the on-device mirror — instant, online or offline.
/// Filtering/sorting is local (services/mirror/library_view.dart); the
/// SyncEngine keeps the mirror current in the background.
final libraryProvider = StreamProvider.autoDispose<List<Series>>((ref) {
  if (ref.watch(macNoFoldersProvider)) return Stream.value(const []);
  final db = ref.watch(mirrorDbProvider);
  final filter = ref.watch(libraryFilterProvider);
  final onDevice = ref.watch(listedByStatusProvider);
  final found = ref.watch(librarySearchProvider)?.has;
  final stars = ref.watch(seriesStarsProvider);
  // The library is read once for everyone. A query of its own would read it
  // again for every letter typed in the search.
  return switch (ref.watch(mirrorLibraryProvider)) {
    AsyncValue(value: final all?) => () async* {
        // Very first launch: the mirror is empty because the initial sync
        // hasn't completed. Suppress the emission so the screen stays in its
        // loading state instead of flashing "empty library".
        if (all.isEmpty &&
            await db.getSyncState('last_server_time') == null) {
          return;
        }
        yield applyLibraryFilter(all, filter,
            onDevice: onDevice, found: found, stars: stars);
      }(),
    AsyncValue(:final error?, :final stackTrace) =>
      Stream.error(error, stackTrace),
    _ => const Stream.empty(),
  };
});

final _searchingProvider = Provider.autoDispose<bool>((ref) =>
    isMac &&
    ref.watch(
        libraryFilterProvider.select((f) => f.query.trim().isNotEmpty)));

/// The words of every issue, read once a search starts. They stay a while after
/// it: a big library's take seconds, and the next search is often a minute away.
final _issueIndexProvider = StreamProvider.autoDispose<IssueIndex>((ref) {
  final link = ref.keepAlive();
  Timer? timer;
  ref
    ..onCancel(() => timer = Timer(const Duration(minutes: 5), link.close))
    ..onResume(() => timer?.cancel())
    ..onDispose(() => timer?.cancel());
  return ref
      .watch(mirrorDbProvider)
      .watchIssueTexts()
      .asyncMap(IssueIndex.of);
});

/// The series that may show, ready to search.
final _searchSeriesProvider = Provider.autoDispose<LibrarySearch?>((ref) {
  final all = ref.watch(mirrorLibraryProvider).value;
  return all == null ? null : LibrarySearch([for (final m in all) m.series], null);
});

final _searchIndexProvider = Provider.autoDispose<LibrarySearch?>((ref) => ref
    .watch(_searchSeriesProvider)
    ?.withIssues(ref.watch(_issueIndexProvider).value));

/// What the search in LCS finds: names, people, publishers and the titles of
/// issues, and near misses when nothing fits. Null when nothing is typed, while
/// the library is still being read, and on the iPad, which looks in the series
/// names only.
final librarySearchProvider = Provider.autoDispose<LibraryMatches?>((ref) =>
    ref.watch(_searchingProvider)
        ? ref
            .watch(_searchIndexProvider)
            ?.find(ref.watch(libraryFilterProvider.select((f) => f.query)))
        : null);

final seriesDetailProvider =
    StreamProvider.autoDispose.family<SeriesDetail, String>((ref, seriesId) {
  final db = ref.watch(mirrorDbProvider);
  return db
      .watchSeriesDetail(seriesId,
          countAnnuals: ref.watch(countAnnualsProvider))
      .map((detail) {
    if (detail == null) {
      throw Exception('Series not in local mirror: $seriesId');
    }
    return detail;
  });
});

class LibraryViewModeNotifier extends Notifier<String> {
  @override
  String build() {
    final prefs = ref.watch(sharedPrefsProvider);
    return prefs.getString('library_view_mode') ?? 'grid';
  }

  void toggle() {
    final newMode = state == 'grid' ? 'list' : 'grid';
    state = newMode;
    ref.read(sharedPrefsProvider).setString('library_view_mode', newMode);
  }
}

final libraryViewModeProvider =
    NotifierProvider<LibraryViewModeNotifier, String>(
  LibraryViewModeNotifier.new,
);

/// Active smart filter selection for the library.
/// 'all' = no filter, 'smart:`<id>`' = specific smart filter.
class LibrarySmartFilterNotifier extends Notifier<String> {
  @override
  String build() => 'all';

  void select(int filterId) => state = 'smart:$filterId';
  void clear() => state = 'all';
}

final librarySmartFilterProvider =
    NotifierProvider<LibrarySmartFilterNotifier, String>(
  LibrarySmartFilterNotifier.new,
);

