import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/collection.dart';
import 'connectivity_provider.dart';
import 'mirror_provider.dart';
import 'providers.dart';

final collectionsProvider =
    AsyncNotifierProvider<CollectionsNotifier, List<Collection>>(
  CollectionsNotifier.new,
);

/// The collections and smart lists as the last sync brought them; null from a
/// server that doesn't send them along.
final syncedListsProvider = StreamProvider<Map<String, dynamic>?>(
    (ref) => ref.watch(mirrorDbProvider).watchLists());

class CollectionsNotifier extends AsyncNotifier<List<Collection>> {
  @override
  Future<List<Collection>> build() async {
    // Collections are a Gutter-server feature.
    if (!ref.watch(isCustomSourceProvider)) return const [];
    final client = ref.watch(apiClientProvider);
    // Made or changed on another device: a sync brings that, about once a
    // minute, and this asks again.
    ref.listen(syncedListsProvider, (was, now) {
      if (was?.value != null && now.value != null) ref.invalidateSelf();
    });
    if (!ref.watch(connectivityProvider)) {
      final saved = await ref.read(syncedListsProvider.future);
      if (saved != null) return collectionsIn(saved);
    }
    try {
      return await client.fetchCollections();
    } catch (_) {
      final saved = await ref.read(syncedListsProvider.future);
      if (saved == null) rethrow;
      return collectionsIn(saved);
    }
  }

  static List<Collection> collectionsIn(Map<String, dynamic> lists) => [
        for (final c in lists['collections'] as List? ?? const [])
          Collection.fromJson(c as Map<String, dynamic>),
      ];

  /// With [seriesId] in it, if given.
  Future<void> create({
    required String name,
    String icon = 'bookmark',
    String color = '#FFB74D',
    String? seriesId,
  }) async {
    final client = ref.read(apiClientProvider);
    final id =
        await client.createCollection(name: name, icon: icon, color: color);
    if (seriesId != null) await client.addSeriesToCollection(id, seriesId);
    ref.invalidateSelf();
  }

  Future<void> edit({
    required int id,
    required String name,
    required String icon,
    required String color,
  }) async {
    final client = ref.read(apiClientProvider);
    await client.updateCollection(id: id, name: name, icon: icon, color: color);
    ref.invalidateSelf();
  }

  Future<void> delete(int id) async {
    final client = ref.read(apiClientProvider);
    await client.deleteCollection(id);
    ref.invalidateSelf();
  }

  Future<void> addSeries(int collectionId, String seriesId) async {
    final client = ref.read(apiClientProvider);
    await client.addSeriesToCollection(collectionId, seriesId);
    ref.invalidateSelf();
  }

  Future<void> removeSeries(int collectionId, String seriesId) async {
    final client = ref.read(apiClientProvider);
    await client.removeSeriesFromCollection(collectionId, seriesId);
    ref.invalidateSelf();
  }
}

/// Tracks the currently active collection filter. Null means "All" (no collection filter).
class ActiveCollectionNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int? id) => state = id;
}

final activeCollectionProvider =
    NotifierProvider<ActiveCollectionNotifier, int?>(
  ActiveCollectionNotifier.new,
);
