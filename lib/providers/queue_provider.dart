import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reading_queue.dart';
import '../services/mirror/mirror_database.dart';
import '../services/mirror/sync_engine.dart';
import '../services/series_locks.dart';
import '../services/sync_queue.dart';
import 'cache_providers.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';

/// Live stream of all queues from the mirror (ordered, offline-capable),
/// without the locked series in them.
final queuesProvider = StreamProvider<List<ReadingQueue>>((ref) {
  final hidden = ref.watch(hiddenSeriesProvider).ids;
  return ref.watch(mirrorDbProvider).watchQueues().map((all) => hidden.isEmpty
      ? all
      : [
          for (final q in all)
            q.copyWith(seriesIds: [
              for (final id in q.seriesIds)
                if (!hidden.contains(id)) id,
            ]),
        ]);
});

/// The queues now, for a menu: with nothing on screen listing them,
/// [queuesProvider] has none yet when it's only read. Empty when they can't be
/// read.
Future<List<ReadingQueue>> queuesNow(ProviderContainer container) async {
  final listing = container.listen(queuesProvider, (_, _) {});
  try {
    return await container
        .read(queuesProvider.future)
        .timeout(const Duration(milliseconds: 500));
  } catch (_) {
    return const [];
  } finally {
    listing.close();
  }
}

final queueActionsProvider = Provider<QueueActions>((ref) {
  return QueueActions(
    db: ref.watch(mirrorDbProvider),
    outbox: ref.watch(syncQueueProvider),
    syncEngine: ref.watch(syncEngineProvider),
    hidden: () => ref.read(hiddenSeriesProvider).ids,
  );
});

/// Local-first queue mutations: write the mirror, enqueue a snapshot to the
/// outbox, then nudge a sync to push it. Mirrors the progress-write pattern.
class QueueActions {
  final MirrorDatabase db;
  final SyncQueue? outbox;
  final SyncEngine? syncEngine;

  /// The locked series now: a queue the UI hands back lacks them.
  final Set<String> Function() hidden;

  QueueActions({
    required this.db,
    required this.outbox,
    required this.syncEngine,
    this.hidden = _none,
  });

  static Set<String> _none() => const {};

  static String newId() =>
      'q_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(0x7fffffff)}';

  Future<void> _commit(ReadingQueue q) async {
    final locked = hidden();
    if (locked.isNotEmpty) {
      final saved =
          (await db.watchQueues().first).where((x) => x.id == q.id).firstOrNull;
      q = q.copyWith(
          seriesIds: withHidden(
              q.seriesIds, saved?.seriesIds ?? const [], locked.contains));
    }
    await db.upsertQueueLocal(q);
    await outbox?.enqueue({'type': 'queue_upsert', 'payload': q.toSyncJson()});
    unawaited(syncEngine?.sync().catchError((_) {}));
  }

  Future<ReadingQueue> create(String name,
      {List<String> seriesIds = const []}) async {
    final existing = await db.watchQueues().first;
    final nextPos = existing.isEmpty
        ? 0
        : existing.map((q) => q.position).reduce(max) + 1;
    final now = DateTime.now();
    final q = ReadingQueue(
      id: newId(),
      name: name,
      position: nextPos,
      seriesIds: seriesIds,
      createdAt: now,
      updatedAt: now,
    );
    await _commit(q);
    return q;
  }

  Future<void> rename(ReadingQueue q, String name) =>
      _commit(q.copyWith(name: name, updatedAt: DateTime.now()));

  /// Saves the order of the queues themselves: [order] is all of them.
  Future<void> place(List<ReadingQueue> order) async {
    for (final (i, q) in order.indexed) {
      if (q.position != i) {
        await _commit(q.copyWith(position: i, updatedAt: DateTime.now()));
      }
    }
  }

  /// Brings a deleted queue back as it was.
  Future<void> restore(ReadingQueue q) =>
      _commit(q.copyWith(updatedAt: DateTime.now()));

  Future<void> delete(ReadingQueue q) async {
    await db.deleteQueueLocal(q.id);
    await outbox?.enqueue({
      'type': 'queue_delete',
      'payload': {'id': q.id},
    });
    unawaited(syncEngine?.sync().catchError((_) {}));
  }

  Future<void> addSeries(ReadingQueue q, String seriesId) =>
      addAll(q, [seriesId]);

  Future<void> addAll(ReadingQueue q, List<String> seriesIds) {
    final more = [
      for (final id in seriesIds)
        if (!q.seriesIds.contains(id)) id,
    ];
    if (more.isEmpty) return Future.value();
    return _commit(
      q.copyWith(
        seriesIds: [...q.seriesIds, ...more],
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> removeSeries(ReadingQueue q, String seriesId) =>
      removeAll(q, [seriesId]);

  Future<void> removeAll(ReadingQueue q, List<String> seriesIds) => _commit(
    q.copyWith(
      seriesIds: q.seriesIds.where((s) => !seriesIds.contains(s)).toList(),
      updatedAt: DateTime.now(),
    ),
  );

  Future<void> reorder(ReadingQueue q, List<String> newOrder) =>
      _commit(q.copyWith(seriesIds: newOrder, updatedAt: DateTime.now()));
}
