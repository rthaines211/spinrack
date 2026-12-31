import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:comic_reader_app/services/pdf_pages.dart';
import 'package:comic_reader_app/services/comic_info_xml.dart';
import 'package:comic_reader_app/services/rar_unpack.dart';

/// Writes a zip named [name] with [entries] (entry name → bytes).
String writeZip(Directory dir, String name, Map<String, List<int>> entries) {
  final archive = Archive();
  entries.forEach((n, bytes) => archive.addFile(ArchiveFile.bytes(n, bytes)));
  final path = p.join(dir.path, name);
  File(path).writeAsBytesSync(ZipEncoder().encodeBytes(archive));
  return path;
}

/// A stand-in for the PDF engine: [pages] pages, each drawn as its number.
/// [error] is the code it fails with, on page [failAt] or (null) on opening.
class FakePdfPages extends PdfPages {
  final int pages;
  final String? error;
  final int? failAt;
  const FakePdfPages(this.pages, {this.error, this.failAt});

  @override
  Future<int> pageCount(String path) async {
    if (error != null && failAt == null) throw PlatformException(code: error!);
    return pages;
  }

  @override
  Future<void> render(String path, int index, String out) async {
    if (index == failAt) throw PlatformException(code: error!);
    await File(out).writeAsBytes([index + 1]);
  }
}

/// A file that starts like a PDF.
String writePdf(Directory dir, String name) {
  final path = p.join(dir.path, name);
  File(path).writeAsStringSync('%PDF-1.7\nrest');
  return path;
}

