// A locked series, or a comic left in private reading, shows neither in a
// reading list nor on the Bookmarks page, and isn't lost from either.
import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/reading_list_provider.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'privacy_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MirrorDatabase db;
  setUp(() async {
    db = MirrorDatabase(NativeDatabase.memory());
    await seedLibrary(db);
    await db.createReadingList('l', 'Mix');
    await db.editReadingList(
        'l', (_) => ['bone-1', 'saga-1', 'akira-1', 'saga-2', 'bone-2']);
    for (final id in ['bone-1', 'saga-1', 'akira-1']) {
      await db.saveBookmarks(id, [
        Bookmark(
            id: '', comicId: id, pageNum: 4, createdAt: DateTime.utc(2026)),
      ]);
    }
  });
  tearDown(() => db.close());

  Future<ProviderContainer> open(
      {SeriesLocks locks = const SeriesLocks(ids: {'saga'}),
      Map<String, Object> prefs = const {}}) async {
    final c = await lockContainer(
        db: db, prefs: {seriesLocksKey('g'): locks.encode(), ...prefs});
    addTearDown(c.dispose);
    addTearDown(c.listen(readingListsProvider, (_, _) {}).close);
    addTearDown(c.listen(bookmarksProvider, (_, _) {}).close);
    await eventually(() => c.read(readingListsProvider), (v) => v.hasValue);
    await eventually(() => c.read(bookmarksProvider), (v) => v.hasValue);
    return c;
  }

  List<String> listed(ProviderContainer c) => [
        for (final x in c.read(readingListsProvider).requireValue.single.comics)
          x.issue.id,
      ];
  Set<String> marked(ProviderContainer c) => {
        for (final m in c.read(bookmarksProvider).requireValue)
          m.bookmark.comicId,
      };

  test('locked by hand: gone, there while open, gone the moment it closes',
      () async {
    final c = await open();
    expect(listed(c), ['bone-1', 'akira-1', 'bone-2']);
    expect(marked(c), {'bone-1', 'akira-1'});
    await c.read(locksOpenProvider.notifier).open('x');
    expect(listed(c), hasLength(5));
    expect(marked(c), contains('saga-1'));
    c.read(locksOpenProvider.notifier).close();
    // No waiting: nothing may show for a moment.
    expect(listed(c), ['bone-1', 'akira-1', 'bone-2']);
    expect(marked(c), {'bone-1', 'akira-1'});
  });

  test('locked by a rule', () async {
    final c = await open(
        locks: const SeriesLocks(
            rules: [LockRule(LockBy.genre, 'Fantasy')]));
    expect(listed(c), ['akira-1']);
    expect(marked(c), {'akira-1'});
  });

  test('left part way in private reading', () async {
    final c = await open(
        locks: const SeriesLocks(),
        prefs: {privatePlacesKey('g'): '{"bone-1":3}'});
    expect(listed(c), ['saga-1', 'akira-1', 'saga-2', 'bone-2']);
    expect(marked(c), {'saga-1', 'akira-1'});
  });

  test('a new order, an add, a remove and its undo keep what is hidden',
      () async {
    final c = await open();
    final actions = c.read(readingListActionsProvider);
    await actions.reorder('l', ['bone-2', 'akira-1', 'bone-1']);
    var all = await db.readingListComicIds('l');
    expect(all, containsAll(['saga-1', 'saga-2']));
    expect(all.where((id) => !id.startsWith('saga')),
        ['bone-2', 'akira-1', 'bone-1']);

    final undo = await actions.remove('l', 'akira-1');
    expect(await db.readingListComicIds('l'), isNot(contains('akira-1')));
    await undo();
    expect(await db.readingListComicIds('l'), all);

    await actions.addAll('l', ['akira-2', 'bone-1']);
    all = await db.readingListComicIds('l');
    expect(all, hasLength(6));
    expect(all.last, 'akira-2');
  });
}
