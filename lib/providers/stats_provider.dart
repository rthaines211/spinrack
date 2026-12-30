import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/local_stats.dart';
import '../services/reading_panels.dart';
import '../models/series.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import 'cache_providers.dart';
import '../models/reading_session.dart';
import '../models/stats_summary.dart';
import 'providers.dart';

/// Bumped when a reading session reaches the server or the device store, so
/// stats shown elsewhere (This Week, Stats) refetch. The reader records its
/// session in dispose(), after the screen beneath has already refreshed.
final sessionsRecordedProvider =
    NotifierProvider<SessionsRecordedNotifier, int>(SessionsRecordedNotifier.new);

class SessionsRecordedNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final statsSummaryProvider =
    FutureProvider.autoDispose<StatsSummary>((ref) async {
  ref.watch(sessionsRecordedProvider);
  final hidden = ref.watch(hiddenSeriesProvider).ids;
  // Komga: sessions live on the device; names and covers from the mirror.
  if (!ref.watch(isCustomSourceProvider)) {
    final sessions = await ref.watch(localSessionStoreProvider)?.all() ?? [];
    // All of it: the totals count the locked series too.
    final library = _byId(await ref.watch(wholeLibraryProvider.future));
    final all = computeLocalStats(sessions, library, DateTime.now());
    return hidden.isEmpty ? all : hideFromStats(all, hidden, library.values);
  }
  final all = await ref.watch(apiClientProvider).fetchStatsSummary();
  if (hidden.isEmpty) return all;
  final library = await ref.watch(wholeLibraryProvider.future);
  return hideFromStats(all, hidden, library.map((m) => m.series));
});

/// Every session either of look D's Stats pages draws ([panelsSince]), newest
/// first. A locked series' count, with no name.
final recentSessionsProvider =
    FutureProvider.autoDispose<List<ReadingSession>>((ref) async {
  ref.watch(sessionsRecordedProvider);
  final hidden = ref.watch(hiddenSeriesProvider).ids;
  final comics = await ref.watch(hiddenComicsProvider.future);
  List<ReadingSession> shown(List<ReadingSession> all) => hidden.isEmpty
      ? all
      : [
          for (final s in all)
            hidden.contains(s.seriesId) || comics.contains(s.comicId)
                ? withoutName(s)
                : s,
        ];
  final since = panelsSince(DateTime.now());
  bool recent(ReadingSession s) => !s.startedAt.toLocal().isBefore(since);
  if (!ref.watch(isCustomSourceProvider)) {
    final sessions = await ref.watch(localSessionStoreProvider)?.all() ?? [];
    final library = await ref.watch(mirrorLibraryProvider.future);
    return shown(
        localHistory(sessions, _byId(library), limit: sessions.length)
            .sessions
            .where(recent)
            .toList());
  }
  final client = ref.watch(apiClientProvider);
  final all = <ReadingSession>[];
  // A month is rarely past one page; the cap only stops a runaway server.
  for (var page = 1; page <= 10; page++) {
    final got = await client.fetchStatsHistory(page: page, limit: 200);
    all.addAll(got.sessions.where(recent));
    if (got.sessions.length < 200 || !recent(got.sessions.last)) break;
  }
  return shown(all);
});

/// The issues behind some sessions, by id. The key is the ids, sorted and
/// joined with newlines, so equal sets share an answer.
final sessionIssuesProvider = FutureProvider.autoDispose
    .family<Map<String, SeriesIssue>, String>((ref, ids) => ids.isEmpty
        ? Future.value(const {})
        : ref.watch(mirrorDbProvider).issuesByIds(ids.split('\n').toSet()));

String sessionIssuesKey(Iterable<ReadingSession> sessions) =>
    ({for (final s in sessions) s.comicId}.toList()..sort()).join('\n');

Map<String, Series> _byId(List<MirrorSeries> library) =>
    {for (final m in library) m.series.id: m.series};

class StatsHistoryNotifier extends Notifier<StatsHistoryState> {
  @override
  StatsHistoryState build() {
    // A load for what was locked before must not land on this one.
    _generation++;
    // Start over when the source changes (the iPad keeps Stats mounted).
    ref.watch(apiClientProvider);
    ref.watch(localSessionStoreProvider);
    _hidden = ref.watch(hiddenSeriesProvider).ids;
    ref.listen(hiddenComicsProvider, (_, _) {});
    // Keeps the mirror library alive for local (Komga) history names.
    ref.listen(mirrorLibraryProvider, (_, _) {});
    // ponytail: _loadPage writes state, so it cannot run until build() returns.
    Future.microtask(() => _loadPage(1));
    return const StatsHistoryState();
  }

  /// The locked series, whose rows are left out.
  Set<String> _hidden = const {};

  /// Bumped by [refresh]; a load started before it drops its result.
  int _generation = 0;

  Future<void> _loadPage(int page) async {
    final gen = _generation;
    state = state.copyWith(loading: true);
    try {
      final result = ref.read(isCustomSourceProvider)
          ? await ref.read(apiClientProvider).fetchStatsHistory(page: page, limit: 20)
          : localHistory(
              await ref.read(localSessionStoreProvider)?.all() ?? [],
              _byId(await ref.read(mirrorLibraryProvider.future)),
              page: page,
              limit: 20);
      final comics = await ref.read(hiddenComicsProvider.future);
      if (!ref.mounted) return;
      if (gen != _generation) return;
      state = state.copyWith(
        sessions: [
          ...state.sessions,
          for (final s in result.sessions)
            if (!_hidden.contains(s.seriesId) && !comics.contains(s.comicId))
              s,
        ],
        loaded: (state.loaded ?? 0) + result.sessions.length,
        total: result.total,
        currentPage: page,
        loading: false,
      );
      // A page of nothing but locked series shows nothing: go on.
      if (state.sessions.isEmpty && result.sessions.isNotEmpty) loadMore();
    } catch (e) {
      if (!ref.mounted) return;
      if (gen != _generation) return;
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  void loadMore() {
    if (state.loading || !state.hasMore) return;
    _loadPage(state.currentPage + 1);
  }

  Future<void> refresh() async {
    _generation++;
    state = const StatsHistoryState();
    await _loadPage(1);
  }
}

class StatsHistoryState {
  final List<ReadingSession> sessions;
  final int total;

  /// How many of [total] have come in, when some were left out of [sessions].
  final int? loaded;
  final int currentPage;
  final bool loading;
  final String? error;

  const StatsHistoryState({
    this.sessions = const [],
    this.total = 0,
    this.loaded,
    this.currentPage = 0,
    this.loading = false,
    this.error,
  });

  StatsHistoryState copyWith({
    List<ReadingSession>? sessions,
    int? total,
    int? loaded,
    int? currentPage,
    bool? loading,
    String? error,
  }) {
    return StatsHistoryState(
      sessions: sessions ?? this.sessions,
      total: total ?? this.total,
      loaded: loaded ?? this.loaded,
      currentPage: currentPage ?? this.currentPage,
      loading: loading ?? this.loading,
      error: error,
    );
  }

  bool get hasMore => (loaded ?? sessions.length) < total;
}

final statsHistoryProvider =
    NotifierProvider.autoDispose<StatsHistoryNotifier, StatsHistoryState>(
        StatsHistoryNotifier.new);
