import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/services/local_import.dart' show localId;
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/config/source_urls.dart';
import 'package:comic_reader_app/models/download_item.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cloud_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/cloud/cloud_client.dart';
import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:comic_reader_app/services/cloud/remote_zip.dart';
import 'package:comic_reader_app/services/download_manager.dart'
    show readsRightToLeft;
import 'package:comic_reader_app/services/source_auth_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../services/local_import_test.dart' show FakePdfPages;
import 'cloud_env.dart';
import 'fake_dropbox.dart';
import 'fake_google.dart';
import 'fake_onedrive.dart';

CloudFile _f(String path, {String id = '', DateTime? at}) {
  final cut = path.lastIndexOf('/');
  return CloudFile(
    id: id.isEmpty ? 'id:$path' : id,
    name: path.substring(cut + 1),
    folder: cut < 0 ? '' : path.substring(0, cut),
    stamp: 'r',
    modified: at,
  );
}

/// `series: issue, issue` for each series.
List<String> _shelves(List<String> paths, {String folder = '/Comics'}) => [
  for (final s in cloudSeries([
    for (final p in paths) _f(p),
  ], CloudFolder(id: 'x', path: folder)))
    '${s['name']}: ${[for (final i in s['issues'] as List) i['number'] ?? i['name']].join(', ')}',
];

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 500 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue, reason: 'timed out');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a series locked in 1.3 stays locked, however its file is named', () {
    const names = ['Saga-003', 'Saga T03', 'Saga 003 - Title', 'ワンピース 第01巻'];
    // The ids 1.3 saved with the locks.
    final locks = SeriesLocks(ids: {for (final n in names) localId('s', n)});
    final series = cloudSeries([
      for (final n in names) _f('Comics/$n.cbz'),
    ], const CloudFolder(id: 'x', path: '/Comics'));
    expect(series, hasLength(names.length));
    for (final s in series) {
      expect(locks.covers(Series.fromJson(s)), isTrue, reason: '${s['name']}');
    }
  });

  test('an id is safe in a path and gives the file back', () {
    for (final name in ['a.cbz', 'a.CBR', 'a.cb7', 'a.cbt', 'a.pdf', 'a.epub']) {
      final id = cloudComicId(_f(name, id: 'id:été-漫画_?/&'));
      expect(cloudFileId(id), 'id:été-漫画_?/&');
      expect(id, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
      expect(isCloudWholeFile(id), name != 'a.cbz');
    }
  });

  group('series', () {
    test('come from the names, in reading order', () {
      expect(
        _shelves([
          'Saga 010.cbz',
          'Saga 2.cbz',
          'Saga 001 (2012) (Digital).cbr',
          'Blankets.pdf',
        ]),
        ['Saga: 1, 2, 10', 'Blankets: Blankets'],
      );
    });

    test('a number on its own takes its folder\'s name', () {
      expect(_shelves(['Saga/001.cbz', 'Saga/002.cbz']), ['Saga: 1, 2']);
      expect(_shelves(['001.cbz'], folder: '/Read/Saga'), ['Saga: 1']);
    });

    test('two runs of one title stay two, by their folders', () {
      expect(
        _shelves([
          'Batman (2011)/Batman 001.cbz',
          'Batman (2016)/Batman 001.cbz',
          'Batman (2016)/Batman 002.cbz',
        ]),
        ['Batman (2011): 1', 'Batman (2016): 1, 2'],
      );
    });

    test('one series over many folders stays one', () {
      expect(_shelves(['2024/Saga 001.cbz', '2025/Saga 002.cbz']), [
        'Saga: 1, 2',
      ]);
    });

    test('ids do not depend on the order of the listing', () {
      final a = [_f('Saga 1.cbz'), _f('Moth 1.cbz')];
      String ids(List<CloudFile> f) => (cloudSeries(
        f,
        const CloudFolder(id: '', path: ''),
      ).map((s) => s['id'] as String).toList()..sort()).join();
      expect(ids(a), ids(a.reversed.toList()));
    });
  });

  for (final (name, make) in <(String, FakeCloud Function())>[
    ('Dropbox', FakeDropbox.new),
    ('OneDrive', FakeOneDrive.new),
    ('Google Drive', FakeGoogle.new),
  ]) {
    group('the library, $name', () {
      late FakeCloud box;
      setUp(() {
        box = make()
          ..add(
            '/Comics/Saga/Saga 001.cbz',
            comic(
              3,
              info:
                  '<ComicInfo><Title>One</Title><Writer>B. Writer</Writer></ComicInfo>',
            ),
            id: 'id:s1',
          )
          ..add('/Comics/Saga/Saga 002.cbz', comic(2, shade: 60), id: 'id:s2')
          ..add(
            '/Comics/Moth 1.cbr',
            File('test/fixtures/rar/synthetic_comic.cbr').readAsBytesSync(),
            id: 'id:m1',
          )
          ..add('/Taxes/2025.pdf', utf8.encode('%PDF-1.4'), id: 'id:tax')
          ..add('/Loose 1.cbz', comic(1), id: 'id:l1');
      });

      CloudClient client(CloudEnv e) =>
          e.container.read(apiClientProvider) as CloudClient;

      test(
        'a sync puts the folder in the mirror, and nothing outside it',
        () async {
          final e = await cloudEnv(box);
          await e.container.read(syncEngineProvider)!.sync(force: true);
          final saga = box.type.picksComics ? '' : 'Saga'; // no folders there
          final all = await e.db.watchLibrary().first;
          expect({for (final s in all) s.series.name}, {'Saga', 'Moth'});
          final files = await e.container.read(cloudFilesProvider.future);
          expect(
            {
              for (final f in files)
                '${f.file.folder}|${f.name}|${f.seriesName}',
            },
            {'$saga|Saga 001|Saga', '$saga|Saga 002|Saga', '|Moth 1|Moth'},
          );
          // Listing reads no comic.
          expect(box.ranges, isEmpty);
        },
      );

      test('the whole cloud leaves PDFs and ePUBs out', () async {
        box.add('/Books/Dune.epub', utf8.encode('PK'), id: 'id:novel');
        final e = await cloudEnv(box, folder: '');
        final sync = await client(e).fetchSync(since: 0);
        if (box.type.picksComics) {
          // Each was picked, so each is there.
          expect(sync.progressIds, hasLength(6));
          return;
        }
        expect(sync.progressIds, hasLength(4));
        expect(sync.progressIds.map(cloudFileId), isNot(contains('id:tax')));
        expect(sync.progressIds.map(cloudFileId), isNot(contains('id:novel')));
      });

      test('progress stays when a file is moved or renamed', () async {
        final e = await cloudEnv(box);
        final engine = e.container.read(syncEngineProvider)!;
        await engine.sync(force: true);
        final id = (await client(e).files())
            .map(cloudComicId)
            .firstWhere((c) => cloudFileId(c) == 'id:s1');
        await e.db.saveProgressLocal(
          comicId: id,
          currentPage: 1,
          totalPages: 3,
        );
        final f = box.files.remove('/Comics/Saga/Saga 001.cbz')!;
        box.files['/Comics/Read/Saga #1.cbz'] = f;
        await engine.sync(force: true);
        expect((await e.db.watchComicProgress(id).first)?.currentPage, 1);
        // Out of the folder and back in.
        final moved = box.files.remove('/Comics/Read/Saga #1.cbz')!;
        box.files['/Elsewhere/Saga #1.cbz'] = moved;
        await engine.sync(force: true);
        expect(await client(e).files(), hasLength(2));
        expect(await e.db.watchReadingList(listedOnly: true).first, isEmpty);
        box.files['/Comics/Read/Saga #1.cbz'] = moved;
        await engine.sync(force: true);
        expect((await e.db.watchComicProgress(id).first)?.currentPage, 1);
        // Deleted: gone from the library.
        box.files.remove('/Comics/Read/Saga #1.cbz');
        await engine.sync(force: true);
        expect((await client(e).files()).map((f) => f.id), {'id:s2', 'id:m1'});
      });

      test('the folders are there offline, from the last sync', () async {
        final docs = await cloudDocs();
        final e = await cloudEnv(box, docs: docs);
        await e.container.read(syncEngineProvider)!.sync(force: true);
        box.offline = true;
        final again = await cloudEnv(box, docs: docs, online: false);
        expect(
          await again.container.read(cloudFilesProvider.future),
          hasLength(3),
        );
        // A failed look keeps what was there.
        await expectLater(
          again.container.read(syncEngineProvider)!.sync(force: true),
          throwsA(isA<CloudException>()),
        );
        expect(await client(again).files(), hasLength(3));
      });

      test('opening a comic reads its list, not the comic', () async {
        final e = await cloudEnv(box);
        final info = await client(
          e,
        ).getComicInfo(cloudComicId(_f('a.cbz', id: 'id:s1')));
        expect(
          (info.pageCount, info.title, info.writer),
          (3, 'One', 'B. Writer'),
        );
        expect(box.ranges.length, lessThanOrEqualTo(3));
        // A RAR that calls itself CBZ.
        box.add(
          '/Comics/x.cbz',
          box.files['/Comics/Moth 1.cbr']!.bytes,
          id: 'id:x',
        );
        await expectLater(
          client(e).getComicInfo(cloudComicId(_f('x.cbz', id: 'id:x'))),
          throwsA(isA<NotRemoteZip>()),
        );
      });

      test('says how the cloud is', () async {
        final e = await cloudEnv(box);
        expect(await client(e).probeStatus(), 200);
        expect(await client(e).checkConnection(), isTrue);
        box.offline = true;
        expect(await client(e).probeStatus(), isNull);
        box
          ..offline = false
          ..refresh = null
          ..expire();
        expect(await client(e).probeStatus(), 401);
      });

      group('pictures', () {
        Future<http.Response> get(String path) => SourceAuthClient(
          http.Client(),
        ).get(Uri.parse('${box.type.name.toLowerCase()}:$path'));

        test('pages and covers answer like a server\'s', () async {
          final e = await cloudEnv(box);
          e.container.read(sourceAuthSyncProvider);
          final id = cloudComicId(_f('a.cbz', id: 'id:s1'));
          final page = await get('/comics/$id/pages/1');
          expect(
            (page.statusCode, page.headers['content-type']),
            (200, 'image/png'),
          );
          expect(page.bodyBytes, pagePng(9));
          expect((await get('/comics/$id/cover?v=r1')).bodyBytes, pagePng(0));
          for (final path in [
            '/comics/$id/pages/3',
            '/comics/$id/pages/-1',
            '/comics/$id/pages/x',
            '/comics/$id',
            '/series/1/cover',
            '/comics/${cloudComicId(_f('a.cbr', id: 'id:m1'))}/cover',
          ]) {
            expect((await get(path)).statusCode, 404, reason: path);
          }
        });

        test('a cover is kept, and made again when the file changes', () async {
          final e = await cloudEnv(box);
          e.container.read(sourceAuthSyncProvider);
          await client(e).fetchSync(since: 0);
          final id = cloudComicId(_f('a.cbz', id: 'id:s1'));
          await get('/comics/$id/cover');
          box.ranges.clear();
          await get('/comics/$id/cover');
          expect(box.ranges, isEmpty);
          box.add(
            '/Comics/Saga/Saga 001.cbz',
            comic(3, shade: 99),
            id: 'id:s1',
            rev: 'r2',
          );
          final sync = await client(e).fetchSync(since: 0);
          expect((await get('/comics/$id/cover')).bodyBytes, pagePng(99));
          // The address changed too, so what the app kept is not shown.
          expect(jsonEncode(sync.series), contains('/comics/$id/cover?v=r2'));
        });

        test('the token never leaves for another host', () async {
          final e = await cloudEnv(box);
          e.container.read(sourceAuthSyncProvider);
          expect(
            (await SourceAuthClient(
              http.Client(),
            ).get(Uri.parse('komga:/comics/x/cover'))).statusCode,
            404,
          );
          await client(e).fetchSync(since: 0);
          expect(
            {
              for (final r in box.requests)
                if (r.headers.containsKey('authorization')) r.url.host,
            },
            {
              switch (box.type) {
                SourceType.dropbox => 'api.dropboxapi.com',
                SourceType.oneDrive => 'graph.microsoft.com',
                _ => 'www.googleapis.com',
              },
            },
          );
        });
      });

      group('downloads', () {
        void download(CloudEnv e, String id, {String name = 'Saga 001'}) => e
            .container
            .read(downloadManagerProvider)!
            .enqueue(
              comicId: id,
              sourceId: 'cloud1',
              seriesId: 's',
              seriesName: 'Saga',
              comicName: name,
              comicUrl: e.source.comicDownload(id),
              headers: const {'X-Device-ID': 'this-ipad'},
            );
        List<String> pages(CloudEnv e, String id) => (Directory(
          '${e.docs.path}/downloads/cloud1/$id/pages',
        ).listSync().map((f) => f.path.split('/').last).toList()..sort());
        final cbz = cloudComicId(_f('a.cbz', id: 'id:s1'));
        final cbr = cloudComicId(_f('a.cbr', id: 'id:m1'));

        test('a CB7 and a CBT', () async {
          final e = await cloudEnv(box);
          final m = e.container.read(downloadManagerProvider)!;
          final ids = <String>[];
          for (final (i, f) in ['solid.cb7', 'gnu.cbt'].indexed) {
            box.add('/Comics/Q $i${f.substring(f.length - 4)}',
                File('test/fixtures/cb7/$f').readAsBytesSync(),
                id: 'id:q$i');
            ids.add(cloudComicId(_f(f, id: 'id:q$i')));
            download(e, ids.last);
          }
          await _until(() => m.currentState.completed.length == 2);
          for (final id in ids) {
            expect(pages(e, id), ['001.png', '002.png', '003.png']);
          }
        });

        test('a CBZ, a CBR and a PDF', () async {
          box.add('/Comics/P 1.pdf', utf8.encode('%PDF-1.4 x'), id: 'id:p1');
          final pdf = cloudComicId(_f('a.pdf', id: 'id:p1'));
          final e = await cloudEnv(box, pdf: const FakePdfPages(4));
          final m = e.container.read(downloadManagerProvider)!;
          for (final id in [cbz, cbr, pdf]) {
            download(e, id);
          }
          await _until(() => m.currentState.completed.length == 3);
          expect(
            m.currentState.completed.map((i) => i.error),
            everyElement(isNull),
          );
          expect(pages(e, cbz), ['001.png', '002.png', '003.png']);
          expect(pages(e, cbr), isNotEmpty);
          expect(pages(e, pdf), ['001.jpg', '002.jpg', '003.jpg', '004.jpg']);
          // This device's id is not the cloud's business.
          for (final r in box.requests) {
            expect(
              r.headers.keys.map((k) => k.toLowerCase()),
              isNot(contains('x-device-id')),
            );
          }
        });

        test('an ePUB, in the order of the book', () async {
          box.add(
            '/Comics/Star 3.epub',
            File('test/fixtures/epub/store_manga.epub').readAsBytesSync(),
            id: 'id:e1',
          );
          final epub = cloudComicId(_f('a.epub', id: 'id:e1'));
          final e = await cloudEnv(box);
          final m = e.container.read(downloadManagerProvider)!;
          download(e, epub);
          await _until(() => m.currentState.completed.isNotEmpty);
          expect(m.currentState.completed.single.error, isNull);
          expect(pages(e, epub), hasLength(7));
          expect(
            readsRightToLeft('${e.docs.path}/downloads/cloud1/$epub'),
            isTrue,
          );
        });

        test('a token that ran out in the queue is replaced', () async {
          final e = await cloudEnv(box);
          final m = e.container.read(downloadManagerProvider)!;
          // The first download finds its token refused, whatever is in it.
          await client(e).fetchSync(since: 0);
          box.expire();
          download(e, cbz);
          await _until(() => m.currentState.completed.isNotEmpty);
          expect(
            m.currentState.completed.single.status,
            DownloadStatus.completed,
          );
        });

        test('what waits on the disk has no token in it', () async {
          final e = await cloudEnv(box);
          await client(e).fetchSync(since: 0);
          download(e, cbz);
          final journal = File(
            '${e.docs.path}/downloads/queue.json',
          ).readAsStringSync();
          expect(journal, contains(cbz));
          for (final t in [...box.access, 'refresh', 'Bearer']) {
            expect(journal, isNot(contains(t)));
          }
          final m = e.container.read(downloadManagerProvider)!;
          await _until(() => m.currentState.completed.isNotEmpty);
        });

        test('trouble is said in words', () async {
          final e = await cloudEnv(box);
          final m = e.container.read(downloadManagerProvider)!;
          Future<String?> error(String id) async {
            download(e, id);
            await _until(() => m.currentState.completed.isNotEmpty);
            final said = m.currentState.completed.single.error;
            m.clearFailed();
            return said;
          }

          box.add(
            '/Comics/L 1.cbr',
            File('test/fixtures/rar/encrypted.rar').readAsBytesSync(),
            id: 'id:l',
          );
          expect(
            await error(cloudComicId(_f('l.cbr', id: 'id:l'))),
            'This file has a password',
          );
          box
            ..refresh = null
            ..expire();
          expect(
            await error(cbz),
            '$name needs you to sign in again. Go to More, then Servers.',
          );
        });
      });
    });

    test('signing in: the drive is the account\'s, $name', () async {
      final box = make();
      final e = await cloudEnv(box, folder: null);
      expect(e.source.baseUrl, '');
      final cloud = await signInToCloud(
        (page, scheme) async {
          expect(box.redirect, startsWith('$scheme:'));
          return box.approve(page);
        },
        box.type,
        'x',
      );
      expect(cloud!.account.label, 'reader@example.com');
      // Nothing is saved until a folder is picked.
      expect(e.tokens.kept, isEmpty);
      expect(await signInToCloud((_, _) async => null, box.type, 'x'), isNull);
    });
  }
}
