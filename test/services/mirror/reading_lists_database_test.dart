// Reading lists and the Bookmarks page in the mirror database, and that an
// update to them keeps everything a device already has.
import 'dart:io';

import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/models/reading_queue.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

import '../../privacy/privacy_fakes.dart';

Bookmark _mark(String comic, int page, {String? note, int day = 1}) => Bookmark(
    id: '',
    comicId: comic,
    pageNum: page,
    note: note,
    createdAt: DateTime.utc(2026, 5, day));

/// The tables and indexes a device on 1.1.1 to 1.3 has: version 9 exactly.
/// Written out, so that it doesn't follow the code when that changes.
const _v9 = '''
  CREATE TABLE series_rows (id TEXT NOT NULL, updated_at TEXT NOT NULL,
    cover_synced_at TEXT NULL, payload TEXT NOT NULL, PRIMARY KEY (id));
  CREATE TABLE issue_rows (id TEXT NOT NULL, series_id TEXT NOT NULL,
    position INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY (id));
  CREATE TABLE progress_rows (comic_id TEXT NOT NULL,
    current_page INTEGER NOT NULL, total_pages INTEGER NOT NULL,
    updated_at TEXT NOT NULL, chapters TEXT NULL, PRIMARY KEY (comic_id));
''';

Map<String, List<Map<String, Object?>>> _everything(sqlite3.Database db) => {
      for (final t in db.select("SELECT name FROM sqlite_master "
          "WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"))
        t['name'] as String: [
          for (final r in db.select('SELECT * FROM ${t['name']} ORDER BY 1, 2'))
            {...r},
        ],
    };

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('lists_db');
    path = '${dir.path}/mirror.sqlite';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('an update from version 9 keeps every row of every table', () async {
    // A library as 1.3 leaves it: everything filled, then taken back to 9.
    final old = MirrorDatabase(NativeDatabase(File(path)));
    await seedLibrary(old);
    await old.saveBookmarks('bone-1', [_mark('bone-1', 3, note: 'the map')]);
    await old.saveBookmarks('saga-2', [_mark('saga-2', 0), _mark('saga-2', 9)]);
    await old.upsertQueueLocal(ReadingQueue(
        id: 'q',
        name: 'Weekend',
        seriesIds: const ['bone', 'akira'],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026)));
    await old.close();

    final raw = sqlite3.sqlite3.open(path);
    raw.execute("INSERT INTO sync_state (key, value) "
        "VALUES ('last_server_time', '99'); "
        'DROP TABLE reading_list_rows; '
        'DROP TABLE reading_list_item_rows; PRAGMA user_version = 9;');
    // Really what version 9 had, not only what is left of 10.
    final reference = sqlite3.sqlite3.openInMemory()..execute(_v9);
    for (final t in ['series_rows', 'issue_rows', 'progress_rows']) {
      List<String> columns(sqlite3.Database d) => [
            for (final c in d.select("SELECT * FROM pragma_table_info('$t')"))
              '${c['name']} ${c['type']} ${c['notnull']} ${c['pk']}',
          ];
      expect(columns(raw), columns(reference), reason: t);
    }
    reference.close();
    final before = _everything(raw);
    raw.close();
    expect(before.keys, isNot(contains('reading_list_rows')));
    for (final e in before.entries) {
      if (!const {'panel_rows'}.contains(e.key)) expect(e.value, isNotEmpty, reason: e.key);
    }

    final now = MirrorDatabase(NativeDatabase(File(path)));
    expect(await now.watchReadingLists().first, isEmpty);
    expect((await now.watchBookmarks().first).map((m) => m.comic.title),
        ['Bone #1', 'Saga #2', 'Saga #2']);
    expect(await now.watchLibrary().first, hasLength(4));
    await now.close();

    final after = sqlite3.sqlite3.open(path);
    expect(after.select('PRAGMA user_version').single.values.single, 10);
    final kept = _everything(after);
    after.close();
    expect(kept.remove('reading_list_rows'), isEmpty);
    expect(kept.remove('reading_list_item_rows'), isEmpty);
    expect(kept, before);

    // Opened once more, it doesn't update again.
    final again = MirrorDatabase(NativeDatabase(File(path)));
    await again.createReadingList('l', 'Kept');
    await again.close();
    final last = MirrorDatabase(NativeDatabase(File(path)));
    expect((await last.watchReadingLists().first).single.name, 'Kept');
    await last.close();
  });

  group('a library', () {
    late MirrorDatabase db;
    setUp(() async {
      db = MirrorDatabase(NativeDatabase.memory());
      await seedLibrary(db);
    });
    tearDown(() => db.close());

    Future<List<String>> ids(String list) async => [
          for (final c in (await db.watchReadingLists().first)
              .firstWhere((l) => l.id == list)
              .comics)
            c.issue.id,
        ];

    test('a list mixes series, in its own order, with how far each is',
        () async {
      await db.createReadingList('a', 'Crossover');
      await db.createReadingList('b', 'Empty');
      await db.editReadingList('a', (_) => ['saga-2', 'bone-1', 'akira-2']);
      final lists = await db.watchReadingLists().first;
      expect(lists.map((l) => l.name), ['Crossover', 'Empty']);
      expect(lists.first.comics.map((c) => c.title),
          ['Saga #2', 'Bone #1', 'Akira #2']);
      expect(lists.first.comics[1].issue.currentPage, 5);
      expect(lists.first.next!.issue.id, 'bone-1');
      expect(lists.last.comics, isEmpty);

      await db.orderReadingLists(['b', 'a']);
      await db.renameReadingList('b', 'Later');
      expect((await db.watchReadingLists().first).map((l) => l.name),
          ['Later', 'Crossover']);
      await db.deleteReadingList('a');
      expect(await db.readingListComicIds('a'), isEmpty);
    });

    test('a comic gone from the library hides, and is back when it is',
        () async {
      await db.createReadingList('a', 'Crossover');
      await db.editReadingList('a', (_) => ['bone-1', 'saga-1']);
      await db.saveBookmarks('bone-1', [_mark('bone-1', 2)]);
      await db.applySync(const SyncResponse(
          serverTime: 9,
          series: [],
          progress: [],
          seriesIds: ['saga'],
          progressIds: ['saga-1']));
      expect(await ids('a'), ['saga-1']);
      expect(await db.watchBookmarks().first, isEmpty);
      await seedLibrary(db);
      expect(await ids('a'), ['bone-1', 'saga-1']);
      expect(await db.watchBookmarks().first, hasLength(1));
    });

    test('bookmarks: newest first, a note, taken away and put back', () async {
      await db.saveBookmarks('bone-1', [_mark('bone-1', 2, day: 3)]);
      await db.saveBookmarks('saga-1', [_mark('saga-1', 7, day: 4)]);
      Future<List<String>> pages() async => [
            for (final m in await db.watchBookmarks().first)
              '${m.bookmark.comicId} ${m.bookmark.pageNum} ${m.bookmark.note}',
          ];
      expect(await pages(), ['saga-1 7 null', 'bone-1 2 null']);
      await db.setBookmarkNote('bone-1', 2, 'the map');
      final bone = (await db.watchBookmarks().first).last.bookmark;
      await db.removeBookmark('bone-1', 2);
      expect(await pages(), ['saga-1 7 null']);
      await db.addBookmark(bone);
      expect(await pages(), ['saga-1 7 null', 'bone-1 2 the map']);
      await db.removeBookmarksIn(['saga-1', 'saga-2']);
      expect(await pages(), ['bone-1 2 the map']);
    });
  });
}
