import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../config/platform.dart';

import '../../models/arc.dart';
import '../../models/bookmark.dart';
import '../../models/reading_list.dart';
import '../../models/reading_progress.dart';
import '../../models/reading_queue.dart';
import '../../models/series.dart';
import '../../models/sync_response.dart';
import '../library_search.dart' show IssueText;
import '../reading_order.dart';

part 'mirror_database.g.dart';

/// One mirrored series row. `payload` is the full server JSON object
/// (minus `issues`), so `Series.fromJson` keeps working unchanged.
class SeriesRows extends Table {
  TextColumn get id => text()();
  TextColumn get updatedAt => text()(); // RFC3339 UTC, from the server
  TextColumn get coverSyncedAt => text().nullable()(); // updatedAt at last cover download
  TextColumn get payload => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_issue_series', columns: {#seriesId})
class IssueRows extends Table {
  TextColumn get id => text()();
  TextColumn get seriesId => text()();
  IntColumn get position => integer()();
  TextColumn get payload => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class ProgressRows extends Table {
  TextColumn get comicId => text()();
  IntColumn get currentPage => integer()();
  IntColumn get totalPages => integer()();
  TextColumn get updatedAt => text()(); // RFC3339 UTC
  TextColumn get chapters => text().nullable()(); // JSON-encoded List<Chapter>

  @override
  Set<Column> get primaryKey => {comicId};
}

class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

class QueueRows extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get icon => text().withDefault(const Constant('bookmark'))();
  TextColumn get color => text().withDefault(const Constant('#FFB74D'))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get createdAt => text()(); // RFC3339 UTC
  TextColumn get updatedAt => text()(); // RFC3339 UTC

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_queue_item_queue', columns: {#queueId})
class QueueItemRows extends Table {
  TextColumn get queueId => text()();
  TextColumn get seriesId => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {queueId, seriesId};
}

class ArcRows extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get imageUrl => text().withDefault(const Constant(''))();
  IntColumn get selfContained => integer().nullable()(); // 0/1/null
  IntColumn get total => integer().withDefault(const Constant(0))();
  TextColumn get source => text().withDefault(const Constant('mylar'))();
  TextColumn get publisher => text().withDefault(const Constant(''))();
  IntColumn get startYear => integer().withDefault(const Constant(0))();
  IntColumn get endYear => integer().withDefault(const Constant(0))();
  TextColumn get description => text().withDefault(const Constant(''))();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_arc_item_arc', columns: {#arcId})
class ArcItemRows extends Table {
  TextColumn get arcId => text()();
  TextColumn get issueId => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {arcId, issueId};
}

/// Panel boxes detected on the device (panel_detector.dart) for pages with no
/// server sidecar. Rows from another [model] are stale and get redone.
/// ponytail: rows outlive a comic pruned from the source; a few KB each.
class PanelRows extends Table {
  TextColumn get comicId => text()();
  IntColumn get page => integer()();
  TextColumn get model => text()();
  IntColumn get width => integer()();
  IntColumn get height => integer()();

  /// JSON `[[left, top, right, bottom], ...]` in page pixels, reading order.
  TextColumn get panels => text()();

  @override
  Set<Column> get primaryKey => {comicId, page};
}

/// Reader bookmarks. Local is the source of truth: no server returns them, and
/// Komga and Kavita have nowhere to keep them.
class BookmarkRows extends Table {
  TextColumn get comicId => text()();
  IntColumn get pageNum => integer()();
  TextColumn get note => text().nullable()();
  TextColumn get createdAt => text()();

  @override
  Set<Column> get primaryKey => {comicId, pageNum};
}

/// Reading lists: single comics, of any series, in the reader's own order.
/// On this device only, like bookmarks: no server knows them, so no sync
/// touches these two tables. A comic that has left the library keeps its row
/// and shows again once it is back.
class ReadingListRows extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get position => integer().withDefault(const Constant(0))();
  TextColumn get createdAt => text()(); // RFC3339 UTC
  TextColumn get updatedAt => text()(); // RFC3339 UTC

  @override
  Set<Column> get primaryKey => {id};
}

class ReadingListItemRows extends Table {
  TextColumn get listId => text()();
  TextColumn get comicId => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {listId, comicId};
}

/// A series plus progress-derived aggregates the Series payload can't carry.
class MirrorSeries {
  final Series series;
  final DateTime? lastReadAt;

  /// First issue (by position) that isn't completed, or null when every
  /// issue is read. Used by the creator page's "read next" action.
  final String? nextUnreadIssueId;

  const MirrorSeries({
    required this.series,
    this.lastReadAt,
    this.nextUnreadIssueId,
  });
}

/// RFC3339 UTC, second resolution — matches the server's timestamp format so
/// local and pulled timestamps sort consistently as text.
String serverTimestamp(DateTime t) {
  final u = t.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}'
      'T${two(u.hour)}:${two(u.minute)}:${two(u.second)}Z';
}

@DriftDatabase(tables: [
  SeriesRows, IssueRows, ProgressRows, SyncState, QueueRows, QueueItemRows,
  ArcRows, ArcItemRows, PanelRows, BookmarkRows, ReadingListRows,
  ReadingListItemRows,
])
class MirrorDatabase extends _$MirrorDatabase {
  MirrorDatabase(super.e);

  factory MirrorDatabase.open(String sourceId) =>
      MirrorDatabase(driftDatabase(
          name: 'mirror_$sourceId',
          // drift_flutter defaults to the documents directory (~/Documents on the Mac).
          native: const DriftNativeOptions(databaseDirectory: appDataDirectory)));

