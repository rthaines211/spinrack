import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/facet_value.dart';
import '../models/library_filter.dart';
import '../services/library_search.dart' show foldText;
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
      facet == 'year'
          ? f.copyWith(clearYearMin: true, clearYearMax: true)
          : f.withValues(facet, const []),
      onDevice: onDevice);
});

/// Every name of [kind] in the whole library, the most common first, for a
/// smart list's rules.
final knownNamesProvider = Provider.autoDispose
    .family<List<FacetValue>, String>((ref, kind) => computeFacets(
        ref.watch(mirrorLibraryProvider).value ?? const [],
        kind,
        const LibraryFilter()));

/// The [known] names someone typing [typed] can mean: those that start with it,
/// then those with a word that does, then those with it anywhere. The most
/// common ones while nothing is typed.
List<FacetValue> suggestNames(List<FacetValue> known, String typed,
    {Iterable<String> without = const [], int limit = 8}) {
  final text = foldText(typed);
  final ranks = [<FacetValue>[], <FacetValue>[], <FacetValue>[]];
  for (final v in known) {
    if (without.contains(v.value)) continue;
    final name = foldText(v.value);
    if (name.startsWith(text)) {
      ranks[0].add(v);
    } else if (name.contains(' $text')) {
      ranks[1].add(v);
    } else if (name.contains(text)) {
      ranks[2].add(v);
    }
  }
  return ranks.expand((r) => r).take(limit).toList();
}
