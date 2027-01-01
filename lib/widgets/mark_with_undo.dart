import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/series.dart';
import '../providers/mirror_provider.dart';
import 'series_action_sheet.dart';

/// Marks [issues] read or unread on the Mac: [markWithUndo] from a page.
Future<void> markIssues(BuildContext context, List<SeriesIssue> issues,
        {required bool read}) =>
    markWithUndo(ProviderScope.containerOf(context, listen: false),
        ScaffoldMessenger.maybeOf(context), issues,
        read: read);

/// A line at the foot of the window for a few seconds, with Undo when there is
/// one.
void sayDone(ScaffoldMessengerState? messenger, String text,
        {VoidCallback? undo}) =>
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        persist: false,
        duration: Duration(seconds: undo == null ? 4 : 10),
        action: undo == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: undo),
      ));

/// Marks [issues] read or unread and offers Undo, which puts each one back on
/// the page it was on, with the day it was read. [name] is a whole series'.
///
/// It doesn't ask about bookmarks: neither LCS nor this Mac drops them when a
/// comic becomes unread.
///
/// Takes what outlives the menu or the page it was called from.
Future<void> markWithUndo(ProviderContainer container,
    ScaffoldMessengerState? messenger, List<SeriesIssue> issues,
    {required bool read, String? name}) async {
  final changed = [
    for (final i in issues)
      if (i.status != (read ? 'completed' : 'unread')) i,
  ];
  if (changed.isEmpty) return;

  void say(String text, {VoidCallback? undo}) =>
      sayDone(messenger, text, undo: undo);

  try {
    final db = container.read(mirrorDbProvider);
    final places = <SavedPlace>[], unread = <SeriesIssue>[];
    final now = await db.placesOf([for (final i in changed) i.id]);
    for (final i in changed) {
      final was = now[i.id];
      was == null
          ? unread.add(i)
          : places.add((
              comicId: i.id,
              page: was.currentPage,
              pages: was.totalPages,
              at: was.updatedAt,
            ));
    }
    final save = [
      if (read)
        for (final i in changed) savedPlace(i, i.totalPages ?? 1),
    ];
    final clear = [if (!read) ...changed];
    await writePlaces(container.read, save: save, clear: clear);
    final sent = pushPlaces(container.read, save: save, clear: clear);

    final what = name ??
        (changed.length == 1
            ? changed.first.displayName
            : '${changed.length} issues');
    say('Marked $what ${read ? 'read' : 'unread'}.', undo: () async {
      try {
        await writePlaces(container.read, save: places, clear: unread);
        // The mark must reach the server first, or it would win. Its sync can
        // bring the mark back here, so the places are written once more.
        await sent;
        await writePlaces(container.read, save: places, clear: unread);
        await pushPlaces(container.read, save: places, clear: unread);
      } catch (e) {
        debugPrint('undo mark: $e');
        say("Couldn't undo that. Try again.");
      }
    });
  } catch (e) {
    debugPrint('mark: $e');
    say("Couldn't mark ${name ?? 'them'} ${read ? 'read' : 'unread'}. Try again.");
  }
}
