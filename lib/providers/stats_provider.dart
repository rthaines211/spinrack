import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/local_stats.dart';
import '../services/reading_panels.dart';
import '../models/series.dart';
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
  // Komga: sessions live on the device; names and covers from the mirror.
  if (!ref.watch(isCustomSourceProvider)) {
    final sessions = await ref.watch(localSessionStoreProvider)?.all() ?? [];
    final library = await ref.watch(mirrorLibraryProvider.future);
    return computeLocalStats(sessions, _byId(library), DateTime.now());
  }
  final client = ref.watch(apiClientProvider);
  return client.fetchStatsSummary();
});

/// Every session either of look D's Stats pages draws ([panelsSince]), newest
/// first.
final recentSessionsProvider =
    FutureProvider.autoDispose<List<ReadingSession>>((ref) async {
  ref.watch(sessionsRecordedProvider);
  final since = panelsSince(DateTime.now());
  bool recent(ReadingSession s) => !s.startedAt.toLocal().isBefore(since);
  if (!ref.watch(isCustomSourceProvider)) {
    final sessions = await ref.watch(localSessionStoreProvider)?.all() ?? [];
    final library = await ref.watch(mirrorLibraryProvider.future);
    return localHistory(sessions, _byId(library), limit: sessions.length)
        .sessions
        .where(recent)
        .toList();
  }
  final client = ref.watch(apiClientProvider);
  final all = <ReadingSession>[];
  // A month is rarely past one page; the cap only stops a runaway server.
  for (var page = 1; page <= 10; page++) {
    final got = await client.fetchStatsHistory(page: page, limit: 200);
    all.addAll(got.sessions.where(recent));
    if (got.sessions.length < 200 || !recent(got.sessions.last)) break;
  }
  return all;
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
    // Start over when the source changes (the iPad keeps Stats mounted).
    ref.watch(apiClientProvider);
    ref.watch(localSessionStoreProvider);
    // Keeps the mirror library alive for local (Komga) history names.
    ref.listen(mirrorLibraryProvider, (_, _) {});
    // ponytail: _loadPage writes state, so it cannot run until build() returns.
    Future.microtask(() => _loadPage(1));
    return const StatsHistoryState();
  }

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
      if (!ref.mounted) return;
      if (gen != _generation) return;
      state = state.copyWith(
        sessions: [...state.sessions, ...result.sessions],
        total: result.total,
        currentPage: page,
        loading: false,
      );
    } catch (e) {
      if (!ref.mounted) return;
      if (gen != _generation) return;
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  void loadMore() {
    if (state.loading || state.sessions.length >= state.total) return;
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
  final int currentPage;
  final bool loading;
  final String? error;

  const StatsHistoryState({
    this.sessions = const [],
    this.total = 0,
    this.currentPage = 0,
    this.loading = false,
    this.error,
  });

  StatsHistoryState copyWith({
    List<ReadingSession>? sessions,
    int? total,
    int? currentPage,
    bool? loading,
    String? error,
  }) {
    return StatsHistoryState(
      sessions: sessions ?? this.sessions,
      total: total ?? this.total,
      currentPage: currentPage ?? this.currentPage,
      loading: loading ?? this.loading,
      error: error,
    );
  }

  bool get hasMore => sessions.length < total;
}

final statsHistoryProvider =
    NotifierProvider.autoDispose<StatsHistoryNotifier, StatsHistoryState>(
        StatsHistoryNotifier.new);
