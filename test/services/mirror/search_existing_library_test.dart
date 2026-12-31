// Search on a library that was on the device before search could look inside
// comics: nothing to fill, nothing lost.
import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/services/library_search.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

/// The tables as 1.1.1, 1.2 and 1.3 made them (version 9).
const _v9 = '''
CREATE TABLE "series_rows" ("id" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "cover_synced_at" TEXT NULL, "payload" TEXT NOT NULL, PRIMARY KEY ("id"));
CREATE TABLE "issue_rows" ("id" TEXT NOT NULL, "series_id" TEXT NOT NULL, "position" INTEGER NOT NULL, "payload" TEXT NOT NULL, PRIMARY KEY ("id"));
CREATE TABLE "progress_rows" ("comic_id" TEXT NOT NULL, "current_page" INTEGER NOT NULL, "total_pages" INTEGER NOT NULL, "updated_at" TEXT NOT NULL, "chapters" TEXT NULL, PRIMARY KEY ("comic_id"));
CREATE TABLE "sync_state" ("key" TEXT NOT NULL, "value" TEXT NOT NULL, PRIMARY KEY ("key"));
CREATE TABLE "queue_rows" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "icon" TEXT NOT NULL DEFAULT 'bookmark', "color" TEXT NOT NULL DEFAULT '#FFB74D', "position" INTEGER NOT NULL DEFAULT 0, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, PRIMARY KEY ("id"));
CREATE TABLE "queue_item_rows" ("queue_id" TEXT NOT NULL, "series_id" TEXT NOT NULL, "position" INTEGER NOT NULL, PRIMARY KEY ("queue_id", "series_id"));
CREATE TABLE "arc_rows" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "image_url" TEXT NOT NULL DEFAULT '', "self_contained" INTEGER NULL, "total" INTEGER NOT NULL DEFAULT 0, "source" TEXT NOT NULL DEFAULT 'mylar', "publisher" TEXT NOT NULL DEFAULT '', "start_year" INTEGER NOT NULL DEFAULT 0, "end_year" INTEGER NOT NULL DEFAULT 0, "description" TEXT NOT NULL DEFAULT '', PRIMARY KEY ("id"));
CREATE TABLE "arc_item_rows" ("arc_id" TEXT NOT NULL, "issue_id" TEXT NOT NULL, "position" INTEGER NOT NULL, PRIMARY KEY ("arc_id", "issue_id"));
CREATE TABLE "panel_rows" ("comic_id" TEXT NOT NULL, "page" INTEGER NOT NULL, "model" TEXT NOT NULL, "width" INTEGER NOT NULL, "height" INTEGER NOT NULL, "panels" TEXT NOT NULL, PRIMARY KEY ("comic_id", "page"));
CREATE TABLE "bookmark_rows" ("comic_id" TEXT NOT NULL, "page_num" INTEGER NOT NULL, "note" TEXT NULL, "created_at" TEXT NOT NULL, PRIMARY KEY ("comic_id", "page_num"));
CREATE INDEX idx_issue_series ON issue_rows (series_id);
CREATE INDEX idx_queue_item_queue ON queue_item_rows (queue_id);
CREATE INDEX idx_arc_item_arc ON arc_item_rows (arc_id);
PRAGMA user_version = 9;
''';

