import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/server_url.dart';
import '../models/server_source.dart';
import '../services/app_logger.dart';
import '../services/cloud/cloud_client.dart';
import '../services/cloud/cloud_drive.dart';
import '../services/cloud/clouds.dart';
import '../services/local_session_store.dart';
import '../services/source_files.dart';
import '../services/sync_queue.dart';
import '../services/sync_queue_drainer.dart';
import 'cache_providers.dart';
import 'download_provider.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'private_reading_provider.dart';
import 'providers.dart';
import 'source_provider.dart';

/// Same type at the same address: a login-only change, which keeps the
/// source's id and everything on the device. The address is host (any case),
/// explicit non-default port and path; the scheme doesn't count, so adding
/// TLS to the same box keeps its downloads.
bool sameServer(ServerSource a, ServerSource b) {
  String key(String url) {
    final u = Uri.parse(normalizeServerUrl(url));
    return '${u.host.toLowerCase()}:${u.hasPort ? u.port : ''}${u.path}';
  }

  return a.type == b.type && key(a.address) == key(b.address);
}

typedef OutboxDrain = Future<void> Function(
    ServerSource source, SyncQueue queue);

final serverActionsProvider =
    Provider<ServerActions>((ref) => ServerActions(ref));

/// Edits, replaces, adds and signs out of servers. A replace (new type or
/// address) or a sign-out *forgets* the old source: keychain, prefs entry,
/// mirror, covers, cache (outbox included) and downloads. Callers flush the
/// outbox ([flushOutbox]) and ask the user before anything is forgotten.
class ServerActions {
  final Ref _ref;
  ServerActions(this._ref);

  /// Replays a source's outbox against that source's own server, so it works
  /// for a source that isn't active.
  @visibleForTesting
  late OutboxDrain drain = (source, queue) async {
    final docs = await _ref.read(docsDirProvider.future);
    final client = clientFor(source,
        deviceId: _ref.read(serverConfigProvider).deviceId,
        sessions:
            LocalSessionStore(p.join(docs, 'cache', source.id, 'sessions.json')));
    await SyncQueueDrainer(queue: queue, client: client).drain();
  };

  Future<SyncQueue> _queue(ServerSource s) async => SyncQueue(
      queuePath: p.join(await _ref.read(docsDirProvider.future), 'cache', s.id,
          'sync_queue.json'));

  Future<int> pendingCount(ServerSource s) async =>
      (await _queue(s)).pendingCount;

  /// Tries to send [s]'s queued changes; returns how many are still queued.
  Future<int> flushOutbox(ServerSource s) async {
    final queue = await _queue(s);
    try {
      await drain(s, queue);
    } catch (e) {
      AppLogger.instanceOrNull?.sync(
          level: LogLevel.warn,
          message: 'outbox flush failed',
          context: {'source': s.id, 'error': e.toString()});
    }
    return queue.pendingCount;
  }

  /// Saves a server that just answered a probe. [old] is the server being
  /// edited (null when adding).
  Future<void> save({ServerSource? old, required ServerSource found}) async {
    final list = _ref.read(sourceListProvider.notifier);
    if (old != null && sameServer(old, found)) {
      list.edit(old.id,
          _identity(found, id: old.id, name: old.name, isDefault: old.isDefault));
      return;
    }
    final fresh = _identity(found,
        id: generateSourceId(),
        name: found.name,
        isDefault: old?.isDefault ?? false);
    final wasActive = old != null && _ref.read(activeSourceProvider).id == old.id;
    if (old != null) _keepLocks(old, fresh);
    list.add(fresh);
    if (old == null || wasActive) {
      _ref.read(activeSourceIdProvider.notifier).select(fresh.id);
    }
    if (old != null) await _forget(old.id);
  }

  /// A server that moved keeps its locks: they must not come off by
  /// themselves. A series locked by hand keeps its lock where the server
  /// still gives it the same id.
  void _keepLocks(ServerSource from, ServerSource to) {
    if (from.type != to.type) return;
    final prefs = _ref.read(sharedPrefsProvider);
    final locks = prefs.getString(seriesLocksKey(from.id));
    if (locks != null) prefs.setString(seriesLocksKey(to.id), locks);
  }

  /// Adds the "On this device" source next to any servers and switches to
  /// it. Free: not a server, so not behind the "more than one server" gate.
  void addLocal() {
    final local = ServerSource.local(id: generateSourceId());
    _ref.read(sourceListProvider.notifier).add(local);
    _ref.read(activeSourceIdProvider.notifier).select(local.id);
  }

  /// Makes the "On this device" source the active one and returns its id:
  /// the one there is, else the blank default (onboarding; same id), else a
  /// new one next to the servers.
  String useLocal() {
    final sources = _ref.read(sourceListProvider);
    for (final s in sources) {
      if (s.type == SourceType.local) {
        _ref.read(activeSourceIdProvider.notifier).select(s.id);
        return s.id;
      }
    }
    for (final s in sources) {
      if (s.isDefault && s.baseUrl.isEmpty) {
        _ref
            .read(sourceListProvider.notifier)
            .setDefaultServer(ServerSource.local(id: s.id));
        _ref.read(activeSourceIdProvider.notifier).select(s.id);
        return s.id;
      }
    }
    addLocal();
    return _ref.read(activeSourceProvider).id;
  }

