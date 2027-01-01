import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../models/review_item.dart';
import '../services/api_client.dart';
import 'library_provider.dart';
import 'lock_provider.dart';
import 'mac_server_provider.dart';
import 'navigation_provider.dart';
import 'providers.dart';

class ReviewQueueState {
  final List<ReviewItem> items;
  final int cursor;
  final bool busy;

  /// Series not looked up yet, and 'key' when ComicVine refuses the API key.
  final int waiting;
  final String? problem;

  /// Series a person said have no match, and how far a run through the data
  /// file was.
  final int setAside;
  final MatchingNow? matching;

  const ReviewQueueState({
    this.items = const [],
    this.cursor = 0,
    this.busy = false,
    this.waiting = 0,
    this.problem,
    this.setAside = 0,
    this.matching,
  });

  ReviewItem? get current => items.isEmpty ? null : items[cursor];

  ReviewQueueState copyWith({
    List<ReviewItem>? items,
    int? cursor,
    bool? busy,
  }) => ReviewQueueState(
    items: items ?? this.items,
    cursor: cursor ?? this.cursor,
    busy: busy ?? this.busy,
    waiting: waiting,
    problem: problem,
    setAside: setAside,
    matching: matching,
  );
}

class ReviewQueueNotifier extends AsyncNotifier<ReviewQueueState> {
  @override
  Future<ReviewQueueState> build() async {
    ref.watch(hiddenSeriesProvider);
    ref.onDispose(() => _later?.cancel());
    final r = await ref.watch(apiClientProvider).fetchReviewQueue();
    _lookAgain(r.waiting);
    return ReviewQueueState(
        items: _shown(r.items),
        waiting: r.waiting,
        problem: r.problem,
        setAside: r.setAside,
        matching: r.matching);
  }

  Timer? _later;

  /// LCS is still looking series up: see in a minute what else needs a person.
  void _lookAgain(int waiting) {
    _later?.cancel();
    if (!isMac || waiting == 0) return;
    _later = Timer(const Duration(minutes: 1), () async {
      try {
        await reload();
      } catch (_) {
        // The server stopped; its return builds this again.
      }
    });
  }

  /// Not the locked series.
  List<ReviewItem> _shown(List<ReviewItem> items) {
    final hidden = ref.read(hiddenSeriesProvider).ids;
    return hidden.isEmpty
        ? items
        : items.where((i) => !hidden.contains(i.seriesId)).toList();
  }

  /// Refetch the queue. No-op while an action is in flight (it would reset
  /// busy and the action's own result handling would act on a stale queue).
  Future<void> reload() async {
    if (state.value?.busy == true) return;
    await _load();
  }

  Future<void> _load() async {
    final r = await ref.read(apiClientProvider).fetchReviewQueue();
    if (!ref.mounted) return;
    _lookAgain(r.waiting);
    final items = _shown(r.items);
    final cursor = state.value?.cursor ?? 0;
    state = AsyncData(
      ReviewQueueState(
        items: items,
        cursor: items.isEmpty ? 0 : cursor.clamp(0, items.length - 1),
        waiting: r.waiting,
        problem: r.problem,
        setAside: r.setAside,
        matching: r.matching,
      ),
    );
  }

  Future<void> confirm() => _act((api, id) => api.confirmReview(id));
  Future<void> pin(VolumeHit hit) =>
      _act((api, id) => api.pinReviewVolume(id, hit));
  Future<void> dontMatch() => _act((api, id) => api.dontMatchReview(id));

  void skip() {
    final s = state.value;
    if (s == null || s.items.isEmpty || s.busy) return;
    state = AsyncData(s.copyWith(cursor: (s.cursor + 1) % s.items.length));
  }

  Future<void> _act(
    Future<void> Function(ApiClient api, String id) call,
  ) async {
    final s = state.value;
    final cur = s?.current;
    if (s == null || cur == null || s.busy) return;
    state = AsyncData(s.copyWith(busy: true));
    try {
      await call(ref.read(apiClientProvider), cur.seriesId);
      if (!ref.mounted) return;
      // Remove by id from the *current* state, not the pre-await snapshot.
      final latest = state.value ?? s;
      final items = latest.items.where((i) => i.seriesId != cur.seriesId).toList();
      state = AsyncData(
        ReviewQueueState(
          items: items,
          cursor: items.isEmpty ? 0 : latest.cursor.clamp(0, items.length - 1),
          waiting: latest.waiting,
          problem: latest.problem,
          setAside: latest.setAside,
          matching: latest.matching,
        ),
      );
    } catch (_) {
      if (ref.mounted) {
        try {
          await _load();
        } catch (_) {
          if (ref.mounted) state = AsyncData(s.copyWith(busy: false));
        }
      }
      rethrow;
    }
  }
}

