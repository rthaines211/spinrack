import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/facet_value.dart';
import '../services/mirror/library_view.dart';
import 'download_provider.dart';
import 'library_provider.dart';
import 'mirror_provider.dart';

final facetProvider = FutureProvider.autoDispose
    .family<List<FacetValue>, String>((ref, facet) async {
  final all = await ref.watch(mirrorLibraryProvider.future);
  final filter = ref.watch(libraryFilterProvider);
  final onDevice = filter.status == 'on_device'
      ? ref.watch(onDeviceProvider).perSeries.keys.toSet()
      : null;
  return computeFacets(all, facet, filter, onDevice: onDevice);
});

/// [facetProvider] as if [facet] itself weren't filtered on, so a list shows
/// what there is to switch to, not only the value already picked.
final openFacetProvider = FutureProvider.autoDispose
    .family<List<FacetValue>, String>((ref, facet) async {
  final all = await ref.watch(mirrorLibraryProvider.future);
  final f = ref.watch(libraryFilterProvider);
  final onDevice = f.status == 'on_device'
      ? ref.watch(onDeviceProvider).perSeries.keys.toSet()
      : null;
  return computeFacets(
      all,
      facet,
      f.copyWith(
        clearPublisher: facet == 'publisher',
        clearGenre: facet == 'genre',
        clearWriter: facet == 'writer',
        clearPenciller: facet == 'penciller',
        clearYearMin: facet == 'year',
        clearYearMax: facet == 'year',
      ),
      onDevice: onDevice);
});
