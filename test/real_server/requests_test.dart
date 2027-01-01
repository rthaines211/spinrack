// What the app asks LCS most, asked of the real LCS: each request with the
// app's own code, and what the app understood of the answer. A field that LCS
// renames, drops or gives another meaning fails the test named after it, which
// a stand-in for the server can't notice.
//
// To run: tools/real_server_tests.sh
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:comic_reader_app/services/api_error.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/models/chapter.dart';
import 'package:comic_reader_app/models/other_apps.dart';
import 'package:comic_reader_app/models/reading_queue.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/mirror/sync_engine.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:comic_reader_app/widgets/save_details.dart';

import 'lcs.dart';

final saga1 = idOf('Saga (2012)/Saga 001.cbz');
final saga2 = idOf('Saga (2012)/Saga 002.cbz');
final saga3 = idOf('Saga (2012)/Saga 003.cbz');
final akira = idOf('Akira/Akira 001.cbz');
final bone = idOf('Bone/Bone 001.cbz');

void main() {
  if (lcsProgram == null) {
    test('the app against the real LCS', () {},
        skip: 'needs a built LCS: tools/real_server_tests.sh');
    return;
  }

  late RealLcs lcs;
  late ApiClient api;

  setUpAll(() async {
    await AppLogger.init(logDirFactory: () async => null);
    lcs = await RealLcs.start();
    api = ApiClient(baseUrl: lcs.url, deviceId: 'ipad-1', authHeaders: lcs.login());
  });
  tearDownAll(() => lcs.stop());

  Future<http.Response> bytes(String path) =>
      http.get(Uri.parse('${lcs.url}$path'), headers: lcs.login());

  test('connecting: the right password opens LCS, a wrong one gets a 401', () async {
    expect(await api.checkConnection(), true);
    expect(await api.probeStatus(), 200);
    final wrong = ApiClient(
        baseUrl: lcs.url, deviceId: 'ipad-1', authHeaders: lcs.login('wrong'));
    expect(await wrong.probeStatus(), 401);
  });

  test('a key lets one device in, and removing it shuts out only that one',
      () async {
    final made = (await api.makeDeviceKey())!;
    ApiClient device(String id) => ApiClient(
        baseUrl: lcs.url, deviceId: id, authHeaders: lcs.login(made.key));
    expect(await device('ipad-with-key').probeStatus(), 200);
    expect(await device('someone-else').probeStatus(), 401);
    final seen = await api.fetchSeenDevices();
    expect(seen.firstWhere((d) => d.id == 'ipad-with-key').keyId, made.id);
    expect(seen.firstWhere((d) => d.id == 'ipad-1').keyId, isNull);

    await api.removeDeviceKey(made.id);
    expect(await device('ipad-with-key').probeStatus(), 401);
    expect(await api.probeStatus(), 200);
    await api.removeDeviceKey(made.id); // gone already: fine
  });

  test('six digits let one device in, once, and stop when they are put away',
      () async {
    Future<http.Response> type(String digits) =>
        http.post(Uri.parse('${lcs.url}/connect'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'code': digits}));
    final made = (await api.makeConnectCode())!;
    expect(made.code, matches(r'^\d{6}$'));
    expect(made.until.isAfter(DateTime.now()), isTrue);
    expect(await api.connectCodeState(), 'waiting');
    final key = jsonDecode((await type(made.code)).body)['key'] as String;
    final device = ApiClient(
        baseUrl: lcs.url, deviceId: 'typed-in', authHeaders: lcs.login(key));
    expect(await device.probeStatus(), 200);
    expect(await api.connectCodeState(), 'used');
    expect((await type(made.code)).statusCode, 403);

    final next = (await api.makeConnectCode())!;
    await api.dropConnectCode();
    expect(await api.connectCodeState(), 'none');
    expect((await type(next.code)).statusCode, 403);
  });

  test('nightly copies go to a folder someone picks, and no longer', () async {
    final disk = Directory.systemTemp.createTempSync('copies');
    addTearDown(() => disk.deleteSync(recursive: true));
    Future<Map<String, dynamic>> put(String dir) async =>
        await api.requestJson('PUT', '/library/copies', body: {'dir': dir})
            as Map<String, dynamic>;
    final on = await put(disk.path);
    expect(on['dir'], disk.path);
    expect(on['problem'], isNull);
    expect(DateTime.tryParse(on['last'] as String), isNotNull);
    expect(Directory('${disk.path}/${on['folder']}').listSync(), hasLength(1));
    await expectLater(
        put('/no/such/folder'),
        throwsA(isA<ApiException>()
            .having((e) => apiErrorText(e), 'words', contains('There is no'))));
    expect((await put(''))['dir'], '');
    expect((await api.requestJson('GET', '/library/copies') as Map)['dir'], '');
  });

  test('places from ComicRack: a look, then in, then undone', () async {
    final theirs = Uint8List.fromList(utf8.encode("""
<?xml version="1.0"?>
<ComicDatabase><Books>
<Book Id="1" File="D:\\Comics\\Bone\\Bone 001.cbz"><Series>Bone</Series><Number>1</Number><PageCount>4</PageCount><CurrentPage>1</CurrentPage><LastPageRead>1</LastPageRead><OpenedTime>2024-03-01T10:00:00</OpenedTime></Book>
<Book Id="2" File="D:\\Comics\\Gone\\Gone 001.cbz"><Series>Gone</Series><Number>1</Number><PageCount>4</PageCount><CurrentPage>1</CurrentPage><LastPageRead>1</LastPageRead><OpenedTime>2024-03-01T10:00:00</OpenedTime></Book>
</Books></ComicDatabase>""".trim()));
    final found = await api.readOtherPlaces(file: theirs);
    expect(found.app, 'ComicRack');
    expect((found.comics, found.marked, found.count), (2, 2, 1));
    expect(found.bring.single.title, 'Bone #1');
    expect(found.bring.single.line, startsWith('Page 2'));
    expect(found.notFound, ['Gone 001.cbz']);

    Future<int?> page() async => (await api.fetchSync(since: 0))
        .progress
        .where((p) => p['comic_id'] == bone)
        .firstOrNull?['current_page'] as int?;
    final was = await page();
    final (:id, :brought) = await api.bringPlaces(found.id);
    expect(brought, 1);
    expect(await page(), 1);
    final before = (await api.fetchBroughtPlaces()).imports.first;
    expect((before.id, before.comics, before.undone), (id, 1, false));
    expect((await api.unbringPlaces(id)).back, 1);
    expect(await page(), was);

    expect(
        () => api.readOtherPlaces(file: Uint8List.fromList([1, 2, 3])),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'status', 422)));
  });

  test('a ComicRack reading list says what is there', () async {
    final list = await api.readComicList('Mine', Uint8List.fromList(utf8.encode(
        '<ReadingList><Books><Book Series="Saga" Number="1" Year="2012"/>'
        '<Book Series="Nobody Has This" Number="3"/></Books></ReadingList>')));
    expect((list.name, list.have), ('Mine', 1));
    expect([for (final b in list.books) b.state],
        [ListedState.have, ListedState.missing]);
    expect(list.books.first.comicId, saga1);
  });

  test('a picture of someone\'s own is the cover, for devices too', () async {
    final picture = Uint8List.fromList(img.encodePng(
        img.fill(img.Image(width: 300, height: 450), color: img.ColorRgb8(255, 0, 0))));
    Future<Map<String, dynamic>> series() async => (await api.fetchSync(since: 0))
        .series
        .firstWhere((s) => (s['issues'] as List).any((i) => i['id'] == saga2));
    Future<Map<String, dynamic>> issue() async =>
        ((await series())['issues'] as List).firstWhere((i) => i['id'] == saga2)
            as Map<String, dynamic>;
    final usual = await issue();
    expect(await api.setCoverPicture(saga2, picture, series: false), isNull);
    final now = await issue();
    expect(SeriesIssue.fromJson(now).ownCover, true);
    expect(now['cover_url'], isNot(usual['cover_url']));
    final cover = img.decodeJpg(
        (await bytes(now['cover_url'] as String)).bodyBytes)!;
    expect(cover.getPixel(10, 10).r, greaterThan(200));
    expect(await api.setCoverPicture(saga2, null, series: false), isNotEmpty);
    expect((await issue())['cover_url'], usual['cover_url']);

    final id = (await series())['id'] as String;
    await api.setCoverPicture(id, picture, series: true);
    expect(SeriesDetail.fromJson(await series()).ownCover, true);
    await api.setCoverPicture(id, null, series: true);
  });

  test('the reading history is a table', () async {
    final table = await api.fetchHistoryTable();
    expect(table.leftOut, 0);
    expect(utf8.decode(table.bytes.take(2).toList()), 'PK');
  });

  test('GET /library lists each series with what a tile shows', () async {
    final all = await api.fetchLibrary();
    expect([for (final s in all) s.name], ['Akira', 'Bone', 'Saga (2012)']);
    final saga = all.last;
    expect(saga.id, 'saga-2012');
    expect(saga.issueCount, 3);
    expect(saga.publisher, 'Image Comics');
    expect(saga.writer, 'Brian K. Vaughan');
    expect(saga.penciller, 'Fiona Staples');
    expect(saga.genres, ['Science Fiction']);
    expect(saga.year, 2012);
    expect(saga.folderPath, endsWith('comics/Saga (2012)'));
    expect(saga.coverUrl, '/library/saga-2012/cover');
    expect(DateTime.now().difference(saga.updatedAt).inMinutes, lessThan(5));
  });

  test('GET /library/{id} lists the issues in order', () async {
    final saga = await api.fetchSeriesDetail('saga-2012');
    expect(saga.name, 'Saga (2012)');
    expect([for (final i in saga.issues) i.id], [saga1, saga2, saga3]);
    final one = saga.issues.first;
    expect(one.name, 'Saga 001.cbz');
    expect(one.number, '1');
    expect(one.title, 'Chapter 1');
    expect(one.summary, 'What happens in 1.');
    expect(one.coverDate, '2012-01');
    expect(one.filePages, 4);
    expect(one.coverUrl, '/comics/$saga1/cover');
    expect(one.annual, false);
  });

  test('GET /comics/{id}/info says what the reader needs', () async {
    final info = await api.getComicInfo(saga1);
    expect(info.title, 'Chapter 1');
    expect(info.series, 'Saga');
    expect(info.number, '1');
    expect(info.writer, 'Brian K. Vaughan');
    expect(info.penciller, 'Fiona Staples');
    expect(info.publisher, isNotEmpty);
    expect(info.pageCount, 4);
    expect(info.problem, null);
  });

  test('GET /comics/{id}/manifest has the size of every page', () async {
    expect(await api.fetchPageManifest(saga1),
        const [Size(200, 300), Size(200, 300), Size(400, 300), Size(200, 300)]);
  });

  test('GET /comics/{id}/pages/{n} is that page, counted from 0', () async {
    for (final n in [0, 3]) {
      final res = await bytes('/comics/$saga1/pages/$n');
      expect(res.statusCode, 200);
      expect(res.headers['content-type'], startsWith('image/'));
      final color = img.decodeImage(res.bodyBytes)!.getPixel(50, 50);
      expect(color.g, closeTo(n * 60, 12), reason: 'page $n');
    }
    expect((await bytes('/comics/$saga1/pages/4')).statusCode, 404);
  });

  test('covers and thumbnails are pictures', () async {
    for (final path in [
      '/comics/$saga1/cover',
      '/library/saga-2012/cover',
      '/comics/$saga1/pages/0/thumbnail',
    ]) {
      final res = await bytes(path);
      expect(res.statusCode, 200, reason: path);
      expect(img.decodeImage(res.bodyBytes)!.getPixel(30, 30).b, closeTo(120, 14),
          reason: path);
    }
  });

  test('PUT /reading/{id} saves the place, and GET /reading lists it', () async {
    await api.updateProgress(comicId: akira, currentPage: 2, totalPages: 4);
    final place =
        (await api.getReadingList()).singleWhere((p) => p.comicId == akira);
    expect((place.currentPage, place.totalPages), (2, 4));
    expect(place.updatedAt, isNotNull);
    final issue = (await api.fetchSeriesDetail('akira')).issues.single;
    expect((issue.status, issue.currentPage, issue.totalPages),
        ('in_progress', 2, 4));
  });

  test('PUT /reading/{id} refuses an older place with a 409', () async {
    await api.updateProgress(comicId: bone, currentPage: 3, totalPages: 4);
    await expectLater(
        api.updateProgress(
            comicId: bone,
            currentPage: 1,
            totalPages: 4,
            readAtMs: DateTime.now()
                .subtract(const Duration(days: 1))
                .millisecondsSinceEpoch),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 409)));
    expect(
        (await api.getReadingList())
            .singleWhere((p) => p.comicId == bone)
            .currentPage,
        3);
  });

  test('chapters come back with the sync, and bookmarks are taken', () async {
    await api.updateProgress(comicId: saga3, currentPage: 1, totalPages: 4,
        bookmarks: [Bookmark(id: '', comicId: '', createdAt: DateTime.now(), pageNum: 2, note: 'The cat')],
        chapters: [Chapter.create(comicId: saga3, pageNum: 1, title: 'Part one')]);
    final row = (await api.fetchSync(since: 0))
        .progress
        .singleWhere((p) => p['comic_id'] == saga3);
    expect(row['current_page'], 1);
    final part = Chapter.fromJson((row['chapters'] as List).single as Map<String, dynamic>);
    expect((part.pageNum, part.title), (1, 'Part one'));
    // SpinRack sends its bookmarks and doesn't ask for them yet.
    final sync = jsonDecode((await bytes('/sync?since=0&with=bookmarks')).body) as Map;
    final marks = (sync['bookmarks'] as Map)[saga3] as List;
    expect([for (final m in marks) (m['page_num'], m['note'])], [(2, 'The cat')]);
  });

  test('PUT and DELETE /reading/batch mark issues read and unread', () async {
    Future<String> status() async =>
        (await api.fetchSeriesDetail('saga-2012')).issues[1].status;
    await api.batchUpdateProgress([
      {'comic_id': saga2, 'current_page': 4, 'total_pages': 4}
    ]);
    expect(await status(), 'completed');
    expect((await api.fetchLibrary()).last.readCount, 1);
    await api.batchDeleteProgress([saga2]);
    expect(await status(), 'unread');
  });

  test('POST /reading/sessions counts in Stats and in the history', () async {
    final before = (await api.fetchStatsSummary()).allTime;
    await api.postReadingSession(comicId: saga1, seriesId: 'saga-2012',
        startedAt: DateTime.now().subtract(const Duration(minutes: 2)), pagesRead: 3, durationS: 90);
    final now = await api.fetchStatsSummary();
    expect(now.allTime.pagesRead - before.pagesRead, 3);
    expect(now.allTime.timeReadS - before.timeReadS, 90);
    expect(now.pagesPerDay.last.pages, greaterThanOrEqualTo(3));
    expect(now.topSeries.map((s) => s.name), contains('Saga (2012)'));
    final history = await api.fetchStatsHistory();
    final session = history.sessions.firstWhere((s) => s.comicId == saga1);
    expect(history.total, history.sessions.length);
    expect((session.seriesName, session.pagesRead, session.durationS),
        ('Saga (2012)', 3, 90));
  });

  test('GET /settings gives back what PUT /settings saved', () async {
    final settings = (await api.getSettings())
        .copyWith(readingMode: 'scroll', pageFit: 'fitWidth', readingDirection: 'rtl');
    await api.updateSettings(settings);
    expect((await api.getSettings()).toJson(), settings.toJson());
  });

  test('collections are made, filled, put in order, renamed and deleted', () async {
    final id = await api.createCollection(name: 'Space', icon: 'star', color: '#112233');
    await api.addSeriesToCollection(id, 'saga-2012');
    await api.addSeriesToCollection(id, 'akira');
    await api.reorderCollectionSeries(id, ['akira', 'saga-2012']);
    await api.updateCollection(id: id, name: 'Far away', icon: 'star', color: '#112233');
    var c = (await api.fetchCollections()).singleWhere((c) => c.id == id);
    expect((c.name, c.icon, c.color), ('Far away', 'star', '#112233'));
    expect(c.seriesIds, ['akira', 'saga-2012']);
    await api.removeSeriesFromCollection(id, 'akira');
    c = (await api.fetchCollections()).singleWhere((c) => c.id == id);
    expect(c.seriesIds, ['saga-2012']);
    await api.deleteCollection(id);
    expect((await api.fetchCollections()).where((c) => c.id == id), isEmpty);
  });

  test('smart lists find their series', () async {
    final id = await api.createSmartFilter(SmartFilter(
        id: 0, name: 'By Vaughan', icon: 'bolt', color: '#112233', position: 0,
        createdAt: DateTime.now(), updatedAt: DateTime.now(),
        conditions: const [FilterCondition(field: 'writer', op: 'contains', value: 'vaughan')]));
    final saved = (await api.fetchSmartFilters()).singleWhere((f) => f.id == id);
    expect((saved.name, saved.conditions.single.value), ('By Vaughan', 'vaughan'));
    expect([for (final s in await api.fetchSmartFilterSeries(id)) s.id], ['saga-2012']);
    expect(await api.countSmartFilter(saved.conditions), 1);
    await api.deleteSmartFilter(id);
    expect((await api.fetchSmartFilters()).where((f) => f.id == id), isEmpty);
  });

  test('queues and reading orders come back with the sync', () async {
    await api.putQueue(ReadingQueue(id: 'q-1', name: 'Next up', icon: 'bolt', color: '#112233',
        position: 3, createdAt: DateTime.now(), updatedAt: DateTime.now(), seriesIds: ['bone', 'akira']));
    await api.putUserArc('arc-1', 'My order', [saga3, akira]);
    var sync = await api.fetchSync(since: 0);
    final queue = sync.queues.singleWhere((q) => q['id'] == 'q-1');
    expect((queue['name'], queue['position']), ('Next up', 3));
    expect(queue['series_ids'], ['bone', 'akira']);
    final arc = sync.arcs.singleWhere((a) => a['id'] == 'arc-1');
    expect(arc['name'], 'My order');
    expect(arc['issue_ids'], [saga3, akira]);
    await api.deleteQueue('q-1');
    await api.deleteUserArc('arc-1');
    sync = await api.fetchSync(since: 0);
    expect(sync.queueIds, isNot(contains('q-1')));
    expect(sync.arcIds, isNot(contains('arc-1')));
  });

  test('GET /facets/{facet} counts what the filters offer', () async {
    for (final (facet, value) in [
      ('publisher', 'Image Comics'),
      ('writer', 'Brian K. Vaughan'),
      ('genre', 'Science Fiction'),
      ('year', '2012'),
    ]) {
      expect([for (final v in await api.fetchFacet(facet)) (v.value, v.count)],
          contains((value, 1)), reason: facet);
    }
  });

  test('POST /library/refresh scans, and its status says what came', () async {
    final before = (await api.getScanStatus()).lastScanAt!;
    File('${lcs.dir.path}/comics/Bone/Bone 001.cbz')
        .copySync('${lcs.dir.path}/comics/Bone/Bone 002.cbz');
    // A file that is still being copied waits; this one is an old file.
    File('${lcs.dir.path}/comics/Bone/Bone 002.cbz')
        .setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 1)));
    await api.refreshLibrary();
    var status = await api.getScanStatus();
    for (var i = 0; i < 150 && (status.isScanning || status.pipelineRunning || !status.lastScanAt!.isAfter(before)); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      status = await api.getScanStatus();
    }
    expect(status.lastScanAt!.isAfter(before), true);
    expect(status.lastScanError, '');
    expect(status.found?.newIssues, 1);
    expect(status.total, 3);
    expect((await api.fetchSeriesDetail('bone')).issues.length, 2);
  });

  test('GET /sync fills the app\'s copy of the library, then sends only what changed', () async {
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final queue = SyncQueue(queuePath: '${lcs.dir.path}/outbox.json');
    String? server;
    final engine = SyncEngine(db: db, client: api, queue: queue, onServerId: (id) => server = id);
    // Read while LCS was away.
    await queue.enqueue({
      'type': 'progress',
      'queued_at': DateTime.now().toIso8601String(),
      'payload': {'comic_id': saga1, 'current_page': 2, 'total_pages': 4},
    });
    await engine.sync(force: true);
    expect(server, isNotEmpty);
    expect(await queue.pendingCount, 0);
    final library = await db.watchLibrary().first;
    expect([for (final s in library) s.series.id], unorderedEquals(['akira', 'bone', 'saga-2012']));
    final saga = (await db.watchSeriesDetail('saga-2012').first)!;
    expect([for (final i in saga.issues) i.number], ['1', '2', '3']);
    expect((saga.issues.first.status, saga.issues.first.currentPage), ('in_progress', 2));

    // LCS sends the last second or so again, to be sure. Not the scan, then.
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    await engine.sync(force: true);
    final since = int.parse((await db.getSyncState('last_server_time'))!);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await api.updateProgress(comicId: saga1, currentPage: 3, totalPages: 4);
    final delta = await api.fetchSync(since: since);
    expect([for (final p in delta.progress) p['comic_id']], contains(saga1));
    expect(delta.series.length, lessThan(3));
    expect(delta.seriesIds, hasLength(3));
  });

  test('PATCH saves typed details of a comic and a series', () async {
    await api.patchComicMetadata(bone, {'title': 'Out from Boneville'});
    await api.patchSeriesMetadata('bone', {'publisher': 'Cartoon Books'});
    final series = await api.fetchSeriesDetail('bone');
    expect(series.publisher, 'Cartoon Books');
    expect(series.issues.first.title, 'Out from Boneville');
  });

  test('a download has every page', () async {
    final folder = Directory('${lcs.dir.path}/device')..createSync();
    final manager = DownloadManager(baseDir: folder.path, httpClient: http.Client(), authFor: (_) => lcs.login());
    addTearDown(manager.dispose);
    await manager.init();
    manager.enqueue(comicId: akira, sourceId: 'src', seriesId: 'akira', seriesName: 'Akira', comicName: 'Akira 001',
        comicUrl: '${lcs.url}/comics/$akira', headers: const {'X-Device-ID': 'ipad-1'});
    final done = File('${folder.path}/downloads/src/$akira/metadata.json');
    for (var i = 0; i < 100 && !done.existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(done.existsSync(), true);
    final pages = Directory('${folder.path}/downloads/src/$akira/pages').listSync();
    expect(pages, hasLength(4));
    for (final p in pages.whereType<File>()) {
      expect(img.decodeImage(p.readAsBytesSync()), isNotNull, reason: p.path);
    }
  });

  test('a series keeps its direction and stars, and the later ones win',
      () async {
    final at = DateTime.now().millisecondsSinceEpoch;
    await api.putSeriesReading('bone', direction: 'rtl', stars: 4, at: at);
    await api.putSeriesReading('bone', stars: 1, at: at - 60000);
    api.readingSince = 0;
    final later = DateTime.now().millisecondsSinceEpoch + 60000;
    final got = await api.fetchSync(since: later);
    expect([
      for (final r in got.seriesReading) (r['series_id'], r['direction'], r['stars'])
    ], [('bone', 'rtl', 4)]);
    api.readingSince = later;
    expect((await api.fetchSync(since: later)).seriesReading, isEmpty);
    api.readingSince = null;
    // SpinRack from before it knew: the comic says so.
    expect((await api.getComicInfo(bone)).rightToLeft, isTrue);
    await api.putSeriesReading('bone', direction: '', stars: 0, at: at + 1);
  });

  test('a device LCS has not seen starts as chosen', () async {
    await api.putStartingSettings(
        {'reading_direction': 'rtl', 'page_fit': 'fitWidth'});
    expect(await api.fetchStartingSettings(),
        {'reading_direction': 'rtl', 'page_fit': 'fitWidth'});
    await api.putStartingSettings({});
    expect(await api.fetchStartingSettings(), isEmpty);
  });

  test('a rename keeps the place, under the comic\'s new id', () async {
    await api.updateProgress(comicId: bone, currentPage: 3, totalPages: 4);
    final renamed = await api.renameComic(bone, 'Bone 001 (1991).cbz');
    expect(renamed['name'], 'Bone 001 (1991).cbz');
    expect(renamed['id'], idOf('Bone/Bone 001 (1991).cbz'));
    expect((await api.getReadingList()).map((p) => p.comicId), contains(renamed['id']));
    final back = await api.renameComic(renamed['id']!, 'Bone 001.cbz');
    expect(back['id'], bone);
  });

  test('a joined series shows in the other, keeps its place, and comes apart',
      () async {
    final place = (await api.getReadingList()).singleWhere((p) => p.comicId == bone);
    await api.setJoinedTo('bone', 'akira');
    expect((await api.fetchLibrary()).map((s) => s.id), isNot(contains('bone')));
    final both = await api.fetchSeriesDetail('akira');
    expect([for (final j in both.joined) (j.id, j.name)], [('bone', 'Bone')]);
    final there = both.issues.singleWhere((i) => i.id == bone);
    expect(there.joinedSeriesId, 'bone');
    expect(there.currentPage, place.currentPage);
    await api.setJoinedTo('bone', null);
    expect((await api.fetchLibrary()).map((s) => s.id), contains('bone'));
    expect((await api.fetchSeriesDetail('akira')).joined, isEmpty);
    expect((await api.fetchSeriesDetail('bone'))
            .issues
            .singleWhere((i) => i.id == bone)
            .currentPage,
        place.currentPage);
  });

  test('another cover for a series, and the usual one again', () async {
    Future<String?> chosen() async =>
        (await api.fetchDetailSources('saga-2012')).coverComic;
    expect(await api.setSeriesCover('saga-2012', saga2), isNull);
    expect(await chosen(), saga2);
    expect(await api.setSeriesCover('saga-2012', saga3), saga2);
    expect((await bytes('/library/saga-2012/cover')).statusCode, 200);
    expect(await api.setSeriesCover('saga-2012', null), saga3);
    expect(await chosen(), isNull);
  });

  test('a collection is lent with a guest code, listed, and ended', () async {
    final id = await api.createCollection(name: 'For Sam', icon: 'star', color: '#112233');
    await api.addSeriesToCollection(id, 'akira');
    final made = (await api.lend(id))!;
    expect(made.endsAt.difference(DateTime.now()).inHours, inInclusiveRange(167, 168));
    final waiting = (await api.fetchLendings()).single;
    expect((waiting.id, waiting.collection, waiting.used), (made.id, 'For Sam', false));
    expect(waiting.useBy, isNotNull);

    final visitor = ApiClient(
        baseUrl: lcs.url, deviceId: 'sams-ipad', deviceName: "Sam's iPad",
        authHeaders: lcs.login(made.key));
    expect([for (final s in await visitor.fetchLibrary()) s.id], ['akira']);
    final now = (await api.fetchLendings()).single;
    expect((now.used, now.device), (true, "Sam's iPad"));
    expect((await api.fetchSeenDevices()).singleWhere((d) => d.id == 'sams-ipad').guestOf, 'For Sam');

    await api.endLending(made.id);
    await api.endLending(made.id); // twice is fine
    expect(await api.fetchLendings(), isEmpty);
    expect(await visitor.probeStatus(), 401);
    await expectLater(api.lend(99999), throwsA(isA<ApiException>()));
    await api.deleteCollection(id);
  });

  // Last, because it changes the comics themselves.
  test('details go into the comics only once that is on, each comic kept first',
      () async {
    final comic = File('${lcs.dir.path}/comics/Bone/Bone 001.cbz');
    final before = comic.readAsBytesSync();
    var saving = await fetchSaving(api);
    expect((saving.on, saving.writable, saving.originals), (false, true, 0));

    await api.patchComicMetadata(bone, {'title': 'Out from Boneville'});
    saving = await fetchSaving(api);
    expect((saving.on, saving.writing), (false, false));
    expect(saving.waiting, greaterThan(0));
    expect(
        await api.requestJson('GET', '/admin/writeback/preview/$bone'),
        containsPair('changes', contains(containsPair('new', 'Out from Boneville'))));
    expect(comic.readAsBytesSync(), before);

    await setSaving(api, true);
    for (var i = 0; i < 300; i++) {
      saving = await fetchSaving(api);
      if (!saving.writing) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect((saving.on, saving.waiting, saving.failed, saving.keepsOriginals),
        (true, 0, 0, true));
    expect(saving.originals, greaterThan(0));
    expect(comic.readAsBytesSync(), isNot(before));
    expect(
        File('${saving.originalFolders.single}/Bone/Bone 001.cbz')
            .readAsBytesSync(),
        before);

    await setSaving(api, false);
    expect((await fetchSaving(api)).on, isFalse);
  });
}
