import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/series.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../services/api_client.dart' show ApiException;
import '../services/api_error.dart';
import 'annual_sheets.dart';
import 'mark_with_undo.dart';

/// Two folders that are one series, and a series' cover: what someone decides
/// about a series that only its place on the shelves shows. Files, matches and
/// reading places stay as they are.

/// Asks which series [id] is part of, and shows it in that one from then on.
Future<void> chooseJoin(
    BuildContext context, String id, String name) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final same = container.read(detailSourcesProvider(id)).value?.sameAs;
  final into = await pickSeries(context,
      title: 'Join $name With Another Series',
      line: 'Pick the series it belongs to. Its comics then show there. No file '
          'moves, and what you have read stays read.',
      but: id,
      like: name,
      likely: {for (final s in same ?? const []) s.id});
  if (into == null) return;
  if (!await _join(container, messenger, id, name, into.id)) return;
  // Its own page has nothing left to show.
  final open = container.read(desktopSeriesProvider.notifier);
  if (container.read(desktopSeriesProvider) == id) open.open(into.id);
  sayDone(messenger, '$name is now part of ${into.name}.', undo: () async {
    if (await _join(container, messenger, id, name, null)) {
      await syncNow(container);
    }
  });
  await syncNow(container);
}

/// Takes one of the series joined to [detail] out again.
Future<void> chooseApart(BuildContext context, SeriesDetail detail) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final out = await pickOneOf(context, detail.joined,
      title: 'Joined to ${detail.name}',
      line: 'Click one to make it a series of its own again.',
      each: 'Make it its own series');
  if (out == null) return;
  if (!await _join(container, messenger, out.id, out.name, null)) return;
  sayDone(messenger, '${out.name} is its own series again.', undo: () async {
    if (await _join(container, messenger, out.id, out.name, detail.id)) {
      await syncNow(container);
    }
  });
  await syncNow(container);
}

Future<bool> _join(ProviderContainer container,
    ScaffoldMessengerState? messenger, String id, String name, String? into) async {
  try {
    await container.read(apiClientProvider).setJoinedTo(id, into);
    return true;
  } catch (e) {
    debugPrint('join $id: $e');
    sayDone(
        messenger,
        "Couldn't ${into == null ? 'take $name out' : 'join $name'}. "
        '${_why(e)}');
    return false;
  }
}

/// Shows the cover of [comicId] for the series, or LCS's own choice again when
/// null.
Future<void> chooseSeriesCover(
    BuildContext context, String seriesId, String? comicId) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  Future<(bool, String?)> set(String? comic) async {
    try {
      final was =
          await container.read(apiClientProvider).setSeriesCover(seriesId, comic);
      container.invalidate(detailSourcesProvider(seriesId));
      return (true, was);
    } catch (e) {
      debugPrint('cover of $seriesId: $e');
      sayDone(messenger, "Couldn't change the cover. ${_why(e)}");
      return (false, null);
    }
  }

  final (done, was) = await set(comicId);
  if (!done) return;
  sayDone(
      messenger,
      comicId == null
          ? 'The series has its usual cover again.'
          : 'The series has a new cover.', undo: () async {
    if ((await set(was)).$1) await syncNow(container);
  });
  await syncNow(container);
}

/// An older LCS doesn't know the question.
String _why(Object e) => e is ApiException && (e.statusCode == 405 || e.message.startsWith('404 page'))
    ? 'This needs a newer LCS.'
    : apiErrorText(e);

/// Gets what was just changed, its cover too: a sync alone leaves that for the
/// next regular one.
Future<void> syncNow(ProviderContainer container) async {
  try {
    await container.read(syncEngineProvider)?.sync();
    await container.read(coverSyncerProvider)?.syncCovers();
  } catch (_) {
    // It comes with the next one.
  }
}
