import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:comic_reader_app/config/source_urls.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/kavita_client.dart';
import 'package:comic_reader_app/services/komga_client.dart';
import 'package:comic_reader_app/services/local_client.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:comic_reader_app/services/opds_client.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';

import 'local_import_test.dart' show writeZip;

void main() {
  late Directory tmp;
  late String docs;
  late LocalClient client;
  final outcomes = <bool>[];

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() async {
    await AppLogger.init(logDirFactory: () async => null);
    tmp = Directory.systemTemp.createTempSync('local_client');
    docs = p.join(tmp.path, 'docs');
    outcomes.clear();
    client = LocalClient(
        libraryDir: p.join(docs, 'downloads', 'local'),
        deviceId: 'd',
        onRequestOutcome: outcomes.add);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<ImportedComic> add(String name, {int pages = 1}) => importCbz(
      cbzPath: writeZip(tmp, name, {for (var i = 1; i <= pages; i++) '$i.jpg': [i]}),
      docsDir: docs,
      sourceId: 'local');

  test('the local source counts as set up and maps to LocalClient', () {
    const s = ServerSource.local(id: 'local');
    expect(s.baseUrl, isNotEmpty);
    expect(s.authHeaders, isEmpty);
    expect(ServerSource.fromJson(s.toJson()).type, SourceType.local);
    final c = clientFor(s, deviceId: 'd', docsDir: '/docs');
    expect(c, isA<LocalClient>());
    expect((c as LocalClient).libraryDir, '/docs/downloads/local');
    expect(s.comicCover('c1'), startsWith(localBaseUrl));
  });

  test('clientFor is unchanged for server sources', () {
    ServerSource src(SourceType t) => ServerSource(
        id: 'x', name: 'x', type: t, baseUrl: 'http://h', authType: AuthType.none);
    expect(clientFor(src(SourceType.komga), deviceId: 'd'), isA<KomgaClient>());
    expect(clientFor(src(SourceType.kavita), deviceId: 'd'), isA<KavitaClient>());
    expect(clientFor(src(SourceType.opds), deviceId: 'd'), isA<OpdsClient>());
    final c = clientFor(src(SourceType.custom), deviceId: 'd', docsDir: '/docs');
    expect(c.runtimeType, ApiClient);
    expect(c.baseUrl, 'http://h');
  });

  test('an empty library syncs as empty', () async {
    final r = await client.fetchSync(since: 0);
    expect(r.series, isEmpty);
    expect(r.seriesIds, isEmpty);
    expect(r.serverHasQueues, false);
  });

  test('an import keeps what its ComicInfo.xml says', () async {
    Future<void> tagged(String name, String xml) => importCbz(
        cbzPath: writeZip(
            tmp, name, {'1.jpg': [1], 'ComicInfo.xml': xml.codeUnits}),
        docsDir: docs,
        sourceId: 'local');
    await tagged('Moth 1.cbz', '<ComicInfo><Series>Moth Season</Series>'
        '<Title>The Lamp</Title><Year>2024</Year><Writer>Ines Calder</Writer>'
        '<Genre>Mystery</Genre><Publisher>Lantern Press</Publisher></ComicInfo>');
    await tagged('scan2.cbz', '<ComicInfo><Series>Moth Season</Series>'
        '<Number>2</Number><Year>2025</Year>'
        '<Writer>Ines Calder</Writer><Genre>Mystery, Sea</Genre></ComicInfo>');
    await add('Moth Season 3.cbz');
    final s = (await client.fetchSync(since: 0)).series.single;
    // Its series, and its number where it gives one.
    expect(s['name'], 'Moth Season');
    expect((s['publisher'], s['start_year']), ('Lantern Press', 2024));
    expect(s['genres'], ['Mystery', 'Sea']);
    expect(s['creators'], [
      {'name': 'Ines Calder', 'role': 'writer'}
    ]);
    final issues = (s['issues'] as List).cast<Map<String, dynamic>>();
    expect(issues.map((i) => i['number']), ['1', '2', '3']);
    expect(issues.map((i) => i['title']), ['The Lamp', null, null]);
    expect(issues.map((i) => i['cover_date']), ['2024', '2025', null]);
  });

  test('a comic says its number and series where its name does not', () async {
    Future<void> tagged(String name, String xml) => importCbz(
        cbzPath: writeZip(
            tmp, name, {'1.jpg': [1], 'ComicInfo.xml': xml.codeUnits}),
        docsDir: docs,
        sourceId: 'local');
    await tagged('Night Boat.cbz',
        '<ComicInfo><Series>Moth</Series><Number>12</Number></ComicInfo>');
    await tagged('Lamp 3.cbz', '<ComicInfo><Number>99</Number></ComicInfo>');
    final all = (await client.fetchSync(since: 0)).series;
    Map<String, dynamic> issue(String series) =>
        (all.firstWhere((s) => s['name'] == series)['issues'] as List).single
            as Map<String, dynamic>;
    // Still filed under its file name, so nothing moves.
    expect((issue('Night Boat')['number'], issue('Night Boat')['own_series']),
        ('12', 'Moth'));
    expect(issue('Lamp')['number'], '3');
  });

  test('fetchSync groups imports by series, issues in number order', () async {
    final s10 = await add('Saga 010.cbz');
    final s2 = await add('Saga 002.cbz', pages: 3);
    final w = await add('Watchmen.cbz');
    final r = await client.fetchSync(since: 0);

    expect(r.seriesIds.toSet(), {s2.seriesId, w.seriesId});
    expect(r.progress, isEmpty);
    expect(r.progressIds.toSet(), {s10.comicId, s2.comicId, w.comicId});
    final saga = r.series.firstWhere((s) => s['id'] == s2.seriesId);
    expect(saga['name'], 'Saga');
    expect(saga['issue_count'], 2);
    expect(saga['cover_url'], '/comics/${s2.comicId}/cover');
    expect([for (final i in saga['issues'] as List) i['id']], [s2.comicId, s10.comicId]);
    expect((saga['issues'] as List).first['number'], '2');
    expect((saga['issues'] as List).first['total_pages'], 3);

    final detail = await client.fetchSeriesDetail(s2.seriesId);
    expect(detail.issues.map((i) => i.id), [s2.comicId, s10.comicId]);
    final info = await client.getComicInfo(s2.comicId);
    expect((info.title, info.series, info.number, info.pageCount), ('Saga 002', 'Saga', '2', 3));
    expect(() => client.getComicInfo('nope'), throwsA(isA<ApiException>()));
  });

  test('the mirror keeps local progress and prunes deleted comics', () async {
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final a = await add('Saga 001.cbz', pages: 4);
    final b = await add('Saga 002.cbz', pages: 4);
    final w = await add('Watchmen.cbz');
    await db.applySync(await client.fetchSync(since: 0));
    await db.saveProgressLocal(comicId: a.comicId, currentPage: 2, totalPages: 4);
    await db.saveProgressLocal(comicId: w.comicId, currentPage: 0, totalPages: 1);

    // A later sync must not wipe progress the server never had.
    await db.applySync(await client.fetchSync(since: 0));
    expect((await db.select(db.progressRows).get()).map((r) => r.comicId).toSet(),
        {a.comicId, w.comicId});
    expect((await db.select(db.issueRows).get()).length, 3);

    // Delete Watchmen (its only issue) and Saga 002 from disk.
    for (final id in [w.comicId, b.comicId]) {
      Directory(p.join(docs, 'downloads', 'local', id)).deleteSync(recursive: true);
    }
    await db.applySync(await client.fetchSync(since: 0));
    expect((await db.select(db.seriesRows).get()).map((r) => r.id), [a.seriesId]);
    expect((await db.select(db.issueRows).get()).map((r) => r.id), [a.comicId]);
    final progress = await db.select(db.progressRows).get();
    expect(progress.map((r) => (r.comicId, r.currentPage)), [(a.comicId, 2)]);
  });

  test('a library from 1.3 is the same after an update and new imports',
      () async {
    // As 1.3 wrote it: the ids are of the file names, and a comic of two
    // tagged files is on the shelf its file name gives.
    void old(String name, String series, String number, List<List<int>> pages) {
      final id = localId('c', name), dir = p.join(docs, 'downloads', 'local', id);
      for (final (i, bytes) in pages.indexed) {
        File(p.join(dir, 'pages', '${pageFileName(i)}.jpg'))
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);
      }
      File(p.join(dir, 'metadata.json')).writeAsStringSync(jsonEncode({
        'info': {'publisher': 'DC'},
        'comic_id': id,
        'source_id': 'local',
        'series_id': localId('s', series),
        'series_name': series,
        'comic_name': name,
        'number': number,
        'page_count': pages.length,
        'downloaded_at': '2026-12-01T10:00:00.000Z',
        'size_bytes': pages.fold<int>(0, (n, p) => n + p.length),
      }));
      File(p.join(docs, 'covers', 'local', '${localId('s', series)}.jpg'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(pages.first);
    }

    old('Batman 001', 'Batman', '1', [[1], [2]]);
    old('Chapter 1', 'Chapter', '1', [[3]]);
    Map<String, List<int>> files() => {
          for (final f in Directory(docs).listSync(recursive: true).whereType<File>())
            p.relative(f.path, from: docs): f.readAsBytesSync(),
        };
    final before = files();
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.applySync(await client.fetchSync(since: 0));
    final batman = localId('c', 'Batman 001'), chapter = localId('c', 'Chapter 1');
    await db.saveProgressLocal(comicId: batman, currentPage: 1, totalPages: 2);
    await db.saveProgressLocal(comicId: chapter, currentPage: 1, totalPages: 1);

    List<int> info(String series, int n) =>
        '<ComicInfo><Series>$series</Series><Number>$n</Number></ComicInfo>'.codeUnits;
    Future<ImportedComic> add(String name, List<int> page, List<int> info) =>
        importCbz(
            cbzPath: writeZip(tmp, name, {'1.jpg': page, 'ComicInfo.xml': info}),
            docsDir: docs,
            sourceId: 'local');
    final joined = await add('Batman 002.cbz', [4], info('Batman (2016)', 2));
    final other = await add('Chapter 1.cbz', [5, 5], info('Moth Season', 1));
    await db.applySync(await client.fetchSync(since: 0));

    // Every file from before is there, unchanged.
    final after = files();
    for (final MapEntry(:key, :value) in before.entries) {
      expect(after[key], value, reason: key);
    }
    final progress = await db.select(db.progressRows).get();
    expect({for (final r in progress) r.comicId: r.currentPage},
        {batman: 1, chapter: 1});
    final issues = await db.select(db.issueRows).get();
    expect(issues.map((r) => r.id).toSet(),
        {batman, chapter, joined.comicId, other.comicId});
    expect((await db.select(db.seriesRows).get()).map((r) => r.id).toSet(),
        {localId('s', 'Batman'), localId('s', 'Chapter'), other.seriesId});
    expect(joined.seriesId, localId('s', 'Batman'));
    expect(other.seriesName, 'Moth Season',
        reason: 'another comic than the Chapter 1 on the old shelf');
  });

  test('is always reachable and never touches the network', () async {
    expect(await client.probeStatus(), 200);
    expect(await client.checkConnection(), true);
    expect(outcomes, [true, true]);
    // Writes are no-ops; the mirror already has them.
    await client.updateProgress(comicId: 'c', currentPage: 1, totalPages: 2);
    await client.batchUpdateProgress([{'comic_id': 'c'}]);
    await client.batchDeleteProgress(['c']);
    expect(await client.fetchIssueCredits('c'), isNull);
    // A call with no local answer is "not found", not "offline".
    await expectLater(client.fetchCreators(), throwsA(isA<ApiException>()));
    expect(outcomes, isNot(contains(false)));
  });

  test('fetchSync fails until the documents directory is known', () {
    final c = LocalClient(libraryDir: null, deviceId: 'd');
    expect(() => c.fetchSync(since: 0), throwsStateError);
  });
}
