import 'dart:async';
import 'dart:convert';

import '../../models/sync_response.dart';
import '../api_client.dart';
import '../sync_queue.dart';
import '../sync_queue_drainer.dart';
import 'mirror_database.dart';
import 'sync_progress.dart';

/// Push-then-pull sync: flush the outbox queue so the server has our writes,
/// then pull the delta and apply it. Progress entries still queued after the
/// flush are protected from being overwritten by the pull.
///
/// Errors propagate to the caller; retry rides the existing connectivity
/// poll / lifecycle triggers, so no internal backoff timer is needed.
class SyncEngine {
  final MirrorDatabase db;
  final ApiClient client;
  final SyncQueue queue;

  /// Komga has no delta endpoint, so every pull re-reads the whole library:
  /// within this long of the last pull, only explicit (`force`) syncs pull;
  /// the rest just push the outbox.
  final Duration minPullInterval;

  Future<void>? _inFlight;
  bool _followUpRequested = false;
  bool _forceFollowUp = false;
  DateTime? _lastPull;

  /// Progress for the sync UI; reporting only, never changes the sync.
  final SyncProgressUpdate? onProgress;

  /// Told which LCS answered, at every pull.
  final void Function(String serverId)? onServerId;

  /// Told of renamed comics and series before the mirror shows them, to move
  /// what else is kept by their ids (downloads, locks).
  final Future<void> Function(
      Map<String, String> comics, Map<String, String> series)? onMoved;

  /// Comics read privately: their bookmarks stay on this device.
  final Set<String> Function() privateComics;

  SyncEngine({
    required this.db,
    required this.client,
    required this.queue,
    this.minPullInterval = Duration.zero,
    this.onProgress,
    this.onServerId,
    this.onMoved,
    this.privateComics = _none,
  });

  static Set<String> _none() => const {};

  void _report(SyncProgress Function(SyncProgress) f) => onProgress?.call(f);

  /// Public for tests only.
  Future<void>? get inFlightForTesting => _inFlight;

  /// [force]: a refresh the user asked for; always pulls.
  Future<void> sync({bool force = false}) {
    if (_inFlight != null) {
      // A sync that's already past its pull can't see writes made after it
      // started; remember to run once more so callers' mutations land.
      _followUpRequested = true;
      _forceFollowUp |= force;
      return _inFlight!;
    }
    _inFlight = _sync(force).whenComplete(() {
      _inFlight = null;
      if (_followUpRequested) {
        final force = _forceFollowUp;
        _followUpRequested = _forceFollowUp = false;
        unawaited(sync(force: force).catchError((_) {}));
      }
    });
    return _inFlight!;
  }

  Future<void> _sync(bool force) async {
    _report((_) => SyncProgress.start());
    try {
      await _pushThenPull(force);
      _report((p) => p.next(stage: SyncStage.done));
    } catch (e) {
      _report((p) => p.next(stage: SyncStage.failed, error: e));
      rethrow;
    }
  }

  Future<void> _pushThenPull(bool force) async {
    await SyncQueueDrainer(queue: queue, client: client).drain();
    final last = _lastPull;
    if (!force &&
        last != null &&
        // abs: after the clock is set back, the last pull is in the future.
        DateTime.now().difference(last).abs() < minPullInterval) {
      return;
    }

    final pending = <String>{};
    final pendingQueues = <String>{};
    final pendingSeries = <String>{};
    final pendingBookmarks = <String>{};
    for (final entry in await queue.readAll()) {
      final payload = entry['payload'] as Map<String, dynamic>?;
      switch (entry['type']) {
        case 'progress':
          final comicId = payload?['comic_id'] as String?;
          if (comicId != null) pending.add(comicId);
        case 'bookmark':
          final comicId = payload?['comic_id'] as String?;
          if (comicId != null) pendingBookmarks.add(comicId);
        case 'queue_upsert':
          final id = payload?['id'] as String?;
          if (id != null) pendingQueues.add(id);
        case 'comic_metadata':
          // Protect the issue payload from being overwritten by a pull while
          // the PATCH is still pending in the outbox.
          final comicId = payload?['comic_id'] as String?;
          if (comicId != null) pending.add(comicId);
        case 'series_metadata':
          // Protect the series payload from being overwritten by a pull while
          // the PATCH is still pending in the outbox.
          final seriesId = payload?['series_id'] as String?;
          if (seriesId != null) pendingSeries.add(seriesId);
      }
    }

    var since =
        int.tryParse(await db.getSyncState('last_server_time') ?? '') ?? 0;
    _report((p) => p.next(stage: SyncStage.fetching, initial: since == 0));
    final lists = await db.getSyncState(MirrorDatabase.listsKey);
    client.listsDigest = lists == null
        ? ''
        : (jsonDecode(lists) as Map<String, dynamic>)['digest'] as String? ?? '';
    Future<SyncResponse> fetch() => client.fetchSync(
        since: since,
        onSeries: (done, total) =>
            _report((p) => p.next(seriesDone: done, seriesTotal: total)));
    var resp = await fetch();
    if (resp.wentBack) {
      // Nothing is noted before all of it has arrived: if this fails halfway,
      // the next sync hears the same and sends it again.
      await _sendWhatIsHere();
      since = 0;
      resp = await fetch();
    } else if (resp.bookmarks != null &&
        await db.getSyncState(_bookmarksShared) == null) {
      // The first LCS that shares bookmarks: the ones here go there, and all of
      // its own come back.
      await _sendBookmarks();
      since = 0;
      resp = await fetch();
    }
    if (resp.serverId case final id?) onServerId?.call(id);
    _report((p) => p.next(
        stage: SyncStage.applying,
        seriesTotal: p.seriesTotal ?? resp.series.length));
    final (comics, series) = await _newMoves(resp, since);
    if (comics.isNotEmpty || series.isNotEmpty) {
      await onMoved?.call(comics, series);
    }
    Set<String> now(Set<String> ids, Map<String, String> moved) =>
        {for (final id in ids) moved[id] ?? id};
    await db.applySync(resp,
        protectedComicIds: now(pending, comics),
        protectedQueueIds: pendingQueues,
        protectedSeriesIds: now(pendingSeries, series),
        protectedBookmarks: resp.bookmarks == null
            ? const {}
            : now({...pendingBookmarks, ...privateComics()}, comics),
        movedComics: comics,
        movedSeries: series);
    await db.setSyncState(_movedSeen,
        jsonEncode([resp.movedComics, resp.movedSeries]));
    if (resp.bookmarks != null) await db.setSyncState(_bookmarksShared, '1');
    await db.setSyncState('last_server_time', resp.serverTime.toString());
    _lastPull = DateTime.now();
    _report((p) => p.next(seriesDone: p.seriesTotal));

    await _healMissingSeries(resp.seriesIds);
  }

