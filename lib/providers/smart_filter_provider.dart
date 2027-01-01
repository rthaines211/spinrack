import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/platform.dart';
import '../models/series.dart';
import '../models/smart_filter.dart';
import '../services/library_search.dart';
import '../services/mirror/library_view.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import '../services/mirror/sync_progress.dart' show SyncStage;
import 'app_breadcrumbs.dart';
import 'library_provider.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'mac_server_provider.dart';
import 'providers.dart';
import 'series_reading_provider.dart';
import 'saved_lists.dart';

final smartFilterListProvider =
    FutureProvider.autoDispose<List<SmartFilter>>((ref) async {
  // Smart filters live on a Gutter server; Komga and Kavita have none.
  if (!ref.watch(isCustomSourceProvider)) return const [];
  final client = ref.watch(apiClientProvider);
  return fetchOrSaved(ref,
      key: savedSmartListsKey,
      fetch: client.fetchSmartFilters,
      fromJson: SmartFilter.fromJson,
      toJson: (f) => f.toJson());
});

final smartFilterSeriesProvider =
    FutureProvider.autoDispose.family<List<Series>, int>((ref, filterId) async {
  final hidden = ref.watch(hiddenSeriesProvider);
  final client = ref.watch(apiClientProvider);
  if (isMac) {
    _followReading(ref);
    ref.watch(macServerUpProvider); // started: ask again
  }
  final found = await client.fetchSmartFilterSeries(filterId);
  return hidden.isEmpty
      ? found
      : found.where((s) => !hidden.covers(s)).toList();
});

/// Asks the server for the list again after something was read, marked or
/// synced; what it shows stays until the answer is here. Page turns wait for
/// the reader to close: nobody sees the list behind it.
void _followReading(Ref ref) {
  Timer? timer;
  void soon() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 300), () {
      // The reader closing comes back here.
      if (ref.read(appBreadcrumbsProvider).comicId == null) {
        ref.invalidateSelf();
      }
    });
  }

  ref.onDispose(() => timer?.cancel());
  ref.listen(progressSavedProvider, (_, _) => soon());
  ref.listen(appBreadcrumbsProvider.select((b) => b.comicId), (was, now) {
    if (was != null && now == null) soon();
  });
  ref.listen(syncProgressProvider.select((p) => p.stage == SyncStage.done),
      (_, done) {
    if (done) soon();
  });
}

/// A smart list as the Library shows it. On the Mac its Sort, Filter and
/// Search work in the list too; reading status is the list's own business.
final shownSmartFilterProvider =
    Provider.autoDispose.family<AsyncValue<List<Series>>, int>((ref, id) {
  final found = ref.watch(smartFilterSeriesProvider(id));
  final list = found.value;
  // With a list, one that couldn't be asked for again keeps showing.
  if (!isMac || list == null) return found;
  final filter = ref.watch(libraryFilterProvider).copyWith(status: 'all');
  // The app's own copy of each series knows more than the answer does: when it
  // was added and last read, and the details from its match.
  final known = {
    for (final m in ref.watch(mirrorLibraryProvider).value ??
        const <MirrorSeries>[])
      m.series.id: m,
  };
  final here = ref.watch(librarySearchProvider);
  // The server can list a series before a sync brings it here: those are
  // looked for by what the answer says.
  final others = here == null
      ? null
      : LibrarySearch([
          for (final s in list)
            if (!known.containsKey(s.id)) s,
        ], null)
          .find(filter.query);
  return AsyncData(applyLibraryFilter(
      [for (final s in list) known[s.id] ?? MirrorSeries(series: s)], filter,
      stars: ref.watch(seriesStarsProvider),
      found: here == null || others == null
          ? null
          : (id) => here.has(id) || others.has(id)));
});

class SmartFilterNotifier extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncValue.data(null);

  Future<int> create(SmartFilter filter) async {
    final client = ref.read(apiClientProvider);
    final id = await client.createSmartFilter(filter);
    ref.invalidate(smartFilterListProvider);
    return id;
  }

  Future<void> update(int id, SmartFilter filter) async {
    final client = ref.read(apiClientProvider);
    await client.updateSmartFilter(id, filter);
    ref.invalidate(smartFilterListProvider);
    if (isMac) ref.invalidate(smartFilterSeriesProvider(id)); // new rules
  }

  /// Gives what [restore] takes to undo it, or null when it can't be undone.
  Future<Map<String, dynamic>?> delete(int id) async {
    final client = ref.read(apiClientProvider);
    final deleted = await client.deleteSmartFilter(id);
    ref.invalidate(smartFilterListProvider);
    return deleted;
  }

  Future<void> restore(Map<String, dynamic> deleted) async {
    await ref.read(apiClientProvider).restoreSmartFilter(deleted);
    ref.invalidate(smartFilterListProvider);
  }
}

final smartFilterNotifierProvider =
    NotifierProvider<SmartFilterNotifier, AsyncValue<void>>(
        SmartFilterNotifier.new);
