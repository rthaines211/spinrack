import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/bookmark.dart';
import '../models/reading_list.dart';
import '../services/mirror/mirror_database.dart';
import '../services/series_locks.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'private_reading_provider.dart';

/// What a bookmark or a reading list must not give away now: a comic of a
/// locked series, and one left part way in private reading.
///
/// Asked of each comic as it is shown, not of a list of ids that is still
/// loading, so nothing shows for a moment when the locks close. A comic whose
/// series isn't in the library never gets this far: nobody can say whether it
/// is locked.
final _hidesComicProvider = Provider<bool Function(ListedComic)>((ref) {
  final locked = ref.watch(hiddenSeriesProvider);
  final private =
      ref.watch(privateReadingProvider.select((p) => p.places)).keys.toSet();
  return (c) => locked.covers(c.series) || private.contains(c.issue.id);
});

/// Everything, locked or not: only for [readingListsProvider].
final _allListsProvider = StreamProvider<List<ReadingList>>(
    (ref) => ref.watch(mirrorDbProvider).watchReadingLists());

final readingListsProvider = Provider<AsyncValue<List<ReadingList>>>((ref) {
  final hides = ref.watch(_hidesComicProvider);
  return ref.watch(_allListsProvider).whenData((all) => [
        for (final l in all)
          l.withComics([
            for (final c in l.comics)
              if (!hides(c)) c,
          ]),
      ]);
});

/// Everything, locked or not: only for [bookmarksProvider].
final _allBookmarksProvider = StreamProvider<List<MarkedPage>>(
    (ref) => ref.watch(mirrorDbProvider).watchBookmarks());

/// Every bookmark that can show now, newest first.
final bookmarksProvider = Provider<AsyncValue<List<MarkedPage>>>((ref) {
  final hides = ref.watch(_hidesComicProvider);
  return ref.watch(_allBookmarksProvider).whenData((all) => [
        for (final m in all)
          if (!hides(m.comic)) m,
      ]);
});

final readingListActionsProvider = Provider<ReadingListActions>(
    (ref) => ReadingListActions(ref.watch(mirrorDbProvider)));

/// Changes to reading lists and bookmarks, on this device only. Each works on
/// everything a list holds, so what the page didn't show (locked, private, not
/// in the library now) stays where it was.
class ReadingListActions {
  final MirrorDatabase _db;
  const ReadingListActions(this._db);

  Future<String> create(String name) async {
    final id = 'l_${DateTime.now().microsecondsSinceEpoch}'
        '_${Random().nextInt(0x7fffffff)}';
    await _db.createReadingList(id, name);
    return id;
  }

  Future<void> rename(String id, String name) => _db.renameReadingList(id, name);
  Future<void> delete(String id) => _db.deleteReadingList(id);

  /// Saves the order of the lists themselves.
  Future<void> place(List<String> ids) => _db.orderReadingLists(ids);

  Future<void> add(String listId, String comicId) => addAll(listId, [comicId]);

  Future<void> addAll(String listId, List<String> comicIds) =>
      _db.editReadingList(listId, (all) => {...all, ...comicIds}.toList());

  Future<void> removeAll(String listId, List<String> comicIds) =>
      _db.editReadingList(
          listId, (all) => [for (final id in all) if (!comicIds.contains(id)) id]);

  /// Takes a comic out. The answer puts it back where it was.
  Future<Future<void> Function()> remove(String listId, String comicId) async {
    final before = await _db.readingListComicIds(listId);
    await _db.editReadingList(
        listId, (all) => [for (final id in all) if (id != comicId) id]);
    return () => _db.editReadingList(
        listId, (all) => withHidden(all, before, (id) => id == comicId));
  }

  /// Saves the order of the comics on the page.
  Future<void> reorder(String listId, List<String> shown) =>
      _db.editReadingList(
          listId,
          (all) => withHidden([
                for (final id in shown)
                  if (all.contains(id)) id,
              ], all, (id) => !shown.contains(id)));

  Future<void> note(Bookmark b, String note) => _db.setBookmarkNote(
      b.comicId, b.pageNum, note.trim().isEmpty ? null : note.trim());
  Future<void> unmark(Bookmark b) => _db.removeBookmark(b.comicId, b.pageNum);
  Future<void> markAgain(Bookmark b) => _db.addBookmark(b);
}
