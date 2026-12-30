import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';
import '../models/library_filter.dart';
import '../models/reading_progress.dart';
import '../models/series.dart';
import '../models/stats_summary.dart';
import '../services/cloud/cloud_client.dart' show CloudClient;
import '../services/mirror/library_view.dart';
import '../services/mirror/mirror_database.dart';
import 'annuals_provider.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'providers.dart';
import 'stats_provider.dart';

class ReadTabData {
  final List<ReadingProgress> continueReading;
  final List<Series> recentSeries;
  final StatsSummary? stats;

  const ReadTabData({
    required this.continueReading,
    required this.recentSeries,
    this.stats,
  });

  /// Offline, only what can open: comics on the device, and series with at
  /// least one.
  ReadTabData onDevice(
          ({Set<String> comicIds, Map<String, int> perSeries}) on) => ReadTabData(
        continueReading: continueReading
            .where((p) => on.comicIds.contains(p.comicId))
            .toList(),
        recentSeries: recentSeries
            .where((s) => on.perSeries.containsKey(s.id))
            .toList(),
        stats: stats,
      );

  ReadingProgress? get heroProgress =>
      continueReading.isNotEmpty ? continueReading.first : null;

  List<ReadingProgress> get upNext =>
      continueReading.length > 1 ? continueReading.sublist(1) : [];

  List<Series> get justAdded => recentSeries
      .where((s) => s.isUnread && s.isRecentlyAdded)
      .take(8)
      .toList();
}

final readTabProvider = StreamProvider.autoDispose<ReadTabData>((ref) {
  final db = ref.watch(mirrorDbProvider);
  final client = ref.watch(apiClientProvider);
  final hidden = ref.watch(hiddenSeriesProvider);

  // Stats stay network-only (out of mirror scope): emit null immediately so
  // the shelves render from the mirror, then patch stats in when they load.
  // Refetched after each recorded session, keeping the last figure (also on
  // a failed refetch) so This Week doesn't blank out meanwhile.
  final recorded = PublishSubject<void>();
  ref.listen(sessionsRecordedProvider, (_, _) => recorded.add(null));
  ref.onDispose(recorded.close);
  StatsSummary? last;
  final stats$ = recorded
      .startWith(null)
      .asyncMap((_) => client
          .fetchStatsSummary()
          .then<StatsSummary?>((s) => last = s)
          .catchError((_) => last))
      .startWith(null);

  return Rx.combineLatest3(
    db.watchReadingList(listedOnly: client is CloudClient).map((all) =>
        hidden.isEmpty
            ? all
            : all.where((p) => !hidden.ids.contains(p.seriesId)).toList()),
    db
        .watchLibrary(countAnnuals: ref.watch(countAnnualsProvider))
        .map(hidden.leaveOut),
    stats$,
    (List<ReadingProgress> reading, List<MirrorSeries> lib,
            StatsSummary? stats) =>
        (reading: reading, lib: lib, stats: stats),
  )
      .asyncMap((d) async {
        // Very first launch: the mirror is empty because the initial sync
        // hasn't completed. Suppress the emission so the tab stays in its
        // loading state instead of flashing "No comics in progress".
        if (d.reading.isEmpty &&
            d.lib.isEmpty &&
            await db.getSyncState('last_server_time') == null) {
          return null;
        }
        return ReadTabData(
          continueReading: d.reading,
          recentSeries: applyLibraryFilter(
              d.lib, const LibraryFilter(sort: 'recent', order: 'desc')),
          stats: d.stats,
        );
      })
      .where((r) => r != null)
      .cast<ReadTabData>();
});
