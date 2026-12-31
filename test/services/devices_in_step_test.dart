import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/mirror/sync_engine.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _Lcs extends ApiClient {
  _Lcs() : super(baseUrl: 'http://x', deviceId: 'd');
  final answers = <SyncResponse>[];
  final asked = <int>[], sent = <String>[];

  @override
  Future<SyncResponse> fetchSync(
      {required int since, void Function(int, int)? onSeries}) async {
    asked.add(since);
    return answers.removeAt(0);
  }

  @override
  Future<void> batchUpdateProgress(List<Map<String, dynamic>> items) async =>
      sent.add('places ${items.length}');

  @override
  Future<void> changeBookmarks(List<Map<String, dynamic>> items) async =>
      sent.add('bookmarks ${[for (final i in items) i['comic_id']]}');
}

SyncResponse _answer(
        {Map<String, String> moved = const {},
        bool back = false,
        Map<String, List<Map<String, dynamic>>>? bookmarks,
        List<String> places = const []}) =>
    SyncResponse(
        serverTime: 5,
        series: const [],
        progress: const [],
        seriesIds: const [],
        progressIds: places,
        movedComics: moved,
        bookmarks: bookmarks,
        wentBack: back);

void main() {
  late Directory tmp;
  setUp(() async {
    await AppLogger.init(logDirFactory: () async => null);
    tmp = Directory.systemTemp.createTempSync('step');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('downloads follow a rename, also when two comics swap names', () async {
    void put(String id, String series, int byte) {
      final dir = Directory('${tmp.path}/downloads/s/$id/pages')
        ..createSync(recursive: true);
      File('${dir.path}/0.jpg').writeAsBytesSync([byte]);
      File('${dir.parent.path}/metadata.json').writeAsStringSync(jsonEncode({
        'comic_id': id, 'series_id': series, 'series_name': 'n',
        'comic_name': id, 'page_count': 1, 'size_bytes': 1,
      }));
    }

    put('a', 'one', 1);
    put('b', 'one', 2);
    put('c', 'two', 3);
    final m = DownloadManager(baseDir: tmp.path);
    addTearDown(m.dispose);
    await m.init();
    await m.follow('s', {'a': 'b', 'b': 'a'}, {'one': 'uno'});
    expect({for (final d in m.currentState.completed) d.comicId: d.seriesId},
        {'a': 'uno', 'b': 'uno', 'c': 'two'});
    expect(File('${tmp.path}/downloads/s/b/pages/0.jpg').readAsBytesSync(), [1]);
    expect(File('${tmp.path}/downloads/s/a/pages/0.jpg').readAsBytesSync(), [2]);
    expect(Directory('${tmp.path}/downloads/s').listSync(), hasLength(3));
  });

  test('a lock follows its series', () {
    final locks = const SeriesLocks(ids: {'x'}).moved({'x': 'y'});
    expect(locks.covers(Series.fromJson({'id': 'y', 'name': 'Y'})), isTrue);
    expect(locks.ids, {'y'});
  });

  test('moves are applied once, and what is here goes to an older copy',
      () async {
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final lcs = _Lcs();
    var told = 0;
    final engine = SyncEngine(
        db: db,
        client: lcs,
        queue: SyncQueue(queuePath: '${tmp.path}/q.json'),
        privateComics: () => {'secret'},
        onMoved: (_, _) async => told++);
    for (final (id, page) in [('a', 1), ('b', 2)]) {
      await db.saveProgressLocal(comicId: id, currentPage: page, totalPages: 9);
    }
    final swap = {'a': 'b', 'b': 'a'};
    lcs.answers.addAll([
      _answer(moved: swap, places: ['a', 'b']),
      _answer(moved: swap, places: ['a', 'b']), // a sync overlaps the last
    ]);
    await engine.sync();
    await engine.sync();
    expect((await db.progressForComic('b'))!.currentPage, 1);
    expect(told, 1);

    await db.saveBookmarks('secret', const []);
    lcs.answers.addAll([_answer(back: true), _answer(places: ['a', 'b'])]);
    await engine.sync();
    expect(lcs.sent, ['places 2']);
    expect(lcs.asked, [0, 5, 5, 0]);
  });
}
