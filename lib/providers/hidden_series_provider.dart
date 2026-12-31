import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../models/hidden_series.dart';
import 'mac_library_provider.dart';
import 'mac_server_provider.dart';
import 'mirror_provider.dart';
import 'providers.dart';

/// The series hidden in LCS. The server leaves them out of everything else it
/// answers, so they are in no other list here. Not the locked ones of SpinRack
/// (`hiddenSeriesProvider`), which stay on one device.
final putAwaySeriesProvider =
    FutureProvider.autoDispose<List<HiddenSeriesEntry>>((ref) async {
  if (!isMac ||
      !ref.watch(libraryFeaturesProvider) ||
      !ref.watch(macServerUpProvider)) {
    return const [];
  }
  return ref.watch(apiClientProvider).fetchHiddenSeries();
});

/// Hides [ids], or shows them again, here and on every device. The files stay
/// where they are.
Future<void> setSeriesHidden(
    ProviderContainer container, List<String> ids, bool hidden) async {
  await container.read(apiClientProvider).setSeriesHidden(ids, hidden);
  container.invalidate(putAwaySeriesProvider);
  if (hidden && ids.contains(container.read(desktopSeriesProvider))) {
    container.read(desktopSeriesProvider.notifier).close();
  }
  // The server has it: a sync that fails now is made up for by the next.
  container.read(syncEngineProvider)?.sync(force: true).ignore();
}
