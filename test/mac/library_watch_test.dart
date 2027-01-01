import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Mac keeps the series list up to date one series at a time; it must
/// always say what reading everything says.
void main() {
  late MirrorDatabase db;
  setUp(() {
    isMac = true;
    db = MirrorDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    isMac = false;
    await db.close();
  });

  Map<String, dynamic> issue(String series, int n) => {
        'id': '$series-$n',
        'name': n > 5 ? 'Comic Annual ${n - 5}.cbz' : 'Comic $n.cbz',
        'number': '$n',
        'cover_url': '',
        'cover_date': '2020-${(n % 12 + 1).toString().padLeft(2, '0')}',
      };
  Map<String, dynamic> series(String id, {int issues = 7, String? name}) => {
        'id': id,
        'name': name ?? 'Series $id',
        'folder_path': '/c/$id',
        'issue_count': issues,
        'cover_url': '',
        'updated_at': '2026-01-01T00:00:00Z',
        'issues': [for (var n = 1; n <= issues; n++) issue(id, n)],
      };

  Future<void> sync(List<Map<String, dynamic>> changed, List<String> ids) =>
      db.applySync(SyncResponse(
          serverTime: 1,
          series: changed,
          progress: const [],
          seriesIds: ids,
          progressIds: [
            for (final id in ids)
              for (var n = 1; n <= 9; n++) '$id-$n'
          ]));

  String words(List<MirrorSeries> all) => [
        for (final m in all)
          '${m.series.id} ${m.series.name} ${m.series.issueCount} '
              '${m.series.readCount} ${m.series.uncountedRead} '
              '${m.series.started} ${m.lastReadAt} ${m.nextUnreadIssueId}'
      ].join('\n');

  /// What the iPad's query says, which reads everything.
  Future<String> whole(bool annuals) async {
    isMac = false;
    final all = await db.watchLibrary(countAnnuals: annuals).first;
    isMac = true;
    return words(all);
  }

  for (final annuals in [true, false]) {
    test('says the same as reading everything, annuals counted: $annuals',
        () async {
      final ids = [for (var i = 0; i < 12; i++) 's$i'];
      await sync([for (final id in ids) series(id)], ids);
      var shown = '';
      final sub = db
          .watchLibrary(countAnnuals: annuals)
          .listen((l) => shown = words(l));
      Future<void> same(String after) async {
        final want = await whole(annuals);
        for (var i = 0; i < 200 && shown != want; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(shown, want, reason: after);
      }

      await same('opening');
      final r = Random(7);
      for (var step = 0; step < 60; step++) {
        final comic = '${ids[r.nextInt(ids.length)]}-${1 + r.nextInt(7)}';
        switch (r.nextInt(8)) {
          case 0:
            await db.deleteProgressLocal(comic);
            await same('$step: unread $comic');
          case 1:
            final id = ids[r.nextInt(ids.length)];
            await sync([series(id, issues: 5 + r.nextInt(4), name: 'New $step')],
                ids);
            await same('$step: changed $id');
          case 2 when ids.length > 6:
            final gone = ids.removeAt(r.nextInt(ids.length));
            await sync(const [], ids);
            await same('$step: $gone is gone');
          default:
            final page = r.nextInt(25);
            await db.saveProgressLocal(
                comicId: comic,
                currentPage: page,
                totalPages: 24);
            await same('$step: page $page of $comic');
        }
      }
      await sub.cancel();
    });
  }

  test('a new listener has the list at once, the last one ends the watching',
      () async {
    await sync([series('a')], ['a']);
    final first = StreamIterator(db.watchLibrary());
    await first.moveNext();
    final second = await db.watchLibrary().first;
    expect(identical(second, first.current), isTrue);
    await first.cancel();
    await db.saveProgressLocal(
        comicId: 'a-1',
        currentPage: 24,
        totalPages: 24);
    expect((await db.watchLibrary().first).single.series.readCount, 1);
  });

  test('a page turned in 30,000 comics', () async {
    final dir = Directory.systemTemp.createTempSync('library_watch');
    addTearDown(() => dir.deleteSync(recursive: true));
    final big = MirrorDatabase(
        NativeDatabase.createInBackground(File('${dir.path}/m.sqlite')));
    addTearDown(big.close);
    await big.customStatement('''
      WITH RECURSIVE n(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM n WHERE x < 1499)
      INSERT INTO series_rows (id, updated_at, payload)
      SELECT 's' || x, '2026', json_object('id', 's' || x, 'name', 'Series ' || x,
        'issue_count', 20, 'publisher', 'P', 'updated_at', '2026-01-01T00:00:00Z',
        'description', 'A long made up description of this series.') FROM n''');
    await big.customStatement('''
      WITH RECURSIVE n(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM n WHERE x < 29999)
      INSERT INTO issue_rows (id, series_id, position, payload)
      SELECT 'c' || x, 's' || (x / 20), x % 20, json_object('id', 'c' || x,
        'name', 'Comic ' || x || '.cbz', 'number', '' || (x % 20 + 1),
        'cover_url', '/comics/c' || x || '/cover') FROM n''');
    await big.customStatement('''
      INSERT INTO progress_rows (comic_id, current_page, total_pages, updated_at)
      SELECT id, 24, 24, '2026-01-01T00:00:00Z' FROM issue_rows
      WHERE position < 10''');
    Future<double> turn({required bool mac}) async {
      isMac = mac;
      final lists = StreamIterator(big.watchLibrary());
      await lists.moveNext();
      final took = <int>[];
      for (var page = 1; page <= 11; page++) {
        final sw = Stopwatch()..start();
        await big.saveProgressLocal(
            comicId: 'c15',
            currentPage: page,
            totalPages: 24);
        await lists.moveNext();
        took.add(sw.elapsedMicroseconds);
        expect(lists.current.first.series.started, isTrue);
      }
      await lists.cancel();
      isMac = true;
      took.sort();
      return took[5] / 1000;
    }

    final before = await turn(mac: false), after = await turn(mac: true);
    debugPrint('a page turn: $before ms reading everything, $after ms now');
    expect(after, lessThan(before / 2));
  });
}
