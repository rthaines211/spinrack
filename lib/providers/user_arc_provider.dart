import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/mirror/mirror_database.dart';
import '../services/mirror/sync_engine.dart';
import '../services/sync_queue.dart';
import 'cache_providers.dart';
import 'mirror_provider.dart';

final userArcActionsProvider = Provider<UserArcActions>((ref) {
  return UserArcActions(
    db: ref.watch(mirrorDbProvider),
    outbox: ref.watch(syncQueueProvider),
    syncEngine: ref.watch(syncEngineProvider),
  );
});

/// Saves user-made arcs (source 'user') through the outbox; the next sync
/// pushes them and pulls them back into the mirror like any arc.
/// ponytail: no local mirror write, so an offline save shows up after the
/// next online sync; write arc_rows locally if that delay bothers anyone.
class UserArcActions {
  final MirrorDatabase? db;
  final SyncQueue? outbox;
  final SyncEngine? syncEngine;
  UserArcActions({this.db, required this.outbox, required this.syncEngine});

  static String newId() =>
      'u_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(0x7fffffff)}';

  Future<void> _push(Map<String, dynamic> entry) async {
    await outbox?.enqueue(entry);
    unawaited(syncEngine?.sync(force: true).catchError((_) {}));
  }

  Future<void> save(String id, String name, List<String> issueIds) async {
    // As it is here now, or as the last change that still waits left it.
    Map<String, dynamic>? base;
    for (final e in await outbox?.readAll() ?? const []) {
      final p = e['payload'];
      if (e['type'] == 'arc_upsert' && p is Map && p['id'] == id) {
        base = {'name': p['name'], 'issue_ids': p['issue_ids']};
      }
    }
    base ??= (await db?.userArcs())?.where((a) => a['id'] == id).firstOrNull;
    await _push({
      'type': 'arc_upsert',
      'payload': {'id': id, 'name': name, 'issue_ids': issueIds, 'base': ?base},
    });
  }

  Future<void> delete(String id) => _push({
        'type': 'arc_delete',
        'payload': {'id': id},
      });
}
