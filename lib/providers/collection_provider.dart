import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/collection.dart';
import '../services/api_client.dart';
import 'providers.dart';
import 'saved_lists.dart';

final collectionsProvider =
    AsyncNotifierProvider<CollectionsNotifier, List<Collection>>(
  CollectionsNotifier.new,
);

class CollectionsNotifier extends AsyncNotifier<List<Collection>> {
  @override
  Future<List<Collection>> build() async {
    // Collections are a Gutter-server feature.
    if (!ref.watch(isCustomSourceProvider)) return const [];
    final client = ref.watch(apiClientProvider);
    return fetchOrSaved(ref,
        key: savedCollectionsKey,
        fetch: client.fetchCollections,
        fromJson: Collection.fromJson,
        toJson: (c) => c.toJson());
  }

  /// With [seriesIds] in it. Returns its id.
  Future<int> create({
    required String name,
    String icon = 'bookmark',
    String color = '#FFB74D',
    List<String> seriesIds = const [],
  }) async {
    final client = ref.read(apiClientProvider);
    final id =
        await client.createCollection(name: name, icon: icon, color: color);
    try {
      for (final s in seriesIds) {
        await client.addSeriesToCollection(id, s);
      }
    } finally {
      ref.invalidateSelf();
    }
    return id;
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

  /// Gives what [restore] takes to undo it, or null when it can't be undone.
  Future<Map<String, dynamic>?> delete(int id) async {
    final client = ref.read(apiClientProvider);
    final deleted = await client.deleteCollection(id);
    ref.invalidateSelf();
    return deleted;
  }

  Future<void> restore(Map<String, dynamic> deleted) async {
    await ref.read(apiClientProvider).restoreCollection(deleted);
    ref.invalidateSelf();
  }

  Future<void> addSeries(int collectionId, String seriesId) =>
      addAll(collectionId, [seriesId]);

  Future<void> removeSeries(int collectionId, String seriesId) =>
      removeAll(collectionId, [seriesId]);

  Future<void> addAll(int collectionId, List<String> seriesIds) => _each(
      seriesIds,
      (client, id) => client.addSeriesToCollection(collectionId, id));

  Future<void> removeAll(int collectionId, List<String> seriesIds) => _each(
      seriesIds,
      (client, id) => client.removeSeriesFromCollection(collectionId, id));

  Future<void> _each(List<String> seriesIds,
      Future<void> Function(ApiClient client, String id) change) async {
    final client = ref.read(apiClientProvider);
    try {
      for (final id in seriesIds) {
        await change(client, id);
      }
    } finally {
      // Also when only some of them went.
      ref.invalidateSelf();
    }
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