final reviewQueueProvider =
    AsyncNotifierProvider<ReviewQueueNotifier, ReviewQueueState>(
      ReviewQueueNotifier.new,
      // Surface load errors (Retry button) instead of silent auto-retry.
      retry: (_, _) => null,
    );

/// The series LCS matched by itself, for the Inbox's second list. Not the
/// locked ones.
final matchedByItselfProvider = FutureProvider.autoDispose<List<MatchedItem>>(
    (ref) async {
      final hidden = ref.watch(hiddenSeriesProvider).ids;
      return [
        for (final i in await ref.watch(apiClientProvider).fetchMatched())
          if (!hidden.contains(i.seriesId)) i,
      ];
    },
    retry: (_, _) => null);

/// How far the run through the data file is, asked every two seconds while the
/// Inbox is in front and one goes on. The queue is read again when it ends.
final matchingNowProvider = StreamProvider.autoDispose<MatchingNow?>((ref) {
  final going = ref.watch(
      reviewQueueProvider.select((q) => q.value?.matching != null));
  final seen = ref.watch(navigationProvider
      .select((d) => d == NavDestination.review));
  if (!going || !seen) return Stream.value(null);
  final api = ref.watch(apiClientProvider);
  final out = StreamController<MatchingNow?>();
  Timer? next;
  Future<void> ask() async {
    try {
      final now = await api.fetchMatching();
      if (out.isClosed) return;
      out.add(now);
      if (now == null) {
        ref.read(reviewQueueProvider.notifier).reload().ignore();
        return;
      }
    } catch (_) {
      // The server stopped or restarts: ask again.
    }
    if (!out.isClosed) next = Timer(const Duration(seconds: 2), ask);
  }

  out.add(ref.read(reviewQueueProvider).value?.matching);
  next = Timer(const Duration(seconds: 2), ask);
  ref.onDispose(() {
    next?.cancel();
    out.close();
  });
  return out.stream;
}, retry: (_, _) => null);

/// The series a person said have no match. Asked again after each change.
final setAsideProvider = FutureProvider.autoDispose<List<SetAsideItem>>(
    (ref) => ref.watch(apiClientProvider).fetchSetAside(),
    retry: (_, _) => null);

/// The last changes to matches and details.
final changesProvider = FutureProvider.autoDispose<List<LibraryChange>>(
    (ref) => ref.watch(apiClientProvider).fetchChanges(),
    retry: (_, _) => null);

/// Where a series' details come from. Null while the Mac's server is down, and
/// from one that doesn't say.
final detailSourcesProvider = FutureProvider.autoDispose
    .family<DetailSources?, String>((ref, seriesId) async {
  if (!isMac ||
      !ref.watch(macServerProvider.select((s) => s?.isUp ?? false))) {
    return null;
  }
  // Another match or another comic can change them.
  ref.watch(seriesDetailProvider(seriesId).select((d) => (
        d.value?.enrichmentStatus,
        d.value?.issueCount,
        d.value?.description,
        d.value?.issues.map((i) => i.number).join(' '),
      )));
  try {
    return await ref.watch(apiClientProvider).fetchDetailSources(seriesId);
  } catch (_) {
    return null;
  }
}, retry: (_, _) => null);

/// There is a matching data file, which ends on the day it was made, and a key
/// for ComicVine, which has what came after.
final macBothProvider = Provider<bool>((ref) =>
    ref.watch(macServerProvider.select((s) => s?.matchingData != null)) &&
    (ref.watch(macHasKeyProvider).value ?? false));

/// 0 without fetching where Review is hidden ([hiddenDestinationsProvider]).
final reviewCountProvider = Provider<int>(
  (ref) => ref.watch(hiddenDestinationsProvider).contains(NavDestination.review)
      ? 0
      : ref.watch(reviewQueueProvider).value?.items.length ?? 0,
);