const _tables = [
  'series_rows', 'issue_rows', 'progress_rows', 'sync_state', 'queue_rows', //
  'queue_item_rows', 'arc_rows', 'arc_item_rows', 'panel_rows', 'bookmark_rows',
];

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('search_existing'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Map<String, List<Map<String, Object?>>> dump(String path) {
    final raw = sqlite3.sqlite3.open(path);
    final all = {
      for (final t in _tables)
        t: [for (final r in raw.select('SELECT * FROM $t')) {...r}],
    };
    raw.close();
    return all;
  }

  test('a library from before is searched as it is, and keeps every row',
      () async {
    final path = '${tmp.path}/mirror.sqlite';
    final raw = sqlite3.sqlite3.open(path)..execute(_v9);
    final series = {'id': 's', 'name': 'Moth', 'issue_count': 2};
    raw.execute("INSERT INTO series_rows (id, updated_at, payload) VALUES ('s', '2026-01-01T00:00:00Z', ?)",
        [jsonEncode(series)]);
    for (final (i, issue) in [
      {'id': 'a', 'name': 'Moth 1.cbz', 'number': '1', 'title': 'The Lamp', 'writer': 'Ines Calder'},
      // No details at all, as from a cloud or an old import.
      {'id': 'b', 'name': 'Moth 2.cbz', 'number': null},
    ].indexed) {
      raw.execute("INSERT INTO issue_rows (id, series_id, position, payload) VALUES (?, 's', ?, ?)",
          [issue['id'], i, jsonEncode(issue)]);
    }
    raw
      ..execute("INSERT INTO progress_rows (comic_id, current_page, total_pages, updated_at) VALUES ('a', 5, 20, '2026-01-02T00:00:00Z')")
      ..execute("INSERT INTO sync_state VALUES ('last_server_time', '99')")
      ..execute("INSERT INTO queue_rows (id, name, created_at, updated_at) VALUES ('q', 'October', '', '')")
      ..execute("INSERT INTO queue_item_rows VALUES ('q', 's', 0)")
      ..execute("INSERT INTO arc_rows (id, name) VALUES ('r', 'Arc')")
      ..execute("INSERT INTO arc_item_rows VALUES ('r', 'a', 0)")
      ..execute("INSERT INTO panel_rows VALUES ('a', 0, 'm', 1, 1, '[]')")
      ..execute("INSERT INTO bookmark_rows VALUES ('a', 3, 'here', '2026-01-02T00:00:00Z')")
      ..close();
    final before = dump(path);
    expect(before.values.every((rows) => rows.isNotEmpty), true);

    final db = MirrorDatabase(NativeDatabase(File(path)));
    final search = LibrarySearch(
        [for (final m in await db.watchLibrary().first) m.series],
        IssueIndex(await db.watchIssueTexts().first));
    expect(search.find('moth').seriesIds, {'s'});
    for (final q in ['lamp', 'calder', 'moth 1']) {
      expect(search.find(q).issues.single.id, 'a', reason: q);
    }
    expect((await db.watchSeriesDetail('s').first)!.issues, hasLength(2));
    await db.close();

    expect(dump(path), before);
  });

  test('30,000 comics', () async {
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.batch((b) {
      for (var s = 0; s < 1500; s++) {
        b.insert(db.seriesRows, SeriesRowsCompanion.insert(
            id: 's$s', updatedAt: '', payload: jsonEncode({'id': 's$s', 'name': 'Series $s'})));
        for (var i = 0; i < 20; i++) {
          b.insert(db.issueRows, IssueRowsCompanion.insert(
              id: '$s-$i', seriesId: 's$s', position: i,
              payload: jsonEncode({
                'id': '$s-$i', 'name': 'Series $s $i.cbz', 'number': '$i',
                'title': s == 700 && i == 7 ? 'The Needle' : 'Part $i of $s',
                'writer': 'Writer ${s % 300}, Other Person',
              })));
        }
      }
    });
    final series = <Series>[
      for (final m in await db.watchLibrary().first) m.series
    ];
    final search =
        LibrarySearch(
        series, await IssueIndex.of(await db.watchIssueTexts().first));
    expect(search.find('needle').issues.single.id, '700-7');
    expect(search.find('neelde').issues.single.id, '700-7');
    final watch = Stopwatch()..start();
    for (final q in ['s', 'se', 'series 9', 'needle', 'other person']) {
      search.find(q);
    }
    // Far more than it takes (some 80 ms here), for a busy machine.
    expect(watch.elapsedMilliseconds, lessThan(3000));
  });
}
