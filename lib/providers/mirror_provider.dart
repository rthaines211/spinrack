import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/source_urls.dart';
import '../models/server_source.dart';
import '../services/source_auth_client.dart';
import 'package:path/path.dart' as p;

import '../services/lcs_identity.dart';
import '../services/mirror/cover_syncer.dart';
import '../services/mirror/mirror_database.dart';
import '../services/mirror/sync_engine.dart';
import '../services/mirror/sync_progress.dart';
import 'annuals_provider.dart';
import 'mac_server_provider.dart';
import 'cache_providers.dart';
import 'download_provider.dart' show downloadManagerProvider;
import 'lock_provider.dart';
import 'private_reading_provider.dart';
import 'providers.dart';
import 'series_direction_provider.dart';
import 'source_provider.dart';

/// One mirror database per server source. Kept alive for the app's lifetime
/// (switching sources swaps the database file).
final mirrorDbProvider = Provider<MirrorDatabase>((ref) {
  // Only the id names the file. Watching the whole source reopened the
  // database on every address or login edit and failed any sync in flight
  // ("Channel was closed before receiving a response").
  final id = ref.watch(activeSourceProvider.select((s) => s.id));
  final db = MirrorDatabase.open(id);
  ref.onDispose(db.close);
  return db;
});

/// Permanent cover storage for the active source.
final coversDirProvider = Provider<String?>((ref) {
  final docsDir = ref.watch(docsDirProvider).value;
  if (docsDir == null) return null;
  final source = ref.watch(activeSourceProvider);
  return p.join(docsDir, 'covers', source.id);
});

/// What the active source's mirror sync is doing (sync_progress_view.dart).
final syncProgressProvider =
    NotifierProvider<SyncProgressNotifier, SyncProgress>(
        SyncProgressNotifier.new);

class SyncProgressNotifier extends Notifier<SyncProgress> {
  @override
  SyncProgress build() {
    ref.watch(activeSourceProvider.select((s) => s.id));
    return const SyncProgress();
  }

  void apply(SyncProgress Function(SyncProgress) update) =>
      state = update(state);
}

SyncProgressUpdate _progressSink(Ref ref) =>
    (update) {
      if (ref.mounted) ref.read(syncProgressProvider.notifier).apply(update);
    };

final Provider<SyncEngine?> syncEngineProvider = Provider<SyncEngine?>((ref) {
  final queue = ref.watch(syncQueueProvider);
  if (queue == null) return null;
  final client = ref.watch(apiClientProvider);
  return SyncEngine(
    db: ref.watch(mirrorDbProvider),
    client: client,
    queue: queue,
    // Each Komga, Kavita or OPDS pull re-reads the whole library.
    minPullInterval: switch (ref.watch(activeSourceProvider).type) {
      SourceType.custom || SourceType.local => Duration.zero,
      _ => const Duration(minutes: 10),
    },
    onProgress: _progressSink(ref),
    privateComics: () => ref.mounted
        ? {
            ...ref.read(privateReadingProvider).places.keys,
            ...ref.read(privateComicsProvider).open,
          }
        : const {},
    onMoved: (comics, series) async {
      if (!ref.mounted || !identical(ref.read(apiClientProvider), client)) {
        return;
      }
      ref.read(seriesLocksProvider.notifier).follow(series);
      ref.read(privateReadingProvider.notifier).follow(comics);
      await ref.read(seriesDirectionProvider.notifier).follow(series);
      await ref.read(downloadManagerProvider)?.follow(
          ref.read(activeSourceProvider).id, comics, series);
    },
    onServerId: (id) {
      // A sync that outlived a switch of servers: not this source's id.
      if (!ref.mounted || !identical(ref.read(apiClientProvider), client)) {
        return;
      }
      final prefs = ref.read(sharedPrefsProvider);
      final key = lcsIdKey(ref.read(activeSourceProvider).id);
      if (prefs.getString(key) != id) prefs.setString(key, id).ignore();
    },
  );
});

final coverSyncerProvider = Provider<CoverSyncer?>((ref) {
  final dir = ref.watch(coversDirProvider);
  if (dir == null) return null;
  final source = ref.watch(activeSourceProvider);
  return CoverSyncer(
    db: ref.watch(mirrorDbProvider),
    baseUrl: source.baseUrl,
    headers: source.authHeaders,
    coversDir: dir,
    httpClient: SourceAuthClient(),
    onProgress: _progressSink(ref),
  );
});

/// The mirrored library with no filter on it — base stream for facets, home
/// shelves and every page that names series. Locked series are left out.
final mirrorLibraryProvider = StreamProvider<List<MirrorSeries>>((ref) {
  if (ref.watch(macNoFoldersProvider)) return Stream.value(const []);
  final hidden = ref.watch(hiddenSeriesProvider);
  return ref
      .watch(mirrorDbProvider)
      .watchLibrary(countAnnuals: ref.watch(countAnnualsProvider))
      .map(hidden.leaveOut);
});

/// Synced cover path per issue id ([MirrorDatabase.watchIssueCoverPaths]).
final issueCoverPathsProvider = StreamProvider<Map<String, String>>((ref) {
  return ref.watch(mirrorDbProvider).watchIssueCoverPaths();
});

/// An issue's cover URL. Uses the synced, versioned path when the mirror has
/// one, so a cover the server changed is fetched again instead of served from
/// the image cache; otherwise builds it from the id. Every issue cover goes
/// through here.
final issueCoverUrlProvider = Provider.family<String, String>((ref, comicId) {
  final source = ref.watch(activeSourceProvider);
  final path = ref.watch(issueCoverPathsProvider).value?[comicId];
  if (path == null || path.isEmpty) return source.comicCover(comicId);
  return path.startsWith('http') ? path : '${source.baseUrl}$path';
});