  /// The id the next cloud gets: the blank default's on a first launch, so it
  /// becomes the default source, else a new one. Asked before signing in,
  /// because the sign-in is saved under it.
  String nextCloudId() =>
      _ref
          .read(sourceListProvider)
          .where((s) => s.isDefault && s.baseUrl.isEmpty)
          .firstOrNull
          ?.id ??
      generateSourceId();

  /// Adds the cloud that [tokens] opens, with [folder] as its library, and
  /// switches to it. [id] is from [nextCloudId].
  Future<void> addCloud(
      {required String id,
      required SourceType type,
      required CloudAccount account,
      required CloudFolder folder,
      required CloudTokens tokens}) async {
    final list = _ref.read(sourceListProvider.notifier);
    final source = ServerSource.cloud(
        id: id, type: type, account: account.label, folder: folder.encode());
    Clouds.forget(id);
    await Clouds.of(source).drive.use(tokens);
    final blank = _ref.read(sourceListProvider).any((s) => s.id == id);
    blank ? list.setDefaultServer(source) : list.add(source);
    _ref.read(activeSourceIdProvider.notifier).select(id);
  }

  /// Another folder of the same cloud as the library. Progress and downloads
  /// stay: they belong to the files, not to the folder.
  Future<void> setCloudFolder(ServerSource s, CloudFolder folder) async {
    _ref
        .read(sourceListProvider.notifier)
        .edit(s.id, s.copyWith(catalogPath: folder.encode()));
    _ref.read(activeSourceIdProvider.notifier).select(s.id);
    await syncNow();
  }

  /// Signed in to [s] again, after its permission ran out.
  /// [account]: what it is called now, when that can change.
  Future<void> signedInAgain(ServerSource s, CloudTokens tokens,
      {String? account}) async {
    await Clouds.of(s).drive.use(tokens);
    if (account != null && account != s.username) {
      _ref
          .read(sourceListProvider.notifier)
          .edit(s.id, s.copyWith(username: account));
    }
    if (_ref.read(activeSourceProvider).id == s.id) unawaited(syncNow());
  }

  /// More comics were picked in [s]'s cloud, which gave [tokens]. How many are
  /// new; it becomes the active source, with them in it.
  Future<int> pickedMore(ServerSource s, CloudTokens tokens) async {
    final drive = Clouds.of(s).drive;
    await drive.use(tokens);
    _ref.read(activeSourceIdProvider.notifier).select(s.id);
    final client = _ref.read(apiClientProvider) as CloudClient;
    final had = {for (final f in await client.files()) f.id};
    final now = await drive.comics(drive.root);
    unawaited(syncNow());
    return now.where((f) => !had.contains(f.id)).length;
  }

  /// Lists the active source again. What goes wrong shows where every sync's
  /// trouble does.
  Future<void> syncNow() async {
    try {
      await _ref.read(syncEngineProvider)?.sync(force: true);
    } catch (_) {}
  }

  /// Signs out of [s] and forgets it. The last server leaves a blank default
  /// source (fresh id, no URL), so the app shows onboarding.
  Future<void> signOut(ServerSource s) async {
    final list = _ref.read(sourceListProvider.notifier);
    final active = _ref.read(activeSourceIdProvider.notifier);
    final others = _ref.read(sourceListProvider).where((x) => x.id != s.id);
    if (others.isEmpty) {
      final blank = ServerSource(
          id: generateSourceId(),
          name: 'My Server',
          type: SourceType.custom,
          baseUrl: '',
          authType: AuthType.none,
          isDefault: true);
      list.add(blank);
      active.select(blank.id);
    } else {
      if (_ref.read(activeSourceProvider).id == s.id) {
        active.select(others.first.id);
      }
      if (s.isDefault) {
        final heir = _ref.read(activeSourceProvider);
        list.edit(heir.id,
            _identity(heir, id: heir.id, name: heir.name, isDefault: true));
      }
    }
    await _forget(s.id);
  }

  /// The next active source is already selected, so nothing reopens this
  /// source's database. Its close (the mirror provider's dispose) may still be
  /// pending when the file is unlinked; on iOS the open handle keeps the
  /// inode alive until then, and the id is never reused.
  Future<void> _forget(String id) async {
    final cloud = _ref
        .read(sourceListProvider)
        .where((s) => s.id == id && s.type.isCloud)
        .firstOrNull;
    if (cloud != null) {
      // Takes the app off the account's list too, when it can be reached.
      try {
        await Clouds.of(cloud).drive.revoke().timeout(const Duration(seconds: 8));
      } catch (e) {
        debugPrint('forget $id permission: $e');
      }
      Clouds.forget(id);
    }
    _ref.read(sourceListProvider.notifier).remove(id);
    final prefs = _ref.read(sharedPrefsProvider);
    await prefs.remove(seriesLocksKey(id));
    await prefs.remove(privatePlacesKey(id));
    await prefs.remove(privateMarksKey(id));
    try {
      await _ref.read(downloadManagerProvider)?.deleteSource(id);
    } catch (e) {
      debugPrint('forget $id downloads: $e');
    }
    try {
      await deleteSourceFiles(await _ref.read(docsDirProvider.future), id);
    } catch (e) {
      debugPrint('forget $id files: $e');
    }
  }

  static ServerSource _identity(ServerSource s,
          {required String id, required String name, required bool isDefault}) =>
      ServerSource(
        id: id,
        name: name,
        type: s.type,
        baseUrl: s.baseUrl,
        authType: s.authType,
        username: s.username,
        password: s.password,
        apiKey: s.apiKey,
        catalogPath: s.catalogPath,
        allBooks: s.allBooks,
        isDefault: isDefault,
      );
}
