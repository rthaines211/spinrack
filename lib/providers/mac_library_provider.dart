import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/library_filter.dart';
import '../models/scan_status.dart';
import '../models/series.dart';
import 'collection_provider.dart';
import 'library_provider.dart';
import 'mac_server_provider.dart';
import 'mirror_provider.dart';
import 'navigation_provider.dart';
import 'providers.dart';
import 'scan_status_provider.dart';

/// The series open over the Mac's Series shelves; null shows the shelves.
class DesktopSeriesNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(macNoFoldersProvider); // closes with the last folder
    return null;
  }

  void open(String seriesId) => state = seriesId;
  void close() => state = null;
}

final desktopSeriesProvider =
    NotifierProvider<DesktopSeriesNotifier, String?>(DesktopSeriesNotifier.new);

/// Whether a series page lists its issues as covers or as files; kept while
/// LCS runs.
class SeriesFilesNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void show(bool files) => state = files;
}

final seriesFilesProvider =
    NotifierProvider<SeriesFilesNotifier, bool>(SeriesFilesNotifier.new);

/// Every series in the library, whatever Series is filtered to.
final allSeriesProvider = Provider<List<Series>>((ref) => [
      for (final m in ref.watch(mirrorLibraryProvider).value ?? const [])
        m.series,
    ]);

/// Newest first, without the ones already there when the server started
/// recording when a series was added (1970).
final justInProvider = Provider<List<Series>>((ref) => [
      for (final s in ref.watch(allSeriesProvider))
        if (s.createdAt.year > 2000) s,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)));

/// Opens Series on one of its views, closing an open series: all of it, a
/// reading [status], a [collection] or a [smartList]. All of it also drops the
/// filters, so nothing a link on a series page left hides the rest.
void showSeries(WidgetRef ref,
    {String status = 'all', int? collection, int? smartList}) {
  ref.read(navigationProvider.notifier).go(NavDestination.library);
  ref.read(desktopSeriesProvider.notifier).close();
  final filters = ref.read(libraryFilterProvider.notifier)..setStatus(status);
  if (status == 'all' && collection == null && smartList == null) {
    filters.clearMetadataFilters();
  }
  ref.read(activeCollectionProvider.notifier).select(collection);
  final smart = ref.read(librarySmartFilterProvider.notifier);
  smartList == null ? smart.clear() : smart.select(smartList);
}

/// Opens Series on every series by a [publisher], [writer] or [penciller], or
/// of a [genre].
void showSeriesBy(WidgetRef ref,
    {String? publisher, String? writer, String? penciller, String? genre}) {
  showSeries(ref);
  final sorted = ref.read(libraryFilterProvider);
  // No search either: one still typed would hide some of them.
  ref.read(libraryFilterProvider.notifier).show(LibraryFilter(
      sort: sorted.sort,
      order: sorted.order,
      publisher: publisher,
      genre: genre,
      writer: writer,
      penciller: penciller));
}

/// The last scan the server told of, in ms: it forgets when it restarts.
const _lastScanKey = 'mac_last_scan';

/// What the server says of its scans; null while it isn't running or can't say.
final macScanProvider = FutureProvider.autoDispose<ScanStatus?>((ref) async {
  final running =
      ref.watch(macServerProvider.select((s) => s?.state == 'running'));
  // Again once a scan started from here is done.
  ref.watch(scanStatusProvider.select((s) => s.phase));
  // And each time the page is opened: the server goes on reading comics after
  // a scan, and finds more that can't be read.
  ref.watch(
      navigationProvider.select((d) => d == NavDestination.server));
  // And when series come or go: annuals are put in theirs right after a scan.
  ref.watch(allSeriesProvider.select((all) => all.length));
  final api = ref.watch(apiClientProvider);
  if (!running) return null;
  try {
    return await api.getScanStatus();
  } catch (_) {
    return null;
  }
});

/// When the server last finished a scan; null while it isn't running, hasn't
/// scanned yet, or can't say.
final lastScanProvider = FutureProvider.autoDispose<DateTime?>((ref) async {
  final prefs = ref.watch(sharedPrefsProvider);
  final status = await ref.watch(macScanProvider.future);
  if (status == null) return null;
  final at = status.lastScanAt;
  // Go's zero time means not since it started.
  if (at == null || at.year < 2000) {
    final saved = prefs.getInt(_lastScanKey);
    return saved == null ? null : DateTime.fromMillisecondsSinceEpoch(saved);
  }
  await prefs.setInt(_lastScanKey, at.millisecondsSinceEpoch);
  return at.toLocal();
});
