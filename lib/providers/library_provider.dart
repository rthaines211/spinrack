import 'dart:async';

import 'package:flutter/widgets.dart' show FocusNode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/platform.dart';
import '../models/library_filter.dart';
import '../models/series.dart';
import '../services/library_search.dart';
import '../services/mirror/library_view.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import 'annuals_provider.dart';
import 'connectivity_provider.dart';
import 'mac_server_provider.dart';
import 'download_provider.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'providers.dart';

/// The Library search field's focus, so ⌘F can focus it from the menus.
final librarySearchFocusProvider = Provider<FocusNode>((ref) {
  final node = FocusNode(debugLabel: 'library search');
  ref.onDispose(node.dispose);
  return node;
});

class LibraryFilterNotifier extends Notifier<LibraryFilter> {
  @override
  LibraryFilter build() => const LibraryFilter();

  void setSort(String sort) => state = state.copyWith(sort: sort);
  void setOrder(String order) => state = state.copyWith(order: order);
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

  /// Everything at once: the Mac's arrows, and its links on a series page.
  void show(LibraryFilter filter) => state = filter;

  void reset() => state = const LibraryFilter();
}

final libraryFilterProvider =
    NotifierProvider<LibraryFilterNotifier, LibraryFilter>(
        LibraryFilterNotifier.new);

/// Library straight from the on-device mirror — instant, online or offline.
/// Filtering/sorting is local (services/mirror/library_view.dart); the
/// SyncEngine keeps the mirror current in the background.
final libraryProvider = StreamProvider.autoDispose<List<Series>>((ref) {
  if (ref.watch(macNoFoldersProvider)) return Stream.value(const []);
  final hidden = ref.watch(hiddenSeriesProvider);
  final filter = ref.watch(libraryFilterProvider);
  // Watched only for the "On iPad" view, so download progress doesn't
  // re-run the library query otherwise.
  final onDevice = filter.status == 'on_device'
      ? ref.watch(onDeviceProvider).perSeries.keys.toSet()
      : null;
  final found = ref.watch(librarySearchProvider)?.seriesIds;
  final rows = ref.watch(_libraryRowsProvider);
  if (rows.hasError && !rows.isLoading) {
    return Stream.error(rows.error!, rows.stackTrace);
  }
  final all = _current(rows);
  // Still loading. Not the provider's `future`: that throws, with nobody to
  // catch it, when the app moves to another server before the first read.
  if (all == null) return StreamController<List<Series>>().stream;
  return Stream.value(applyLibraryFilter(hidden.leaveOut(all), filter,
      onDevice: onDevice, found: found));
});

/// [read]'s value, but not the one it keeps while it loads again: after a
/// change of server that is the other server's library.
T? _current<T extends Object>(AsyncValue<T> read) =>
    read.isLoading || read.hasError ? null : read.value;

/// Every series with its reading state, locked ones too: only for the two
/// providers here, which leave those out themselves. Apart from
/// [libraryProvider] so that a key typed in search or a filter doesn't read
/// the whole library from the database again.
final _libraryRowsProvider =
    StreamProvider.autoDispose<List<MirrorSeries>>((ref) {
  final db = ref.watch(mirrorDbProvider);
  return db
      .watchLibrary(countAnnuals: ref.watch(countAnnualsProvider))
      // Very first launch: the mirror is empty because the initial sync
      // hasn't completed. Suppress the emission so the screen stays in its
      // loading state instead of flashing "empty library".
      .asyncMap((all) async =>
          all.isEmpty && await db.getSyncState('last_server_time') == null
              ? null
              : all)
      .where((all) => all != null)
      .cast<List<MirrorSeries>>();
});

final _searchingProvider = Provider.autoDispose<bool>((ref) =>
    !isMac &&
    ref.watch(
        libraryFilterProvider.select((f) => f.query.trim().isNotEmpty)));

/// The words of every issue, read once a search starts. Locked ones too: see
/// [_searchIndexProvider].
final _issueIndexProvider = StreamProvider.autoDispose<IssueIndex>((ref) =>
    ref.watch(mirrorDbProvider).watchIssueTexts().asyncMap(IssueIndex.of));

/// The series that may show, ready to search. Issues are found only through
/// these, so a locked series' comics stay out with it.
final _searchSeriesProvider = Provider.autoDispose<LibrarySearch?>((ref) {
  final rows = _current(ref.watch(_libraryRowsProvider));
  if (rows == null) return null;
  final hidden = ref.watch(hiddenSeriesProvider);
  return LibrarySearch(
      [for (final m in hidden.leaveOut(rows)) m.series], null);
});

final _searchIndexProvider = Provider.autoDispose<LibrarySearch?>((ref) => ref
    .watch(_searchSeriesProvider)
    ?.withIssues(_current(ref.watch(_issueIndexProvider))));

/// What the Library's search finds, series and issues; null when nothing is
/// typed. Not on the Mac: LCS looks in the series names only.
final librarySearchProvider = Provider.autoDispose<LibraryMatches?>((ref) {
  if (!ref.watch(_searchingProvider)) return null;
  final search = ref.watch(_searchIndexProvider);
  if (search == null) return const LibraryMatches();
  final filter = ref.watch(libraryFilterProvider);
  final here = filter.status == 'on_device';
  // Without a connection a comic that isn't on the device can't be opened.
  final onDevice = here || !ref.watch(connectivityProvider)
      ? ref.watch(onDeviceProvider)
      : null;
  final series = here ? onDevice!.perSeries.keys.toSet() : null;
  return search.find(filter.query,
      where: (s) => fitsLibraryFilter(s, filter, onDevice: series),
      issueWhere: onDevice?.comicIds.contains);
});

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

