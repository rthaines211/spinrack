import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reading_session.dart';
import '../models/series.dart';
import '../services/comic_year.dart';
import '../services/local_session_store.dart';
import '../services/local_stats.dart';
import 'cache_providers.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'private_reading_provider.dart';
import 'providers.dart';
import 'stats_provider.dart';

/// This year and the one before it, newest first; a year with nothing read is
/// left out.
///
/// It is made to be shared, so what the reader hides is not in it at all, not
/// even as a number: a locked series, *also while its lock is open in the app*
/// (so this reads [lockedSeriesIdsProvider], not [hiddenSeriesProvider]), and
/// a comic left part way in private reading.
final comicYearsProvider =
    FutureProvider.autoDispose<List<ComicYear>>((ref) async {
  ref.watch(sessionsRecordedProvider);
  final now = clock.now();
  final db = ref.watch(mirrorDbProvider);
  final custom = ref.watch(isCustomSourceProvider);
  final client = ref.watch(apiClientProvider);
  final store = ref.watch(localSessionStoreProvider);
  final private = ref.watch(privateReadingProvider).places;
  final locks = ref.watch(seriesLocksProvider);
  // Read before the locked ids, which come from it when a rule locks.
  final library = {
    for (final m in await ref.watch(wholeLibraryProvider.future))
      m.series.id: m.series,
  };
  final locked = {
    ...ref.watch(lockedSeriesIdsProvider),
    for (final s in library.values)
      if (locks.covers(s)) s.id,
  };
  final lockedComics =
      locked.isEmpty ? const <String>{} : await db.comicIdsIn(locked);

  bool shown(ReadingSession s) =>
      !locked.contains(s.seriesId) &&
      !lockedComics.contains(s.comicId) &&
      !private.containsKey(s.comicId) &&
      // A rule can't be tried on a series that is gone, so it may have been
      // a locked one.
      (locks.rules.isEmpty || library.containsKey(s.seriesId));

  final since = DateTime(now.year - 1);
  final sessions = [
    for (final s in custom
        ? await _fromServer(client.fetchStatsHistory, since)
        : _fromDevice(await store?.all() ?? const [], library))
      if (shown(s)) s,
  ];
  final finished = await db.finishedComics();
  return [
    for (final year in [now.year, now.year - 1])
      ?comicYear(year, sessions, finished: finished, library: library),
  ];
});

List<ReadingSession> _fromDevice(
        List<LocalSession> all, Map<String, Series> library) =>
    localHistory(all, library, limit: all.length).sessions;

/// Every session since [since]; the server gives the newest first. A page that
/// fails fails the lot: half a year is a wrong year.
Future<List<ReadingSession>> _fromServer(
    Future<({List<ReadingSession> sessions, int total})> Function(
            {int page, int limit})
        fetch,
    DateTime since) async {
  // By id: a session recorded meanwhile moves the others down a place.
  final all = <int, ReadingSession>{};
  var seen = 0;
  for (var page = 1;; page++) {
    final got = await fetch(page: page, limit: 200);
    for (final s in got.sessions) {
      all[s.id] = s;
    }
    seen += got.sessions.length;
    if (got.sessions.isEmpty ||
        seen >= got.total ||
        got.sessions.last.startedAt.toLocal().isBefore(since)) {
      return all.values.toList();
    }
  }
}
