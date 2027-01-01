import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../config/platform.dart';
import '../models/series_reading.dart';
import 'cache_providers.dart';
import 'mirror_provider.dart';
import 'providers.dart';
import 'series_direction_provider.dart';

/// Off in tests (`test/flutter_test_config.dart`), most of which have no mirror.
bool seriesReadingInLcs = true;

/// Whether directions and stars are kept in LCS. The Mac only, for now:
/// SpinRack's turn is after 1.3, and then this is the one place to change.
final keepsSeriesReadingProvider = Provider<bool>(
    (ref) => seriesReadingInLcs && isMac && ref.watch(isCustomSourceProvider));

/// The direction and the stars of each series that has some, by its id.
final seriesReadingProvider =
    StreamProvider<Map<String, SeriesReading>>((ref) =>
        ref.watch(keepsSeriesReadingProvider)
            ? ref.watch(mirrorDbProvider).watchSeriesReading()
            : Stream.value(const {}));

/// The stars of each series that has any, for the sort. Its own provider, so
/// that a direction doesn't sort the library again.
final seriesStarsProvider = Provider<Map<String, int>>((ref) {
  final all = ref.watch(seriesReadingProvider).value ?? const {};
  return {
    for (final e in all.entries)
      if (e.value.stars > 0) e.key: e.value.stars,
  };
});

/// Gives the series [ids] a direction or stars: here at once, then in LCS, now
/// or when it answers again.
Future<void> setSeriesReading(ProviderContainer container, List<String> ids,
        {String? direction, int? stars}) =>
    _set(container.read, ids, direction: direction, stars: stars);

Future<void> keepDirection(Ref ref, String id, String direction) =>
    _set(ref.read, [id], direction: direction);

typedef _Read = T Function<T>(ProviderListenable<T>);

Future<void> _set(_Read read, List<String> ids,
    {String? direction, int? stars, int? at}) async {
  final db = read(mirrorDbProvider);
  final api = read(apiClientProvider);
  final queue = read(syncQueueProvider);
  final time = at ?? DateTime.now().millisecondsSinceEpoch;
  final now = await db.seriesReading();
  await db.saveSeriesReading({
    for (final id in ids)
      id: (now[id] ?? const SeriesReading())
          .copyWith(direction: direction, stars: stars),
  });
  for (final id in ids) {
    try {
      await api.putSeriesReading(id,
          direction: direction, stars: stars, at: time);
    } catch (_) {
      await queue?.enqueue({
        'type': 'series_reading',
        'payload': {
          'series_id': id,
          'direction': ?direction,
          'stars': ?stars,
          'at': time,
        },
      });
    }
  }
}

/// Sends LCS the directions this Mac kept for itself before LCS did. As old as
/// can be, so that one chosen anywhere since wins. Once per library.
Future<void> carryDirectionsUp(Ref ref) async {
  const long = 946684800000; // the year 2000
  final here = ref.read(seriesDirectionProvider.notifier).onThisDevice;
  if (here.isEmpty) return;
  final db = ref.read(mirrorDbProvider);
  final ids = await db.allSeriesIds();
  final known = await db.seriesReading();
  for (final e in here.entries) {
    if (!ids.contains(e.key) || (known[e.key]?.direction ?? '').isNotEmpty) {
      continue;
    }
    await _set(ref.read, [e.key], direction: e.value, at: long);
  }
}

/// What an iPad or iPhone starts with the first time it connects, by the names
/// LCS has for them; one nobody chose isn't there.
final startingSettingsProvider =
    AsyncNotifierProvider.autoDispose<StartingSettings, Map<String, String>>(
        StartingSettings.new);

class StartingSettings extends AsyncNotifier<Map<String, String>> {
  @override
  Future<Map<String, String>> build() =>
      ref.watch(apiClientProvider).fetchStartingSettings();

  Future<void> choose(String name, String value) async {
    final next = {...?state.value, name: value};
    final api = ref.read(apiClientProvider);
    await api.putStartingSettings(next);
    if (ref.mounted) state = AsyncData(next);
  }
}