void main() {
  late Directory tmp;
  late String docs;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('local_import');
    docs = p.join(tmp.path, 'docs');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('parseImportName', () {
    final cases = {
      'Saga 003.cbz': ('Saga', '3'),
      'Saga (2012) 003 (digital) [group].cbz': ('Saga', '3'),
      'Saga #12.cbz': ('Saga', '12'),
      'Saga_v2.cbz': ('Saga', '2'),
      'Saga Vol. 10.cbz': ('Saga', '10'),
      'X-Men - 001.cbz': ('X-Men', '1'),
      '100 Bullets 000.cbz': ('100 Bullets', '0'),
      'Akira 1.5.cbz': ('Akira', '1.5'),
      '2000 AD.cbz': ('2000 AD', null),
      'Watchmen.cbz': ('Watchmen', null),
      '001.cbz': ('001', null),
      // A story's title after the number.
      'Saga 001 - The Beginning (2012).cbz': ('Saga', '1'),
      'Saga #12 - The End.cbz': ('Saga', '12'),
      'Saga v01 #003 - Three.cbz': ('Saga v01', '3'),
      'Saga Vol. 2 - Two.cbz': ('Saga', '2'),
      'Saga – 001 – One.cbz': ('Saga', '1'),
      'Saga – 001.cbz': ('Saga', '1'),
      // The number may be the name's own.
      'Batman 66 - The Lost Episode.cbz': ('Batman 66 - The Lost Episode', null),
      'Blade Runner 2049 - Art.cbz': ('Blade Runner 2049 - Art', null),
      'Star Wars 001 - Dark Times 002.cbz': ('Star Wars 001 - Dark Times', '2'),
      '001 - Saga.cbz': ('001 - Saga', null),
      'Saga #1 of 6.cbz': ('Saga', '1'),
      'Saga 01 of 06 (2012).cbz': ('Saga', '1'),
      'Saga-001.cbz': ('Saga', '1'),
      'Saga.001.cbz': ('Saga', '1'),
      'Saga T01.cbz': ('Saga', '1'),
      'Saga c012.cbz': ('Saga', '12'),
      'Batman 2016-06-05.cbz': ('Batman 2016-06-05', null),
      'Catch-22.cbz': ('Catch-22', null),
      'Saga 001 {2012}.cbz': ('Saga', '1'),
      // Other digits, and marks for right-to-left text.
      'ساغا ٠٠٣.cbz': ('ساغا', '3'),
      'गाथा ०१२.cbz': ('गाथा', '12'),
      'Saga ００３.cbz': ('Saga', '3'),
      'シリーズ２ 003.cbz': ('シリーズ２', '3'),
      'ワンピース 第01巻.cbz': ('ワンピース', '1'),
      '\u202bساغا 003\u202c.cbz': ('ساغا', '3'),
    };
    cases.forEach((file, want) {
      test(file, () {
        final got = parseImportName(file);
        expect((got.series, got.number), want);
      });
    });
  });

  test('an odd name imports into its series', () async {
    final zip = writeZip(tmp, 'Saga-003.cbz', {'1.jpg': [1]});
    final got = await importCbz(cbzPath: zip, docsDir: docs, sourceId: 'local');
    expect((got.seriesName, got.number), ('Saga', '3'));
  });

  // Clouds and OPDS make series ids from these on every sync.
  test('parseComicFileName answers as it did in 1.3', () {
    for (final name in [
      'Saga-003', 'Saga.003', 'Saga T03', 'Saga 003 - Title', 'Saga #3 of',
      'Saga ００３', 'ワンピース 第01巻', //
    ]) {
      final got = parseComicFileName('$name.cbz');
      expect((got.series, got.number), (name, null));
    }
  });

  test('compareNatural orders digit runs as numbers', () {
    final names = ['p10.jpg', 'P2.jpg', 'p1.jpg', 'a/p3.jpg']..sort(compareNatural);
    expect(names, ['a/p3.jpg', 'p1.jpg', 'P2.jpg', 'p10.jpg']);
  });

  test('localId is stable, case-blind and safe as a directory name', () {
    expect(localId('c', 'Saga 003'), localId('c', 'saga 003'));
    expect(localId('c', 'Saga 003'), isNot(localId('c', 'Saga 004')));
    expect(localId('c', '日本語/..'), matches(RegExp(r'^c[0-9a-f]{16}$')));
  });

  test('imports pages in natural order into the downloads layout', () async {
    final zip = writeZip(tmp, 'Saga 003.cbz', {
      'Saga/page10.jpg': [10],
      'Saga/page2.png': [2, 2],
      'Saga/page1.JPG': [1],
      '__MACOSX/Saga/._page1.jpg': [9],
      'Saga/.hidden.jpg': [9],
      'Saga/notes.txt': [9],
      'ComicInfo.xml': [9],
    });
    final got = await importCbz(cbzPath: zip, docsDir: docs, sourceId: 'local');

    expect(got.seriesName, 'Saga');
    expect(got.number, '3');
    expect(got.pageCount, 3);
    final dir = p.join(docs, 'downloads', 'local', got.comicId);
    expect(isDownloadComplete(dir), true);
    final pages = Directory(p.join(dir, 'pages')).listSync().map((f) => p.basename(f.path)).toSet();
    expect(pages, {'001.jpg', '002.png', '003.jpg'});
    expect(File(p.join(dir, 'pages', '001.jpg')).readAsBytesSync(), [1]);
    expect(File(p.join(dir, 'pages', '002.png')).readAsBytesSync(), [2, 2]);
    expect(File(p.join(dir, 'pages', '003.jpg')).readAsBytesSync(), [10]);

    final meta = jsonDecode(File(p.join(dir, 'metadata.json')).readAsStringSync());
    expect(meta['series_id'], got.seriesId);
    expect(meta['series_name'], 'Saga');
    expect(meta['comic_name'], 'Saga 003');
    expect(meta['page_count'], 3);
    expect(meta['size_bytes'], 4);
    // The first page is the series cover, where the Library tile looks.
    expect(File(p.join(docs, 'covers', 'local', '${got.seriesId}.jpg')).readAsBytesSync(), [1]);
  });

  test('a second issue keeps the series cover', () async {
    final a = await importCbz(
        cbzPath: writeZip(tmp, 'Saga 001.cbz', {'1.jpg': [1]}), docsDir: docs, sourceId: 'local');
    final b = await importCbz(
        cbzPath: writeZip(tmp, 'Saga 002.cbz', {'1.jpg': [2]}), docsDir: docs, sourceId: 'local');
    expect(b.seriesId, a.seriesId);
    expect(b.comicId, isNot(a.comicId));
    expect(File(p.join(docs, 'covers', 'local', '${a.seriesId}.jpg')).readAsBytesSync(), [1]);
  });

  Future<LocalImportError> errorOf(String zip) async {
    try {
      await importCbz(cbzPath: zip, docsDir: docs, sourceId: 'local');
    } on LocalImportException catch (e) {
      expect(e.fileName, p.basename(zip));
      return e.error;
    }
    fail('import of $zip did not throw');
  }

  /// Every file under the temp dir except the source zips.
  List<String> written() => tmp
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => p.relative(f.path, from: tmp.path))
      .where((f) => !f.endsWith('.cbz'))
      .toList();

  test('entries that would leave the comic directory are refused', () async {
    final zip = writeZip(tmp, 'Evil 001.cbz', {
      '../../../evil.jpg': [6],
      '/abs/evil.jpg': [6],
      'a/../../evil2.jpg': [6],
      r'..\evil3.jpg': [6],
      'ok.jpg': [1],
    });
    final got = await importCbz(cbzPath: zip, docsDir: docs, sourceId: 'local');
    expect(got.pageCount, 1);
    final dir = p.join('docs', 'downloads', 'local', got.comicId);
    expect(written()..sort(), [
      p.join('docs', 'covers', 'local', '${got.seriesId}.jpg'),
      p.join(dir, 'metadata.json'),
      p.join(dir, 'pages', '001.jpg'),
    ]);
  });

  test('a zip with only traversal entries has no images', () async {
    final zip = writeZip(tmp, 'Evil 002.cbz', {'../evil.jpg': [6]});
    expect(await errorOf(zip), LocalImportError.noImages);
    expect(written(), isEmpty);
  });

  test('a zip with no images fails and leaves nothing behind', () async {
    final zip = writeZip(tmp, 'Notes.cbz', {'readme.txt': [1], 'ComicInfo.xml': [2]});
    expect(await errorOf(zip), LocalImportError.noImages);
    expect(written(), isEmpty);
  });

  test('a file that is not a zip fails', () async {
    final rar = p.join(tmp.path, 'Old 001.cbz');
    File(rar).writeAsBytesSync(utf8.encode('Rar!\x1a\x07\x00 not a zip at all'));
    expect(await errorOf(rar), LocalImportError.notAZip);
    final empty = p.join(tmp.path, 'Empty.cbz');
    File(empty).writeAsBytesSync([]);
    expect(await errorOf(empty), LocalImportError.notAZip);
    // Starts like a zip, then garbage.
    final cut = p.join(tmp.path, 'Cut 001.cbz');
    File(cut).writeAsBytesSync([0x50, 0x4b, 0x03, 0x04, 1, 2, 3, 4, 5, 6]);
    expect(await errorOf(cut), anyOf(LocalImportError.notAZip, LocalImportError.noImages));
    expect(written(), isEmpty);
  });

  test('the same file name twice is already imported', () async {
    final zip = writeZip(tmp, 'Saga 003.cbz', {'1.jpg': [1]});
    await importCbz(cbzPath: zip, docsDir: docs, sourceId: 'local');
    expect(await errorOf(zip), LocalImportError.alreadyImported);
    // The first import is untouched.
    final dir = p.join(docs, 'downloads', 'local', localId('c', 'Saga 003'));
    expect(isDownloadComplete(dir), true);
  });

  test('a half-finished import is replaced', () async {
    final dir = p.join(docs, 'downloads', 'local', localId('c', 'Saga 003'));
    File(p.join(dir, 'pages', '7.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync([7]);
    final zip = writeZip(tmp, 'Saga 003.cbz', {'1.jpg': [1]});
    final got = await importCbz(cbzPath: zip, docsDir: docs, sourceId: 'local');
    expect(got.pageCount, 1);
    expect(File(p.join(dir, 'pages', '7.jpg')).existsSync(), false);
  });

  test('a zip that unpacks to more than the ceiling is too large', () async {
    final zip = writeZip(tmp, 'Big 001.cbz', {'1.jpg': [1, 1], '2.jpg': [2, 2]});
    await expectLater(
        importCbzFile(zip, docs, 'local', maxBytes: 3),
        throwsA(isA<LocalImportException>()
            .having((e) => e.error, 'error', LocalImportError.tooLarge)));
    expect(written(), isEmpty);
    // At the ceiling is fine.
    expect((await importCbzFile(zip, docs, 'local', maxBytes: 4)).pageCount, 2);
    expect(maxUnpackedBytes, 4 * 1024 * 1024 * 1024);
  });

  test('any failure, not only a bad zip, leaves no partial comic', () async {
    // The covers directory can't be made: a plain file is in the way.
    File(p.join(docs, 'covers'))
      ..createSync(recursive: true)
      ..writeAsStringSync('in the way');
    final zip = writeZip(tmp, 'Saga 001.cbz', {'1.jpg': [1]});
    await expectLater(importCbzFile(zip, docs, 'local'),
        throwsA(isA<FileSystemException>()));
    expect(Directory(p.join(docs, 'downloads', 'local', localId('c', 'Saga 001')))
        .existsSync(), false);
  });

  group('PDF', () {
    String comicDir(String name) =>
        p.join(docs, 'downloads', 'local', localId('c', name));

    Future<LocalImportError> pdfError(PdfPages pdf) async {
      try {
        await importCbz(
            cbzPath: writePdf(tmp, 'Saga 001.pdf'),
            docsDir: docs,
            sourceId: 'local',
            pdf: pdf);
      } on LocalImportException catch (e) {
        expect(e.fileName, 'Saga 001.pdf');
        expect(Directory(comicDir('Saga 001')).existsSync(), false,
            reason: 'nothing is left behind');
        return e.error;
      }
      fail('the import succeeded');
    }

    test('a PDF imports its pages in order and counts them', () async {
      final seen = <(int, int)>[];
      final got = await importCbz(
          cbzPath: writePdf(tmp, 'Saga 001.pdf'),
          docsDir: docs,
          sourceId: 'local',
          pdf: const FakePdfPages(12),
          onPage: (done, total) => seen.add((done, total)));
      expect((got.seriesName, got.number, got.pageCount), ('Saga', '1', 12));
      expect(seen, [for (var i = 1; i <= 12; i++) (i, 12)]);
      final dir = comicDir('Saga 001');
      expect(isDownloadComplete(dir), true);
      for (var i = 0; i < 12; i++) {
        expect(
            File(p.join(dir, 'pages', '${pageFileName(i)}.jpg'))
                .readAsBytesSync(),
            [i + 1]);
      }
      expect(
          File(p.join(docs, 'covers', 'local', '${got.seriesId}.jpg'))
              .readAsBytesSync(),
          [1]);
    });

    test('the first bytes decide, not the extension', () async {
      final got = await importCbz(
          cbzPath: writePdf(tmp, 'Saga 001.cbz'),
          docsDir: docs,
          sourceId: 'local',
          pdf: const FakePdfPages(2));
      expect(got.pageCount, 2);
      final zip = writeZip(tmp, 'Saga 002.pdf', {'1.jpg': [1]});
      expect(
          (await importCbz(
                  cbzPath: zip,
                  docsDir: docs,
                  sourceId: 'local',
                  pdf: const FakePdfPages(9)))
              .pageCount,
          1);
    });

    test('isPdf', () {
      expect(isPdf('%PDF-1.4'.codeUnits), true);
      expect(isPdf('\n\n%PDF-2.0'.codeUnits), true);
      expect(isPdf('PK\x03\x04book.pdf%PDF-1.4'.codeUnits), false,
          reason: 'a zip holding a PDF is a zip');
      expect(isPdf(const []), false);
    });

    test('locked, damaged and empty PDFs say so and leave nothing', () async {
      expect(await pdfError(const FakePdfPages(3, error: 'locked')),
          LocalImportError.encrypted);
      expect(await pdfError(const FakePdfPages(3, error: 'damaged')),
          LocalImportError.damagedPdf);
      expect(await pdfError(const FakePdfPages(3, error: 'page', failAt: 2)),
          LocalImportError.damagedPdf);
      expect(await pdfError(const FakePdfPages(0)), LocalImportError.noImages);
    });

    test('a full disk is not blamed on the file', () async {
      await expectLater(
          importCbz(
              cbzPath: writePdf(tmp, 'Saga 001.pdf'),
              docsDir: docs,
              sourceId: 'local',
              pdf: const FakePdfPages(3, error: 'write', failAt: 1)),
          throwsA(isA<PlatformException>()));
      expect(Directory(comicDir('Saga 001')).existsSync(), false);
    });

    test('a PDF that draws past the ceiling is too large', () async {
      final pages = p.join(tmp.path, 'pages');
      await expectLater(
          drawPdf(writePdf(tmp, 'Saga 001.pdf'), pages, const FakePdfPages(5),
              maxBytes: 3),
          throwsA(isA<LocalImportException>()
              .having((e) => e.error, 'error', LocalImportError.tooLarge)));
      expect(Directory(pages).listSync(), hasLength(4),
          reason: 'it stops at the page that went over');
    });
  });

  group('CBR', () {
    /// A copy of fixture [name] in the temp dir, named [as].
    String rar(String name, {String? as}) => File('test/fixtures/rar/$name')
        .copySync(p.join(tmp.path, as ?? name))
        .path;
    final png = [0x89, 0x50, 0x4e, 0x47];
    String comicDir(String name) =>
        p.join(docs, 'downloads', 'local', localId('c', name));

    test('a CBR imports its pages in order', () async {
      final got = await importCbz(
          cbzPath: rar('synthetic_comic.cbr', as: 'Saga 001.cbr'),
          docsDir: docs,
          sourceId: 'local');
      expect((got.seriesName, got.number, got.pageCount), ('Saga', '1', 3));
      final dir = comicDir('Saga 001');
      expect(isDownloadComplete(dir), true);
      final pages = Directory(p.join(dir, 'pages'))
          .listSync()
          .map((f) => p.basename(f.path))
          .toList()
        ..sort();
      expect(pages, ['001.png', '002.png', '003.png']);
      for (final f in pages) {
        expect(File(p.join(dir, 'pages', f)).readAsBytesSync().take(4), png);
      }
      expect(File(p.join(docs, 'covers', 'local', '${got.seriesId}.jpg'))
          .existsSync(), true);
    });

    test('a CBR that is really a ZIP imports', () async {
      final zip = writeZip(tmp, 'Saga 001.cbr', {'1.jpg': [1]});
      final got = await importCbz(cbzPath: zip, docsDir: docs, sourceId: 'local');
      expect(got.pageCount, 1);
    });

    test('a CBZ that is really a RAR imports', () async {
      final got = await importCbz(
          cbzPath: rar('synthetic_comic.cbr', as: 'Saga 001.cbz'),
          docsDir: docs,
          sourceId: 'local');
      expect(got.pageCount, 3);
    });

    test('the same comic as CBZ then CBR is already imported', () async {
      await importCbz(
          cbzPath: writeZip(tmp, 'Saga 001.cbz', {'1.jpg': [1]}),
          docsDir: docs,
          sourceId: 'local');
      expect(await errorOf(rar('synthetic_comic.cbr', as: 'Saga 001.cbr')),
          LocalImportError.alreadyImported);
    });

    test('password-protected files say so', () async {
      expect(await errorOf(rar('encrypted.rar', as: 'Locked 001.cbr')),
          LocalImportError.encrypted);
      expect(await errorOf(rar('encrypted_headers.rar', as: 'Locked 002.cbr')),
          LocalImportError.encrypted);
      expect(Directory(p.join(docs, 'downloads')).existsSync(), false);
    });

    test('a RAR with no images', () async {
      expect(await errorOf(rar('best_solid.rar', as: 'Notes 001.cbr')),
          LocalImportError.noImages);
      expect(Directory(comicDir('Notes 001')).existsSync(), false);
    });

    test('a truncated CBR fails and leaves nothing behind', () async {
      final whole = File('test/fixtures/rar/synthetic_comic.cbr').readAsBytesSync();
      final cut = p.join(tmp.path, 'Cut 001.cbr');
      File(cut).writeAsBytesSync(whole.sublist(0, 600));
      expect(await errorOf(cut), LocalImportError.notAZip);
      expect(Directory(comicDir('Cut 001')).existsSync(), false);
    });

    test('a CBR over the ceiling is too large', () async {
      await expectLater(
          importCbzFile(rar('synthetic_comic.cbr', as: 'Big 001.cbr'), docs, 'local',
              maxBytes: 3),
          throwsA(isA<LocalImportException>()
              .having((e) => e.error, 'error', LocalImportError.tooLarge)));
      expect(Directory(comicDir('Big 001')).existsSync(), false);
    });

    test('a solid RAR over its limit is refused before anything is unpacked',
        () async {
      final dir = p.join(tmp.path, 'pages');
      await expectLater(
          unpackRar(rar('best_solid.rar'), dir, maxSolidBytes: 1),
          throwsA(isA<LocalImportException>()
              .having((e) => e.error, 'error', LocalImportError.tooLarge)));
      expect(Directory(dir).existsSync(), false);
      expect(maxSolidRarBytes, 512 * 1024 * 1024);
    });

    /// A RAR4 of [files], stored as they are.
    String storedRar(String name, List<(String, List<int>)> files) {
      List<int> le(int v, int n) => [for (var i = 0; i < n; i++) v >> 8 * i & 255];
      List<int> block(List<int> body) => [...le(getCrc32(body) & 0xffff, 2), ...body];
      final path = p.join(tmp.path, name);
      File(path).writeAsBytesSync([
        ...ascii.encode('Rar!'), 0x1a, 7, 0, //
        ...block([0x73, ...le(0, 2), ...le(13, 2), ...le(0, 6)]),
        for (final (name, data) in files) ...[
          ...block([
            0x74, ...le(0x8000, 2), ...le(32 + name.length, 2),
            ...le(data.length, 4), ...le(data.length, 4), 3,
            ...le(getCrc32(data), 4), ...le(0, 4), 20, 0x30,
            ...le(name.length, 2), ...le(0x81a4, 4), ...ascii.encode(name),
          ]),
          ...data,
        ],
      ]);
      return path;
    }

    test('a CBR keeps what its ComicInfo.xml says', () async {
      final xml = ascii.encode('<ComicInfo><Title>The Lamp</Title>'
          '<Number>4</Number><Writer>Ines Calder</Writer></ComicInfo>');
      for (final (i, files) in [
        [('1.jpg', [1, 2]), ('ComicInfo.xml', xml)],
        [('ComicInfo.xml', xml), ('1.jpg', [1, 2])],
      ].indexed) {
        final got = await importCbz(
            cbzPath: storedRar('Moth $i.cbr', files),
            docsDir: docs,
            sourceId: 'local');
        expect(got.pageCount, 1);
        final meta = jsonDecode(File(p.join(docs, 'downloads', 'local',
                got.comicId, 'metadata.json')).readAsStringSync()) as Map;
        final info = meta['info'] as Map;
        expect((info['title'], info['number'], info['writer']),
            ('The Lamp', '4', 'Ines Calder'));
      }
    });

    test('a CBR opens when its ComicInfo.xml is broken or huge', () async {
      for (final (i, xml) in [
        ascii.encode('<ComicInfo><Title>'),
        List.filled(maxComicInfoBytes + 1, 32),
      ].indexed) {
        final got = await unpackRar(
            storedRar('Bad $i.cbr', [('1.jpg', [1]), ('ComicInfo.xml', xml)]),
            p.join(tmp.path, 'bad$i'));
        expect(got.pageCount, 1);
        expect(got.info, isEmpty);
      }
    });

    /// A copy of fixture [name] with the bytes from [at] on replaced by
    /// [bytes]. Header checksums stay wrong: koni doesn't check them.
    String patched(String name, Map<int, List<int>> at, {String? as}) {
      final data = File('test/fixtures/rar/$name').readAsBytesSync();
      at.forEach((from, bytes) => data.setAll(from, bytes));
      final path = p.join(tmp.path, as ?? name);
      File(path).writeAsBytesSync(data);
      return path;
    }

    Matcher failsWith(LocalImportError error) => throwsA(
        isA<LocalImportException>().having((e) => e.error, 'error', error));

    // synthetic_comic.cbr: where each page's compression info stands (0x180
    // in two bytes of seven bits: method 3, not solid, a 128 KB dictionary).
    const compressionInfo = [0x8f, 0x1de, 0x2ca];

    test('a file marked solid counts as solid when its archive is not',
        () async {
      final dir = p.join(tmp.path, 'pages');
      for (final path in [
        patched('solid_rar4.rar', {10: [0]}), // main header, flags
        patched('best_solid.rar', {16: [0]}), // main header, archive flags
      ]) {
        await expectLater(unpackRar(path, dir, maxSolidBytes: 1),
            failsWith(LocalImportError.tooLarge));
      }
      expect(Directory(dir).existsSync(), false);
    });

    test('a page that declares too much is refused before it is unpacked',
        () async {
      final dir = p.join(tmp.path, 'pages');
      final cbr = rar('synthetic_comic.cbr');
      await expectLater(unpackRar(cbr, dir, maxPageBytes: 1031),
          failsWith(LocalImportError.tooLarge));
      expect(Directory(dir).existsSync(), false);
      expect((await unpackRar(cbr, dir, maxPageBytes: 1032)).pageCount, 3);
      expect(maxRarPageBytes, 128 * 1024 * 1024);
    });

    test('a dictionary that declares 4 GB is refused before it is made',
        () async {
      final dir = p.join(tmp.path, 'pages');
      final path = patched('synthetic_comic.cbr', {
        // 0x180 | 15 << 10: the same method, the biggest dictionary.
        compressionInfo.first: [0x80, 0x7b],
      });
      await expectLater(
          unpackRar(path, dir), failsWith(LocalImportError.tooLarge));
      expect(Directory(dir).existsSync(), false);
    });

    test('a solid comic gives the same pages', () async {
      final plain = p.join(tmp.path, 'plain'), solid = p.join(tmp.path, 'solid');
      await unpackRar(rar('synthetic_comic.cbr'), plain);
      final path = patched(
          'synthetic_comic.cbr',
          {
            // Pages 2 and 3 carry on from page 1: 0x180 | 0x40.
            for (final at in compressionInfo.skip(1)) at: [0xc0, 0x03],
          },
          as: 'solid.cbr');
      // The solid limit applies, so the patch did make it solid.
      await expectLater(unpackRar(path, solid, maxSolidBytes: 1),
          failsWith(LocalImportError.tooLarge));
      final got = await unpackRar(path, solid);
      expect((got.pageCount, got.firstPage), (3, p.join(solid, '001.png')));
      for (final f in ['001.png', '002.png', '003.png']) {
        expect(File(p.join(solid, f)).readAsBytesSync(),
            File(p.join(plain, f)).readAsBytesSync());
      }
    });

    test('real solid RARs, their text files taken for pages', () async {
      final dir = p.join(tmp.path, 'pages5'), dir4 = p.join(tmp.path, 'pages4');
      List<int> bytes(String f) => File('test/fixtures/rar/$f').readAsBytesSync();
      Map<int, List<int>> asPages(String f, List<String> names) => {
            for (final n in names)
              latin1.decode(bytes(f)).indexOf('$n.txt') + n.length + 1:
                  ascii.encode('jpg'),
          };
      final hello = asPages('best_solid.rar', ['hello']);
      final got = await unpackRar(patched('best_solid.rar', hello), dir);
      expect((got.pageCount, got.size), (1, 12));
      final parts = asPages('solid_rar4.rar', [for (var i = 0; i < 5; i++) 'part$i']);
      final got4 = await unpackRar(patched('solid_rar4.rar', parts), dir4);
      expect((got4.pageCount, got4.size), (5, 3384 + 3445 + 3341 + 3305 + 3401));

      // A run longer than its 1 MB dictionary: koni would call it damaged.
      final long = patched('best_solid.rar', {
        ...hello,
        0x24: [0xff, 0xff, 0x7f], // the first file's size: 2 MB
      });
      await expectLater(unpackRar(long, p.join(tmp.path, 'long')),
          failsWith(LocalImportError.unsupported));
    });

    test('a RAR4 whose size leads back to its own header ends', () async {
      const name = '1.jpg';
      final header = ByteData(45)
        ..setUint8(2, 0x74) // file
        ..setUint16(3, 0x8100, Endian.little) // with 64-bit sizes
        ..setUint16(5, 45, Endian.little)
        ..setUint32(7, 0x100000000 - 45, Endian.little) // packed: -45
        ..setUint32(11, 1, Endian.little)
        ..setUint8(24, 29)
        ..setUint8(25, 0x30)
        ..setUint16(26, name.length, Endian.little)
        ..setUint32(32, 0xffffffff, Endian.little);
      final path = p.join(tmp.path, 'Loop 001.cbr');
      File(path).writeAsBytesSync([
        ...File('test/fixtures/rar/solid_rar4.rar').readAsBytesSync().take(20),
        ...header.buffer.asUint8List().take(40),
        ...ascii.encode(name),
      ]);
      expect(await errorOf(path), LocalImportError.notAZip);
    });

    test('isRar', () {
      List<int> head(String f) => File('test/fixtures/rar/$f').readAsBytesSync();
      expect(isRar(head('synthetic_comic.cbr')), true);
      expect(isRar(head('solid_rar4.rar')), true);
      expect(isRar([0x50, 0x4b, 3, 4]), false);
      expect(isRar([]), false);
    });
  });
}