  static const _bookmarksShared = 'bookmarks_shared';
  static const _movedSeen = 'moved_seen';

  /// The renames in [resp] that are news. A sync overlaps the one before, and
  /// two comics that swapped names would swap back. After a full pull an old id
  /// that a comic has is that comic's.
  Future<(Map<String, String>, Map<String, String>)> _newMoves(
      SyncResponse resp, int since) async {
    if (resp.movedComics.isEmpty && resp.movedSeries.isEmpty) {
      return (const <String, String>{}, const <String, String>{});
    }
    final seen = await db.getSyncState(_movedSeen);
    final [comicsSeen as Map, seriesSeen as Map] =
        seen == null ? [const {}, const {}] : jsonDecode(seen) as List;
    final live = <String>{
      if (since == 0) ...resp.seriesIds,
      if (since == 0)
        for (final s in resp.series)
          for (final i in s['issues'] as List? ?? const [])
            (i as Map)['id'] as String,
    };
    Map<String, String> news(Map<String, String> all, Map<Object?, Object?> seen) => {
          for (final e in all.entries)
            if (seen[e.key] != e.value && !live.contains(e.key)) e.key: e.value,
        };
    return (news(resp.movedComics, comicsSeen), news(resp.movedSeries, seriesSeen));
  }

  Future<void> _sendBookmarks() async {
    final private = privateComics();
    final all = [
      for (final b in await db.allBookmarks())
        if (!private.contains(b['comic_id'])) b,
    ];
    if (all.isNotEmpty) await client.changeBookmarks(all);
  }

  /// The library on the server is an older copy than this device's: it gets the
  /// places, bookmarks, queues and reading orders from here. The later one of
  /// each place and bookmark counts, and lists are merged there.
  Future<void> _sendWhatIsHere() async {
    final places = await db.allPlaces();
    if (places.isNotEmpty) await client.batchUpdateProgress(places);
    await _sendBookmarks();
    Future<void> unlessDeleted(Future<void> Function() send) async {
      try {
        await send();
      } on ApiException catch (e) {
        if (e.statusCode != 410) rethrow;
      }
    }

    for (final q in await db.watchQueues().first) {
      await unlessDeleted(() => client.putQueue(q));
    }
    for (final a in await db.userArcs()) {
      await unlessDeleted(() => client.putUserArc(a['id'] as String,
          a['name'] as String, (a['issue_ids'] as List).cast<String>()));
    }
  }

  /// Delta sync only inserts the *changed* set, but the keep-list
  /// (`series_ids`) may reference series whose `updated_at` predates our
  /// watermark and which are absent from the mirror (e.g. added while a sync
  /// was failing). Such a series is never pruned (it's in the keep-list) yet
  /// never inserted, so it stays invisible to mirror-backed views and its
  /// detail page fails with "not in local mirror". Backfill any keep-list ids
  /// missing locally by fetching each and inserting it.
  Future<void> _healMissingSeries(List<String> keepIds) async {
    if (keepIds.isEmpty) return;
    final localIds = await db.allSeriesIds();
    final missing = keepIds.toSet().difference(localIds);
    if (missing.isEmpty) return;

    final healed = <Map<String, dynamic>>[];
    for (final id in missing) {
      try {
        healed.add(await client.fetchSeriesRaw(id));
      } catch (_) {
        // One unreachable/removed id must not abort the batch; a later sync
        // retries the rest.
      }
    }
    await db.healMissingSeries(healed);
  }
}