  @override
  int get schemaVersion => 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(queueRows);
            await m.createTable(queueItemRows);
          }
          if (from < 3) {
            await m.addColumn(progressRows, progressRows.chapters);
          }
          if (from < 4) {
            await m.createTable(arcRows);
            await m.createTable(arcItemRows);
          }
          if (from < 5) {
            // created_at now rides in the series payload. Reset the watermark so
            // the next sync re-pulls every series (since=0) and backfills it;
            // otherwise untouched series keep the updatedAt fallback forever.
            await (delete(syncState)
                  ..where((t) => t.key.equals('last_server_time')))
                .go();
          }
          if (from < 6) {
            // Arc rows gain source/publisher/years. Reset the watermark (same
            // reasoning as the from < 5 step) so every arc re-pulls and
            // backfills the new columns instead of sitting at their defaults.
            // Skip the addColumns for from < 4: the from < 4 step above just
            // created arc_rows from the *current* table definition, which
            // already has these columns — adding them again would fail with
            // "duplicate column".
            if (from >= 4) {
              await m.addColumn(arcRows, arcRows.source);
              await m.addColumn(arcRows, arcRows.publisher);
              await m.addColumn(arcRows, arcRows.startYear);
              await m.addColumn(arcRows, arcRows.endYear);
            }
            await (delete(syncState)
                  ..where((t) => t.key.equals('last_server_time')))
                .go();
          }
          if (from < 7) {
            // Arc rows gain description. Same from >= 4 guard and watermark
            // reset as the from < 6 step.
            if (from >= 4) {
              await m.addColumn(arcRows, arcRows.description);
            }
            await (delete(syncState)
                  ..where((t) => t.key.equals('last_server_time')))
                .go();
          }
          if (from < 8) {
            await m.createTable(panelRows);
          }
          if (from < 9) {
            await m.createTable(bookmarkRows);
          }
          if (from < 10) {
            await m.createTable(readingListRows);
            await m.createTable(readingListItemRows);
          }
        },
      );

  Future<PanelRow?> panelsFor(String comicId, int page, String model) =>
      (select(panelRows)
            ..where((t) => t.comicId.equals(comicId) & t.page.equals(page) & t.model.equals(model)))
          .getSingleOrNull();

  Future<void> savePanels(PanelRow row) => into(panelRows).insertOnConflictUpdate(row);

  Future<List<Bookmark>> bookmarksFor(String comicId) async {
    final rows = await (select(bookmarkRows)
          ..where((t) => t.comicId.equals(comicId))
          ..orderBy([(t) => OrderingTerm(expression: t.pageNum)]))
        .get();
    return [
      for (final r in rows)
        Bookmark(
          id: '',
          comicId: r.comicId,
          pageNum: r.pageNum,
          note: r.note,
          createdAt: DateTime.tryParse(r.createdAt) ?? DateTime.now(),
        ),
    ];
  }

  /// Replaces the comic's bookmark set with [bookmarks].
  Future<void> saveBookmarks(String comicId, List<Bookmark> bookmarks) =>
      transaction(() async {
        await (delete(bookmarkRows)..where((t) => t.comicId.equals(comicId)))
            .go();
        for (final b in bookmarks) {
          await into(bookmarkRows).insertOnConflictUpdate(
              BookmarkRowsCompanion.insert(
            comicId: comicId,
            pageNum: b.pageNum,
            note: Value(b.note),
            createdAt: b.createdAt.toUtc().toIso8601String(),
          ));
        }
      });

  /// Every bookmark in a comic the library has now, newest first. The caller
  /// leaves out what is locked ([MarkedPage.series] says which that is).
  Stream<List<MarkedPage>> watchBookmarks() => customSelect('''
      SELECT b.comic_id AS comic_id, b.page_num AS page_num, b.note AS note,
             b.created_at AS created_at, $_comicColumns
      FROM bookmark_rows b
      JOIN issue_rows i ON i.id = b.comic_id
      JOIN series_rows s ON s.id = i.series_id
      LEFT JOIN progress_rows p ON p.comic_id = i.id
      ORDER BY b.created_at DESC, b.comic_id, b.page_num
    ''', readsFrom: {bookmarkRows, issueRows, seriesRows, progressRows})
          .watch()
          .map((rows) {
        final series = <String, Series>{};
        return [
          for (final r in rows)
            MarkedPage(
              bookmark: Bookmark(
                id: '',
                comicId: r.read<String>('comic_id'),
                pageNum: r.read<int>('page_num'),
                note: r.read<String?>('note'),
                createdAt: DateTime.tryParse(r.read<String>('created_at')) ??
                    DateTime.now(),
              ),
              comic: _listedComic(r, series),
            ),
        ];
      });

  Future<void> setBookmarkNote(String comicId, int page, String? note) =>
      (update(bookmarkRows)
            ..where((t) => t.comicId.equals(comicId) & t.pageNum.equals(page)))
          .write(BookmarkRowsCompanion(note: Value(note)));

  Future<void> addBookmark(Bookmark b) =>
      into(bookmarkRows).insertOnConflictUpdate(BookmarkRowsCompanion.insert(
        comicId: b.comicId,
        pageNum: b.pageNum,
        note: Value(b.note),
        createdAt: b.createdAt.toUtc().toIso8601String(),
      ));

  Future<void> removeBookmark(String comicId, int page) =>
      (delete(bookmarkRows)
            ..where((t) => t.comicId.equals(comicId) & t.pageNum.equals(page)))
          .go();

  Future<void> removeBookmarksIn(Iterable<String> comicIds) =>
      (delete(bookmarkRows)..where((t) => t.comicId.isIn(comicIds))).go();

  /// What [_listedComic] reads.
  static const _comicColumns = '''
             i.payload AS issue_payload, s.payload AS series_payload,
             p.current_page AS current_page, p.total_pages AS total_pages''';

  /// A comic with its series, which [seen] keeps: many comics share one.
  static ListedComic _listedComic(QueryRow r, Map<String, Series> seen) {
    final m =
        jsonDecode(r.read<String>('issue_payload')) as Map<String, dynamic>;
    final raw = r.read<String>('series_payload');
    final series = seen[raw] ??=
        Series.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    final at = r.read<int?>('current_page'), of = r.read<int?>('total_pages');
    m['series_id'] = series.id;
    m['series_name'] = series.name;
    if (at != null && of != null) {
      m['current_page'] = at;
      m['total_pages'] = of;
      m['status'] = of > 0 && at >= of
          ? 'completed'
          : at > 0
              ? 'in_progress'
              : 'unread';
    } else {
      m['status'] = 'unread';
      m.remove('current_page');
    }
    return ListedComic(issue: SeriesIssue.fromJson(m), series: series);
  }

  /// Every reading list in order, each with the comics the library has now.
  /// The caller leaves out what is locked.
  Stream<List<ReadingList>> watchReadingLists() => customSelect('''
      SELECT l.id AS id, l.name AS name, l.position AS l_pos, $_comicColumns
      FROM reading_list_rows l
      LEFT JOIN reading_list_item_rows li ON li.list_id = l.id
      LEFT JOIN issue_rows i ON i.id = li.comic_id
      LEFT JOIN series_rows s ON s.id = i.series_id
      LEFT JOIN progress_rows p ON p.comic_id = i.id
      ORDER BY l.position, l.created_at, l.id, li.position
    ''', readsFrom: {
        readingListRows,
        readingListItemRows,
        issueRows,
        seriesRows,
        progressRows
      }).watch().map((rows) {
        final series = <String, Series>{};
        final names = <String, String>{};
        final comics = <String, List<ListedComic>>{};
        for (final r in rows) {
          final id = r.read<String>('id');
          names[id] = r.read<String>('name');
          final inIt = comics[id] ??= [];
          if (r.read<String?>('series_payload') != null) {
            inIt.add(_listedComic(r, series));
          }
        }
        return [
          for (final e in names.entries)
            ReadingList(id: e.key, name: e.value, comics: comics[e.key]!),
        ];
      });

  Future<void> createReadingList(String id, String name) =>
      transaction(() async {
        final last = await customSelect(
                'SELECT MAX(position) AS last FROM reading_list_rows')
            .getSingle();
        final now = serverTimestamp(DateTime.now());
        await into(readingListRows).insert(ReadingListRowsCompanion.insert(
          id: id,
          name: name,
          position: Value((last.read<int?>('last') ?? -1) + 1),
          createdAt: now,
          updatedAt: now,
        ));
      });

  Future<void> renameReadingList(String id, String name) =>
      (update(readingListRows)..where((t) => t.id.equals(id))).write(
          ReadingListRowsCompanion(
              name: Value(name),
              updatedAt: Value(serverTimestamp(DateTime.now()))));

  Future<void> deleteReadingList(String id) => transaction(() async {
        await (delete(readingListItemRows)..where((t) => t.listId.equals(id)))
            .go();
        await (delete(readingListRows)..where((t) => t.id.equals(id))).go();
      });

  /// Saves the order of the lists themselves.
  Future<void> orderReadingLists(List<String> ids) => transaction(() async {
        for (final (i, id) in ids.indexed) {
          await (update(readingListRows)..where((t) => t.id.equals(id)))
              .write(ReadingListRowsCompanion(position: Value(i)));
        }
      });

  /// Everything in a list by id, also what is locked or gone from the library.
  Future<List<String>> readingListComicIds(String listId) async => [
        for (final r in await (select(readingListItemRows)
              ..where((t) => t.listId.equals(listId))
              ..orderBy([(t) => OrderingTerm(expression: t.position)]))
            .get())
          r.comicId,
      ];

  /// Changes what is in a list: [change] gets everything in it.
  Future<void> editReadingList(
          String listId, List<String> Function(List<String> all) change) =>
      transaction(() async {
        final list = await (select(readingListRows)
              ..where((t) => t.id.equals(listId)))
            .getSingleOrNull();
        if (list == null) return; // deleted meanwhile
        final ids = change(await readingListComicIds(listId));
        await (delete(readingListItemRows)
              ..where((t) => t.listId.equals(listId)))
            .go();
        await batch((b) => b.insertAll(readingListItemRows, [
              for (final (i, id) in ids.toSet().indexed)
                ReadingListItemRowsCompanion.insert(
                    listId: listId, comicId: id, position: i),
            ]));
        await (update(readingListRows)..where((t) => t.id.equals(listId)))
            .write(ReadingListRowsCompanion(
                updatedAt: Value(serverTimestamp(DateTime.now()))));
      });

  /// Applies a /sync delta inside one transaction: upsert changed series
  /// (replacing their issue lists), upsert pulled progress, then prune
  /// anything absent from the full ID lists. Progress rows whose comic_id is
  /// in [protectedComicIds] (= still queued in the outbox) are never touched.
  /// Issue payload rows whose comic_id is in [protectedComicIds] are also
  /// skipped (covers queued comic_metadata edits). Series payload upserts for
  /// series IDs in [protectedSeriesIds] are skipped entirely, though their
  /// issues and progress rows are still processed normally.
  Future<void> applySync(SyncResponse resp,
      {Set<String> protectedComicIds = const {},
      Set<String> protectedQueueIds = const {},
      Set<String> protectedSeriesIds = const {}}) async {
    await transaction(() async {
      for (final s in resp.series) {
        await _upsertSeriesFromMap(s,
            protectedComicIds: protectedComicIds,
            protectedSeriesIds: protectedSeriesIds);
      }

      final restored = await _restored();
      for (final p in resp.progress) {
        final comicId = p['comic_id'] as String;
        if (protectedComicIds.contains(comicId)) continue;
        // No `chapters` key (Komga keeps none) means "leave ours alone".
        final chapters = p.containsKey('chapters')
            ? Value(jsonEncode(p['chapters'] ?? []))
            : const Value<String>.absent();
        final page = p['current_page'] as int? ?? 0;
        final pages = p['total_pages'] as int? ?? 0;
        var updatedAt = p['updated_at'] as String? ?? '';
        if (restored[comicId] case (final was, final of, final at)) {
          if (was == page && of == pages) {
            updatedAt = at;
          } else {
            await _forgetRestored(comicId);
          }
        }
        await into(progressRows).insert(
          ProgressRowsCompanion.insert(
            comicId: comicId,
            currentPage: page,
            totalPages: pages,
            updatedAt: updatedAt,
            chapters: chapters.present ? chapters : const Value('[]'),
          ),
          onConflict: DoUpdate((_) => ProgressRowsCompanion(
                currentPage: Value(page),
                totalPages: Value(pages),
                updatedAt: Value(updatedAt),
                chapters: chapters,
              )),
        );
      }

      for (final q in resp.queues) {
        final id = q['id'] as String;
        final seriesIds =
            (q['series_ids'] as List<dynamic>? ?? []).cast<String>();
        await into(queueRows).insert(
          QueueRowsCompanion.insert(
            id: id,
            name: q['name'] as String? ?? '',
            icon: Value(q['icon'] as String? ?? 'bookmark'),
            color: Value(q['color'] as String? ?? '#FFB74D'),
            position: Value(q['position'] as int? ?? 0),
            createdAt: q['created_at'] as String? ?? '',
            updatedAt: q['updated_at'] as String? ?? '',
          ),
          onConflict: DoUpdate(
            (old) => QueueRowsCompanion(
              name: Value(q['name'] as String? ?? ''),
              icon: Value(q['icon'] as String? ?? 'bookmark'),
              color: Value(q['color'] as String? ?? '#FFB74D'),
              position: Value(q['position'] as int? ?? 0),
              updatedAt: Value(q['updated_at'] as String? ?? ''),
            ),
          ),
        );
        await (delete(queueItemRows)..where((t) => t.queueId.equals(id))).go();
        var pos = 0;
        for (final sid in seriesIds) {
          await into(queueItemRows).insert(QueueItemRowsCompanion.insert(
            queueId: id,
            seriesId: sid,
            position: pos++,
          ));
        }
      }

      for (final a in resp.arcs) {
        final id = a['id'] as String;
        final issueIds =
            (a['issue_ids'] as List<dynamic>? ?? []).cast<String>();
        await into(arcRows).insert(
          ArcRowsCompanion.insert(
            id: id,
            name: a['name'] as String? ?? '',
            imageUrl: Value(a['image_url'] as String? ?? ''),
            selfContained: Value(a['self_contained'] == null
                ? null
                : ((a['self_contained'] as bool) ? 1 : 0)),
            total: Value(a['total'] as int? ?? 0),
            source: Value(a['source'] as String? ?? 'mylar'),
            publisher: Value(a['publisher'] as String? ?? ''),
            startYear: Value(a['start_year'] as int? ?? 0),
            endYear: Value(a['end_year'] as int? ?? 0),
            description: Value(a['description'] as String? ?? ''),
          ),
          onConflict: DoUpdate(
            (old) => ArcRowsCompanion(
              name: Value(a['name'] as String? ?? ''),
              imageUrl: Value(a['image_url'] as String? ?? ''),
              selfContained: Value(a['self_contained'] == null
                  ? null
                  : ((a['self_contained'] as bool) ? 1 : 0)),
              total: Value(a['total'] as int? ?? 0),
              source: Value(a['source'] as String? ?? 'mylar'),
              publisher: Value(a['publisher'] as String? ?? ''),
              startYear: Value(a['start_year'] as int? ?? 0),
              endYear: Value(a['end_year'] as int? ?? 0),
              description: Value(a['description'] as String? ?? ''),
            ),
          ),
        );
        await (delete(arcItemRows)..where((t) => t.arcId.equals(id))).go();
        var pos = 0;
        for (final iid in issueIds) {
          await into(arcItemRows).insert(ArcItemRowsCompanion.insert(
            arcId: id,
            issueId: iid,
            position: pos++,
          ));
        }
      }

      if (!resp.complete) return;
      await _keepOnly(seriesRows, seriesRows.id, resp.seriesIds);
      await _keepOnly(issueRows, issueRows.seriesId, resp.seriesIds);
      await _keepOnly(progressRows, progressRows.comicId,
          [...resp.progressIds, ...protectedComicIds]);

      // Komga has no queues or arcs: its empty id lists mean "none of
      // mine", not "delete yours".
      if (!resp.serverHasQueues) return;
      final keepQueueIds = [...resp.queueIds, ...protectedQueueIds];
      await _keepOnly(queueRows, queueRows.id, keepQueueIds);
      await _keepOnly(queueItemRows, queueItemRows.queueId, keepQueueIds);

      await _keepOnly(arcRows, arcRows.id, resp.arcIds);
      await _keepOnly(arcItemRows, arcItemRows.arcId, resp.arcIds);
    });
  }

  /// Deletes the rows of [table] whose [column] isn't one of [ids]. The ids go
  /// as one JSON value: `isNotIn` binds each on its own, and SQLite takes at
  /// most 32,766, so a bigger library failed every sync and stayed empty.
  Future<void> _keepOnly(TableInfo<Table, Object?> table,
          GeneratedColumn<String> column, List<String> ids) =>
      customUpdate(
        'DELETE FROM ${table.actualTableName} WHERE ${column.name} '
        'NOT IN (SELECT value FROM json_each(?))',
        variables: [Variable.withString(jsonEncode(ids))],
        updates: {table},
        updateKind: UpdateKind.delete,
      );

  /// The mirrored issues of [seriesIds].
  Future<Set<String>> comicIdsIn(Set<String> seriesIds) async {
    final rows = await (select(issueRows)
          ..where((t) => t.seriesId.isIn(seriesIds)))
        .get();
    return {for (final r in rows) r.id};
  }

  /// Every finished comic, with when its progress last changed.
  Future<Map<String, DateTime>> finishedComics() async {
    final rows = await (select(progressRows)
          ..where((t) =>
              t.totalPages.isBiggerThanValue(0) &
              t.currentPage.isBiggerOrEqual(t.totalPages)))
        .get();
    return {
      for (final r in rows)
        r.comicId: ?DateTime.tryParse(r.updatedAt),
    };
  }

  /// The series a mirrored issue belongs to, or null if it isn't mirrored.
  Future<String?> seriesIdForComic(String comicId) async {
    final row = await (select(issueRows)..where((t) => t.id.equals(comicId)))
        .getSingleOrNull();
    return row?.seriesId;
  }

  /// Inserts/updates one series row (+ its issue rows) from a raw server map
  /// (issues inline). Shared by [applySync]'s changed-set loop and
  /// [healMissingSeries]'s backfill. Must run inside a transaction.
  Future<void> _upsertSeriesFromMap(
    Map<String, dynamic> s, {
    required Set<String> protectedComicIds,
    required Set<String> protectedSeriesIds,
  }) async {
    final id = s['id'] as String;
    final issues =
        (s['issues'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    final payload = Map<String, dynamic>.of(s)..remove('issues');
    final updatedAt = s['updated_at'] as String? ?? '';

    // Skip series payload upsert if a series_metadata edit is still
    // queued — the local edit must not be overwritten by a stale pull.
    if (!protectedSeriesIds.contains(id)) {
      await into(seriesRows).insert(
        SeriesRowsCompanion.insert(
          id: id,
          updatedAt: updatedAt,
          payload: jsonEncode(payload),
        ),
        onConflict: DoUpdate(
          (old) => SeriesRowsCompanion(
            updatedAt: Value(updatedAt),
            payload: Value(jsonEncode(payload)),
          ),
        ),
      );
    }

    // Snapshot local payloads for protected issues BEFORE deleting rows.
    final Map<String, String> savedPayloads = {};
    if (protectedComicIds.isNotEmpty) {
      final protectedInSeries = issues
          .map((i) => i['id'] as String)
          .where(protectedComicIds.contains)
          .toList();
      if (protectedInSeries.isNotEmpty) {
        final rows = await (select(issueRows)
              ..where((t) => t.id.isIn(protectedInSeries)))
            .get();
        for (final r in rows) {
          savedPayloads[r.id] = r.payload;
        }
      }
    }

    await (delete(issueRows)..where((t) => t.seriesId.equals(id))).go();
    var position = 0;
    for (final issue in issues) {
      final issueId = issue['id'] as String;
      // If a comic_metadata edit is queued, re-insert with the locally
      // edited payload (not the stale server payload).
      final localPayload = savedPayloads[issueId];
      await into(issueRows).insert(
        IssueRowsCompanion.insert(
          id: issueId,
          seriesId: id,
          position: position++,
          payload: localPayload ?? jsonEncode(issue),
        ),
        mode: InsertMode.insertOrReplace,
      );
    }
  }

  /// All series-row primary keys currently in the mirror.
  Future<Set<String>> allSeriesIds() async {
    final rows =
        await (selectOnly(seriesRows)..addColumns([seriesRows.id])).get();
    return rows.map((r) => r.read(seriesRows.id)!).toSet();
  }

  /// Backfills series that exist on the server (present in the sync keep-list)
  /// but are absent from the mirror. Delta sync only inserts the *changed*
  /// set, so a series whose `updated_at` predates the watermark is never
  /// re-inserted and never pruned — it goes permanently missing until a full
  /// re-pull. This inserts the fetched rows without pruning. Caller supplies
  /// raw server maps (issues inline), e.g. from [ApiClient.fetchSeriesRaw].
  Future<void> healMissingSeries(List<Map<String, dynamic>> series) async {
    if (series.isEmpty) return;
    await transaction(() async {
      for (final s in series) {
        await _upsertSeriesFromMap(s,
            protectedComicIds: const {}, protectedSeriesIds: const {});
      }
    });
  }

  /// Local-first progress write (reader). Timestamp is client-now in server
  /// format; the authoritative server timestamp replaces it on the next pull.
  /// Pass [chapters] only to (re)write the chapter set. When omitted (null) the
  /// chapters column is left untouched, so a routine progress save can't wipe
  /// chapters written by a chapter mutation or the out-of-band accept path.
  Future<void> saveProgressLocal({
    required String comicId,
    required int currentPage,
    required int totalPages,
    List<Map<String, dynamic>>? chapters,
  }) =>
      transaction(() async {
        await _forgetRestored(comicId);
        await _saveProgress(
            comicId, currentPage, totalPages, serverTimestamp(DateTime.now()),
            chapters: chapters);
      });

  static String _restoredKey(String comicId) => 'restored_$comicId';

  /// Puts a comic back where it was, and when: its place on Read too. The
  /// server dates the page by when it is told, so [applySync] keeps this date
  /// for as long as the server has this page.
  Future<void> restoreProgressLocal({
    required String comicId,
    required int currentPage,
    required int totalPages,
    required String updatedAt,
  }) =>
      transaction(() async {
        await setSyncState(_restoredKey(comicId),
            jsonEncode([currentPage, totalPages, updatedAt]));
        await _saveProgress(comicId, currentPage, totalPages, updatedAt);
      });

  /// What [restoreProgressLocal] put back, by comic.
  Future<Map<String, (int page, int pages, String at)>> _restored() async {
    final prefix = _restoredKey('');
    final rows = await (select(syncState)
          ..where((t) => t.key.substr(1, prefix.length).equals(prefix)))
        .get();
    return {
      for (final r in rows)
        if (jsonDecode(r.value) case [final int page, final int pages, final String at])
          r.key.substring(prefix.length): (page, pages, at),
    };
  }

  Future<void> _forgetRestored(String comicId) =>
      (delete(syncState)..where((t) => t.key.equals(_restoredKey(comicId))))
          .go();

  Future<void> _saveProgress(
          String comicId, int currentPage, int totalPages, String updatedAt,
          {List<Map<String, dynamic>>? chapters}) =>
      into(progressRows).insertOnConflictUpdate(ProgressRowsCompanion.insert(
        comicId: comicId,
        currentPage: currentPage,
        totalPages: totalPages,
        updatedAt: updatedAt,
        chapters: chapters == null
            ? const Value.absent()
            : Value(jsonEncode(chapters)),
      ));

  /// The progress row for [comicId] as it changes (null while there is none).
  Stream<ReadingProgress?> watchComicProgress(String comicId) =>
      (select(progressRows)..where((t) => t.comicId.equals(comicId)))
          .watchSingleOrNull()
          // Drift re-emits on any write to the table, other comics too.
          .distinct((x, y) => x?.currentPage == y?.currentPage)
          .map((r) => r == null
              ? null
              : ReadingProgress(
                  comicId: r.comicId,
                  currentPage: r.currentPage,
                  totalPages: r.totalPages,
                  updatedAt: DateTime.tryParse(r.updatedAt),
                ));

  /// Local-first "unread": drop the issue's progress row. The next pull
  /// restores it if the server delete never landed.
  Future<void> deleteProgressLocal(String comicId) =>
      (delete(progressRows)..where((t) => t.comicId.equals(comicId))).go();

  /// Merges [changes] into the stored series payload JSON. Local-first
  /// metadata edits call this before the server PATCH so streams update
  /// immediately; the next sync pull overwrites with server truth.
  Future<void> updateSeriesPayloadLocal(
      String seriesId, Map<String, dynamic> changes) async {
    final row = await (select(seriesRows)
          ..where((t) => t.id.equals(seriesId)))
        .getSingleOrNull();
    if (row == null) return;
    final payload = jsonDecode(row.payload) as Map<String, dynamic>;
    payload.addAll(changes);
    await (update(seriesRows)..where((t) => t.id.equals(seriesId))).write(
      SeriesRowsCompanion(
        payload: Value(jsonEncode(payload)),
        updatedAt: Value(serverTimestamp(DateTime.now())),
      ),
    );
  }

  /// Same as [updateSeriesPayloadLocal] for a single issue row.
  Future<void> updateIssuePayloadLocal(
      String comicId, Map<String, dynamic> changes) async {
    final row = await (select(issueRows)
          ..where((t) => t.id.equals(comicId)))
        .getSingleOrNull();
    if (row == null) return;
    final payload = jsonDecode(row.payload) as Map<String, dynamic>;
    payload.addAll(changes);
    await (update(issueRows)..where((t) => t.id.equals(comicId))).write(
      IssueRowsCompanion(payload: Value(jsonEncode(payload))),
    );
  }

  /// Current progress + decoded chapters for [comicId], or null if no row.
  Future<
          ({
            int currentPage,
            int totalPages,
            String updatedAt,
            List<Map<String, dynamic>> chapters
          })?>
      progressForComic(String comicId) async {
    final row = await (select(progressRows)
          ..where((t) => t.comicId.equals(comicId)))
        .getSingleOrNull();
    if (row == null) return null;
    final raw = row.chapters;
    final chapters = (raw == null || raw.isEmpty)
        ? const <Map<String, dynamic>>[]
        : (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
    return (
      currentPage: row.currentPage,
      totalPages: row.totalPages,
      updatedAt: row.updatedAt,
      chapters: chapters,
    );
  }

  /// Decodes the stored chapters JSON for [comicId]; empty list if none.
  Future<List<Map<String, dynamic>>> chaptersForComic(String comicId) async {
    final row = await (select(progressRows)
          ..where((t) => t.comicId.equals(comicId)))
        .getSingleOrNull();
    final raw = row?.chapters;
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded.cast<Map<String, dynamic>>();
  }

  /// Series whose cover was never downloaded or is stale relative to the
  /// series' server updated_at.
  Future<List<SeriesRow>> listSeriesNeedingCovers() =>
      (select(seriesRows)
            ..where((t) =>
                t.coverSyncedAt.isNull() |
                t.coverSyncedAt.equalsExp(t.updatedAt).not()))
          .get();

  /// Series ids for the start-up rack, most relevant first: series with a
  /// comic in progress (most recently read first), then other series read
  /// before (most recently read first), then the newest added. The caller
  /// keeps the ones whose cover file is on the device.
  Future<List<String>> recentSeriesIds({int limit = 60}) async {
    final rows = await customSelect('''
      SELECT s.id AS id,
        MAX(CASE WHEN p.current_page < p.total_pages THEN p.updated_at END)
          AS reading_at,
        MAX(p.updated_at) AS read_at,
        COALESCE(json_extract(s.payload, '\$.created_at'), s.updated_at)
          AS added_at
      FROM series_rows s
      LEFT JOIN issue_rows i ON i.series_id = s.id
      LEFT JOIN progress_rows p ON p.comic_id = i.id
      GROUP BY s.id
      ORDER BY reading_at IS NULL, reading_at DESC,
               read_at IS NULL, read_at DESC,
               added_at DESC, s.id
      LIMIT ?
    ''', variables: [Variable.withInt(limit)],
        readsFrom: {seriesRows, issueRows, progressRows}).get();
    return [for (final r in rows) r.read<String>('id')];
  }

  Future<void> markCoverSynced(String seriesId, String updatedAt) =>
      (update(seriesRows)..where((t) => t.id.equals(seriesId)))
          .write(SeriesRowsCompanion(coverSyncedAt: Value(updatedAt)));

  Future<String?> getSyncState(String key) async {
    final row = await (select(syncState)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSyncState(String key, String value) =>
      into(syncState).insertOnConflictUpdate(
          SyncStateCompanion.insert(key: key, value: value));

  /// All mirrored series with progress-derived read counts and last-read
  /// timestamps. Single SQL statement so drift re-emits on any change to
  /// series, issues, or progress. Without [countAnnuals] a series' annuals
  /// are left out of its counts.
  Stream<List<MirrorSeries>> watchLibrary({bool countAnnuals = true}) {
    final query = customSelect('''
      SELECT s.payload AS payload,
        (SELECT COUNT(*) FROM issue_rows i
           JOIN progress_rows p ON p.comic_id = i.id
          WHERE i.series_id = s.id
            AND p.total_pages > 0
            AND p.current_page >= p.total_pages) AS read_count,
        EXISTS (SELECT 1 FROM issue_rows i
           JOIN progress_rows p ON p.comic_id = i.id
          WHERE i.series_id = s.id
            AND p.current_page > 0
            AND p.current_page < p.total_pages) AS started,
        (SELECT MAX(p.updated_at) FROM issue_rows i
           JOIN progress_rows p ON p.comic_id = i.id
          WHERE i.series_id = s.id) AS last_read_at,
        (SELECT i.id FROM issue_rows i
           LEFT JOIN progress_rows p ON p.comic_id = i.id
          WHERE i.series_id = s.id
            AND (p.comic_id IS NULL
                 OR p.total_pages = 0
                 OR p.current_page < p.total_pages)
          ORDER BY i.position LIMIT 1) AS next_unread_issue_id,
        -- Only where a payload mentions annuals: what puts them in order.
        CASE WHEN EXISTS (SELECT 1 FROM issue_rows i
                           WHERE i.series_id = s.id
                             AND instr(lower(i.payload), 'annual') > 0)
        THEN (SELECT json_group_array(json_object(
                'id', a.id,
                'name', json_extract(a.payload, '\$.name'),
                'format', json_extract(a.payload, '\$.format'),
                'cover_date', json_extract(a.payload, '\$.cover_date'),
                'read_after', json_extract(a.payload, '\$.read_after'),
                'annual', json_extract(a.payload, '\$.annual'),
                'at', a.current_page, 'of', a.total_pages))
              FROM (SELECT i.id, i.payload, p.current_page, p.total_pages
                      FROM issue_rows i
                      LEFT JOIN progress_rows p ON p.comic_id = i.id
                     WHERE i.series_id = s.id ORDER BY i.position) a)
        END AS issues
      FROM series_rows s
    ''', readsFrom: {seriesRows, issueRows, progressRows});
    return query.watch().map((rows) => rows.map((r) {
          final map =
              jsonDecode(r.read<String>('payload')) as Map<String, dynamic>;
          map['read_count'] = r.read<int>('read_count');
          map['started'] = r.read<bool>('started');
          final lastRead = r.read<String?>('last_read_at');
          var next = r.read<String?>('next_unread_issue_id');
          final issues = _withAnnuals(r.read<String?>('issues'));
          if (issues != null) {
            next = nextUnreadOf(issues)?.id;
            if (!countAnnuals) {
              int read(bool annual) => issues
                  .where((i) => i.annual == annual && i.status == 'completed')
                  .length;
              map['issue_count'] = issues.where((i) => !i.annual).length;
              map['read_count'] = read(false);
              map['uncounted_read'] = read(true);
            }
          }
          return MirrorSeries(
            series: Series.fromJson(map),
            lastReadAt: lastRead == null ? null : DateTime.tryParse(lastRead),
            nextUnreadIssueId: next,
          );
        }).toList());
  }

  /// The issues of a series that has annuals among them, from
  /// [watchLibrary]'s `issues` column; null for any other series.
  static List<SeriesIssue>? _withAnnuals(String? json) {
    if (json == null) return null;
    final issues = groupAnnuals([
      for (final i in (jsonDecode(json) as List).cast<Map<String, dynamic>>())
        SeriesIssue(
          id: i['id'] as String,
          name: i['name'] as String? ?? '',
          coverUrl: '',
          format: i['format'] as String?,
          coverDate: i['cover_date'] as String?,
          readAfter: i['read_after'] as String?,
          annual: i['annual'] == 1,
          status: switch ((i['at'], i['of'])) {
            (final int at, final int of) =>
              of > 0 && at >= of ? 'completed' : 'in_progress',
            _ => 'unread',
          },
        ),
    ]);
    return issues.any((i) => i.annual) ? issues : null;
  }

  /// Series detail with issue statuses derived from mirrored progress.
  /// Emits null when the series isn't in the mirror.
  Stream<SeriesDetail?> watchSeriesDetail(String seriesId,
      {bool countAnnuals = true}) {
    final query = customSelect('''
      SELECT s.payload AS series_payload,
             i.payload AS issue_payload,
             p.current_page AS current_page,
             p.total_pages AS total_pages
      FROM series_rows s
      LEFT JOIN issue_rows i ON i.series_id = s.id
      LEFT JOIN progress_rows p ON p.comic_id = i.id
      WHERE s.id = ?
      ORDER BY i.position
    ''', variables: [
      Variable.withString(seriesId)
    ], readsFrom: {
      seriesRows,
      issueRows,
      progressRows
    });
    return query.watch().map((rows) {
      if (rows.isEmpty) return null;
      final seriesMap =
          jsonDecode(rows.first.read<String>('series_payload'))
              as Map<String, dynamic>;
      final issues = <Map<String, dynamic>>[];
      var readCount = 0;
      for (final r in rows) {
        final issuePayload = r.read<String?>('issue_payload');
        if (issuePayload == null) continue;
        final m = jsonDecode(issuePayload) as Map<String, dynamic>;
        final cp = r.read<int?>('current_page');
        final tp = r.read<int?>('total_pages');
        if (cp != null && tp != null) {
          m['current_page'] = cp;
          m['total_pages'] = tp;
          m['status'] = (tp > 0 && cp >= tp) ? 'completed' : 'in_progress';
          if (m['status'] == 'completed') readCount++;
        } else {
          m['status'] = 'unread';
          m.remove('current_page');
          m.remove('total_pages');
        }
        issues.add(m);
      }
      seriesMap['issues'] = issues;
      seriesMap['read_count'] = readCount;
      return SeriesDetail.fromJson(seriesMap, countAnnuals: countAnnuals);
    });
  }

  /// What search looks in, for every issue. Read from the payloads, so there is
  /// no table to fill or keep in step. Locked series are in here too: give
  /// `LibrarySearch` only the series that may show.
  Stream<List<IssueText>> watchIssueTexts() => customSelect(
        "SELECT id, series_id, position, "
        "COALESCE(json_extract(payload, '\$.annual_number'), "
        "json_extract(payload, '\$.number')) AS number, "
        "json_extract(payload, '\$.title') AS title, "
        "json_extract(payload, '\$.name') AS name, "
        "json_extract(payload, '\$.writer') AS writer, "
        "json_extract(payload, '\$.penciller') AS penciller, "
        "json_extract(payload, '\$.own_series') AS own_series "
        "FROM issue_rows",
        readsFrom: {issueRows},
      ).watch().map((rows) => [
            for (final r in rows)
              IssueText(
                id: r.read<String>('id'),
                seriesId: r.read<String>('series_id'),
                position: r.read<int>('position'),
                number: r.read<String?>('number'),
                title: r.read<String?>('title'),
                name: r.read<String?>('name') ?? '',
                people: [
                  ?r.read<String?>('writer'),
                  ?r.read<String?>('penciller'),
                ].join(', '),
                ownSeries: r.read<String?>('own_series'),
              ),
          ]);

  /// Issue id → its synced cover path. Komga/Kavita paths carry the file's
  /// version, so a changed cover gets a new URL (and image-cache entry).
  Stream<Map<String, String>> watchIssueCoverPaths() => customSelect(
        "SELECT id, json_extract(payload, '\$.cover_url') AS cover_url "
        "FROM issue_rows WHERE json_extract(payload, '\$.cover_url') IS NOT NULL",
        readsFrom: {issueRows},
      ).watch().map((rows) => {
            for (final r in rows) r.read<String>('id'): r.read<String>('cover_url'),
          });

  /// In-progress comics, newest first — the "Continue Reading" shelf.
  /// [listedOnly] leaves out comics that aren't in the library: a cloud keeps
  /// the progress of one that is out of its folder for now.
  Stream<List<ReadingProgress>> watchReadingList({bool listedOnly = false}) {
    final query = customSelect('''
      SELECT p.comic_id AS comic_id, p.current_page AS current_page,
             p.total_pages AS total_pages, p.updated_at AS updated_at,
             i.series_id AS series_id,
             json_extract(i.payload, '\$.name') AS issue_name
      FROM progress_rows p
      LEFT JOIN issue_rows i ON i.id = p.comic_id
      WHERE p.current_page < p.total_pages
        ${listedOnly ? 'AND i.id IS NOT NULL' : ''}
      ORDER BY p.updated_at DESC
    ''', readsFrom: {progressRows, issueRows});
    return query.watch().map((rows) => rows
        .map((r) => ReadingProgress(
              comicId: r.read<String>('comic_id'),
              currentPage: r.read<int>('current_page'),
              totalPages: r.read<int>('total_pages'),
              updatedAt: DateTime.tryParse(r.read<String>('updated_at')),
              seriesId: r.read<String?>('series_id'),
              issueName: r.read<String?>('issue_name'),
            ))
        .toList());
  }

  /// All queues, ordered by queue position, each with ordered series ids.
  Stream<List<ReadingQueue>> watchQueues() {
    final query = customSelect('''
      SELECT q.id AS id, q.name AS name, q.icon AS icon, q.color AS color,
             q.position AS q_pos, q.created_at AS created_at, q.updated_at AS updated_at,
             qi.series_id AS series_id
      FROM queue_rows q
      LEFT JOIN queue_item_rows qi ON qi.queue_id = q.id
      ORDER BY q.position ASC, qi.position ASC
    ''', readsFrom: {queueRows, queueItemRows});
    return query.watch().map((rows) {
      final byId = <String, ReadingQueue>{};
      final order = <String>[];
      for (final r in rows) {
        final id = r.read<String>('id');
        if (!byId.containsKey(id)) {
          order.add(id);
          byId[id] = ReadingQueue(
            id: id,
            name: r.read<String>('name'),
            icon: r.read<String>('icon'),
            color: r.read<String>('color'),
            position: r.read<int>('q_pos'),
            seriesIds: const [],
            createdAt: DateTime.tryParse(r.read<String>('created_at')) ??
                DateTime.now(),
            updatedAt: DateTime.tryParse(r.read<String>('updated_at')) ??
                DateTime.now(),
          );
        }
        final sid = r.read<String?>('series_id');
        if (sid != null) {
          byId[id] = byId[id]!
              .copyWith(seriesIds: [...byId[id]!.seriesIds, sid]);
        }
      }
      return order.map((id) => byId[id]!).toList();
    });
  }

  /// All arcs with their present/total issue counts, read-derived progress,
  /// and a display cover. present = arc items whose issue is mirrored
  /// locally; total = the arc's issue count reported by Mylar; read =
  /// present items whose progress is completed; lastReadAt = the newest
  /// progress.updatedAt among the arc's members (null if none have
  /// progress); coverUrl = the arc's own image_url if set, else the
  /// cover_url from the lowest-position present item's issue payload, else
  /// ''. Issues of the [hidden] series don't count, and an arc that has only
  /// those is left out.
  Stream<List<Arc>> watchArcs({Set<String> hidden = const {}}) {
    final query = customSelect('''
      SELECT a.id AS id, a.name AS name, a.image_url AS image_url,
             a.self_contained AS self_contained, a.total AS total,
             a.source AS source, a.publisher AS publisher,
             a.start_year AS start_year, a.end_year AS end_year,
             a.description AS description,
             COUNT(i.id) AS present,
             EXISTS (SELECT 1 FROM arc_item_rows ai3
                JOIN issue_rows i3 ON i3.id = ai3.issue_id
               WHERE ai3.arc_id = a.id) AS has_any,
             SUM(CASE WHEN p.total_pages > 0 AND p.current_page >= p.total_pages
                      THEN 1 ELSE 0 END) AS read_count,
             MAX(p.updated_at) AS last_read_at,
             (SELECT i2.payload FROM arc_item_rows ai2
                JOIN issue_rows i2 ON i2.id = ai2.issue_id
               WHERE ai2.arc_id = a.id
                 AND i2.series_id NOT IN (SELECT value FROM json_each(?1))
               ORDER BY ai2.position ASC LIMIT 1) AS first_issue_payload
      FROM arc_rows a
      LEFT JOIN arc_item_rows ai ON ai.arc_id = a.id
      LEFT JOIN issue_rows i ON i.id = ai.issue_id
        AND i.series_id NOT IN (SELECT value FROM json_each(?1))
      LEFT JOIN progress_rows p ON p.comic_id = i.id
      GROUP BY a.id
      HAVING present > 0 OR NOT has_any
      ORDER BY (a.self_contained = 1) DESC, a.name ASC
    ''', variables: [
      Variable.withString(jsonEncode(hidden.toList()))
    ], readsFrom: {arcRows, arcItemRows, issueRows, progressRows});
    return query.watch().map((rows) => rows.map((r) {
          final sc = r.read<int?>('self_contained');
          final imageUrl = r.read<String>('image_url');
          final lastRead = r.read<String?>('last_read_at');
          String coverUrl = imageUrl;
          if (coverUrl.isEmpty) {
            final firstPayload = r.read<String?>('first_issue_payload');
            if (firstPayload != null) {
              try {
                final m = jsonDecode(firstPayload) as Map<String, dynamic>;
                coverUrl = m['cover_url'] as String? ?? '';
              } catch (_) {
                // Malformed issue payload: leave coverUrl at '' rather than
                // erroring the whole arcs stream.
              }
            }
          }
          return Arc(
            id: r.read<String>('id'),
            name: r.read<String>('name'),
            imageUrl: imageUrl,
            selfContained: sc == null ? null : sc != 0,
            total: r.read<int>('total'),
            present: r.read<int>('present'),
            source: r.read<String>('source'),
            publisher: r.read<String>('publisher'),
            startYear: r.read<int>('start_year'),
            endYear: r.read<int>('end_year'),
            read: r.read<int>('read_count'),
            coverUrl: coverUrl,
            lastReadAt: lastRead == null ? null : DateTime.tryParse(lastRead),
            description: r.read<String>('description'),
          );
        }).toList());
  }

  /// An arc's issues in reading order, as SeriesIssue (joined to progress so the
  /// reader opens at the right page). Only issues present in the mirror appear.
  ///
  /// NOTE: unlike the brief's assumed schema, `issue_rows` has no discrete
  /// `name`/`number`/`cover_url` columns — issue data lives in a JSON
  /// `payload` column (see [_upsertSeriesFromMap]), the same shape
  /// [watchSeriesDetail] decodes. This mirrors that pattern instead of
  /// selecting columns that don't exist. Status also uses 'completed' (not
  /// 'read') to match [SeriesIssue.status]'s convention used app-wide
  /// (issue_list_view.dart, issue_grid_view.dart, series_action_sheet.dart).
  Stream<List<SeriesIssue>> watchArcIssues(String arcId) {
    final query = customSelect('''
      SELECT i.payload AS issue_payload, i.series_id AS series_id,
             json_extract(s.payload, '\$.name') AS series_name,
             p.current_page AS current_page, p.total_pages AS total_pages
      FROM arc_item_rows ai
      JOIN issue_rows i ON i.id = ai.issue_id
      LEFT JOIN series_rows s ON s.id = i.series_id
      LEFT JOIN progress_rows p ON p.comic_id = i.id
      WHERE ai.arc_id = ?
      ORDER BY ai.position ASC
    ''', variables: [
      Variable.withString(arcId)
    ], readsFrom: {
      arcItemRows,
      issueRows,
      seriesRows,
      progressRows
    });
    return query.watch().map((rows) => rows.map((r) {
          final m = jsonDecode(r.read<String>('issue_payload'))
              as Map<String, dynamic>;
          m['series_id'] = r.read<String>('series_id');
          m['series_name'] = r.read<String?>('series_name');
          final cp = r.read<int?>('current_page');
          final tp = r.read<int?>('total_pages');
          if (cp != null && tp != null) {
            m['current_page'] = cp;
            m['total_pages'] = tp;
            // cp==0 with a progress row (e.g. total_pages recorded on open,
            // before any page turn) is still unread, not in_progress.
            m['status'] = (tp > 0 && cp >= tp)
                ? 'completed'
                : (cp > 0 ? 'in_progress' : 'unread');
          } else {
            m['status'] = 'unread';
            m.remove('current_page');
            m.remove('total_pages');
          }
          return SeriesIssue.fromJson(m);
        }).toList());
  }

  /// Every issue with its series id and name, for building a reading order
  /// (paste matching and the issue picker). Progress is not joined.
  Future<List<SeriesIssue>> allIssuesWithSeries() async {
    final rows = await customSelect('''
      SELECT i.payload AS issue_payload, i.series_id AS series_id,
             json_extract(s.payload, '\$.name') AS series_name
      FROM issue_rows i
      JOIN series_rows s ON s.id = i.series_id
      ORDER BY series_name, i.position
    ''', readsFrom: {issueRows, seriesRows}).get();
    return rows.map((r) {
      final m =
          jsonDecode(r.read<String>('issue_payload')) as Map<String, dynamic>;
      m['series_id'] = r.read<String>('series_id');
      m['series_name'] = r.read<String?>('series_name');
      m['status'] ??= 'unread';
      return SeriesIssue.fromJson(m);
    }).toList();
  }

  /// The issues in [ids] that the mirror has, by id, for naming what a
  /// reading session only gives the id of. Progress is not joined.
  Future<Map<String, SeriesIssue>> issuesByIds(Set<String> ids) async {
    final rows =
        await (select(issueRows)..where((t) => t.id.isIn(ids))).get();
    return {
      for (final r in rows)
        r.id: SeriesIssue.fromJson({
          ...jsonDecode(r.payload) as Map<String, dynamic>,
          'series_id': r.seriesId,
        }),
    };
  }

  /// Local-first queue write: replace the queue row and its ordered membership.
  Future<void> upsertQueueLocal(ReadingQueue q) async {
    await transaction(() async {
      await into(queueRows).insertOnConflictUpdate(QueueRowsCompanion.insert(
        id: q.id,
        name: q.name,
        icon: Value(q.icon),
        color: Value(q.color),
        position: Value(q.position),
        createdAt: serverTimestamp(q.createdAt),
        updatedAt: serverTimestamp(q.updatedAt),
      ));
      await (delete(queueItemRows)..where((t) => t.queueId.equals(q.id))).go();
      var pos = 0;
      for (final sid in q.seriesIds) {
        await into(queueItemRows).insert(QueueItemRowsCompanion.insert(
          queueId: q.id,
          seriesId: sid,
          position: pos++,
        ));
      }
    });
  }

  Future<void> deleteQueueLocal(String id) async {
    await transaction(() async {
      await (delete(queueItemRows)..where((t) => t.queueId.equals(id))).go();
      await (delete(queueRows)..where((t) => t.id.equals(id))).go();
    });
  }

  /// If [comicId]'s series is now fully read, remove that series from every
  /// queue containing it. Returns the updated queues (empty when nothing
  /// changed) so the caller can enqueue outbox snapshots.
  Future<List<ReadingQueue>> autoRemoveOnComplete(String comicId) async {
    final issue = await (select(issueRows)
          ..where((t) => t.id.equals(comicId)))
        .getSingleOrNull();
    final seriesId = issue?.seriesId;
    if (seriesId == null) return [];

    final counts = await customSelect('''
      SELECT
        (SELECT COUNT(*) FROM issue_rows WHERE series_id = ?1) AS total,
        (SELECT COUNT(*) FROM issue_rows i
           JOIN progress_rows p ON p.comic_id = i.id
          WHERE i.series_id = ?1
            AND p.total_pages > 0
            AND p.current_page >= p.total_pages) AS read
    ''', variables: [Variable.withString(seriesId)], readsFrom: {
      issueRows,
      progressRows
    }).getSingle();

    final total = counts.read<int>('total');
    final read = counts.read<int>('read');
    if (total == 0 || read < total) return [];

    final queues = await watchQueues().first;
    final affected =
        queues.where((q) => q.seriesIds.contains(seriesId)).toList();
    final updated = <ReadingQueue>[];
    for (final q in affected) {
      final next = q.copyWith(
        seriesIds: q.seriesIds.where((s) => s != seriesId).toList(),
        updatedAt: DateTime.now(),
      );
      await upsertQueueLocal(next);
      updated.add(next);
    }
    return updated;
  }
}
