import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/platform.dart';
import '../models/collection.dart';
import '../models/series.dart';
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

  int _orders = 0;

  /// Puts the series of a collection in the order of [seriesIds]: on screen
  /// now, and on the server.
  Future<void> reorder(int collectionId, List<String> seriesIds) async {
    final turn = ++_orders;
    state = AsyncData([
      for (final c in state.value ?? const <Collection>[])
        c.id == collectionId ? c.copyWith(seriesIds: seriesIds) : c,
    ]);
    try {
      await ref
          .read(apiClientProvider)
          .reorderCollectionSeries(collectionId, seriesIds);
    } finally {
      // Not while a later one is on its way: that would show the order before.
      if (turn == _orders) ref.invalidateSelf();
    }
  }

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

const _ownOrderKey = 'mac_own_order';

/// The collections LCS shows in their own order, the one covers are dragged
/// into, whatever Series is sorted by.
class OwnOrderNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() =>
      (ref.watch(sharedPrefsProvider).getStringList(_ownOrderKey) ?? const [])
          .toSet();

  void set(int collectionId, bool on) {
    final id = '$collectionId';
    state = on ? {...state, id} : ({...state}..remove(id));
    ref.read(sharedPrefsProvider).setStringList(_ownOrderKey, [...state]);
  }
}

final ownOrderProvider =
    NotifierProvider<OwnOrderNotifier, Set<String>>(OwnOrderNotifier.new);

/// Whether the collection on the shelves is in its own order now. LCS only.
final inOwnOrderProvider = Provider<bool>((ref) {
  if (!isMac) return false;
  final id = ref.watch(activeCollectionProvider);
  return id != null && ref.watch(ownOrderProvider).contains('$id');
});

/// The series of [library] that are in [ids]; in the order of [ids] when they
/// are shown in their [own].
List<Series> inCollection(List<Series> library, List<String> ids,
    {required bool own}) {
  final places = {for (final (i, id) in ids.indexed) id: i};
  final list = [
    for (final s in library)
      if (places.containsKey(s.id)) s,
  ];
  if (own) list.sort((a, b) => places[a.id]!.compareTo(places[b.id]!));
  return list;
}

/// [ids] with [moved] taken out and put, in the order they had, before or
/// [after] the series [at].
List<String> movedTo(List<String> ids, Set<String> moved, String at,
    {required bool after}) {
  if (moved.contains(at)) return ids;
  final going = [
    for (final id in ids)
      if (moved.contains(id)) id,
  ];
  return [
    for (final id in ids)
      if (id == at) ...[
        if (!after) ...going,
        id,
        if (after) ...going,
      ] else if (!moved.contains(id))
        id,
  ];
}
