import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:comic_reader_app/services/epub.dart';
import 'package:comic_reader_app/services/local_import.dart';

import 'local_import_test.dart' show writeZip;

/// The ePUBs LCS is tested on too, made by make_epubs.py there.
const fixtures = 'test/fixtures/epub';

Matcher failsWith(EpubProblem problem) =>
    throwsA(isA<EpubException>().having((e) => e.problem, 'problem', problem));

Archive zip(Map<String, String> files) {
  final a = Archive();
  files.forEach((n, s) => a.addFile(ArchiveFile.string(n, s)));
  return ZipDecoder().decodeBytes(ZipEncoder().encodeBytes(a));
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('epub'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final expected =
      jsonDecode(File('$fixtures/expected.json').readAsStringSync())
          as Map<String, dynamic>;

  for (final MapEntry(key: name, value: want) in expected.entries) {
    test('$name as LCS reads it', () {
      final archive =
          ZipDecoder().decodeBytes(File('$fixtures/$name').readAsBytesSync());
      final error = switch (want['error']) {
        'locked' => EpubProblem.locked,
        'text' => EpubProblem.textBook,
        'empty' => EpubProblem.noPictures,
        _ => null,
      };
      if (error != null) {
        expect(() => readEpub(archive), failsWith(error));
        return;
      }
      final book = readEpub(archive);
      if (name == 'really_a_cbz.epub') {
        expect(book, isNull); // left to the CBZ import
        return;
      }
      expect([for (final page in book!.pages) page.entry.name], want['pages']);
      final d = book.details;
      expect(d.rightToLeft, want['rtl']);
      expect(d.series, want['series']);
      expect(d.number, want['number']);
      expect(d.info['title'] ?? '', want['title'] ?? '');
      expect(d.info['writer'], want['writer']);
      expect(d.info['penciller'], want['penciller']);
      expect(d.info['publisher'], want['publisher']);
      expect(d.info['summary'], want['summary']);
      expect(d.info['cover_date'], want['date']);
      expect((d.info['genres'] as List?)?.join(', '), want['genre']);
    });
  }

  test('the pages land on disk in reading order, one used twice too', () {
    final out = p.join(tmp.path, 'pages');
    final got = unpackCbzSync('$fixtures/store_manga.epub', out);
    expect(got.pageCount, 7);
    final files = Directory(out).listSync().map((f) => p.basename(f.path));
    expect(files.toSet(), {
      '001.jpg', '002.jpg', '003.png', '004.jpg', '005.jpg', '006.png', //
      '007.jpg',
    });
    final archive = ZipDecoder().decodeBytes(
        File('$fixtures/store_manga.epub').readAsBytesSync());
    final pages = (expected['store_manga.epub']['pages'] as List).cast<String>();
    for (final (i, name) in pages.indexed) {
      final file = File(
          p.join(out, '${pageFileName(i)}${p.extension(name)}'));
      expect(file.readAsBytesSync(), archive.find(name)!.readBytes(),
          reason: name);
    }
    // A picture whose name has no extension gets one.
    unpackCbzSync('$fixtures/mixed_wrappers.epub', p.join(tmp.path, 'mixed'));
    expect(File(p.join(tmp.path, 'mixed', '003.jpg')).existsSync(), isTrue);
  });

  test('damage gives a message or a comic, never anything else', () {
    final good = File('$fixtures/store_manga.epub').readAsBytesSync();
    final random = Random(1);
    final path = p.join(tmp.path, 'x.epub');
    for (var i = 0; i < 150; i++) {
      final bad = [...good];
      final at = random.nextInt(bad.length - 8);
      for (var j = at; j < at + 8; j++) {
        bad[j] ^= 0x5a;
      }
      File(path).writeAsBytesSync(bad);
      try {
        unpackCbzSync(path, p.join(tmp.path, 'out$i'));
      } on LocalImportException catch (_) {}
    }
    File(path).writeAsBytesSync(good.sublist(0, good.length ~/ 2));
    try {
      unpackCbzSync(path, p.join(tmp.path, 'half'));
    } on LocalImportException catch (_) {}
  });

  test('a web page far too big is not unpacked', () {
    expect(
        () => readEpub(zip({
              'o.opf': '<package><manifest><item id="a" href="a.xhtml"/>'
                  '</manifest><spine><itemref idref="a"/></spine></package>',
              'a.xhtml': '<html>${' ' * ((16 << 20) + 1)}',
            })),
        failsWith(EpubProblem.textBook));
  });

  test('pages that point at each other end', () {
    expect(
        () => readEpub(zip({
              'o.opf': '<package><manifest><item id="a" href="a.xhtml"/>'
                  '</manifest><spine><itemref idref="a"/></spine></package>',
              'a.xhtml': '<iframe src="b.xhtml"/>',
              'b.xhtml': '<iframe src="a.xhtml"/>',
            })),
        failsWith(EpubProblem.noPictures));
  });

  test("the other stores' locks", () {
    for (final name in ['META-INF/sinf.xml', 'META-INF/license.lcpl']) {
      expect(() => readEpub(zip({name: 'x', '1.jpg': 'x'})),
          failsWith(EpubProblem.locked));
    }
  });

  test('scanMarkup', () {
    final seen = <String>[];
    final letters = scanMarkup(
        '<?xml version="1.0"?><html><head><title>No</title></head><body>'
        '<svg:image a="x > y"/> ab&nbsp;c <!-- <img> no --><style>no</style>'
        '<title/>d<br>\n</body>',
        (name, tag) => seen.add(name));
    expect(letters, 4);
    expect(seen, ['html', 'body', 'image', 'br']);
    expect(scanMarkup('a < b', (_, _) {}), 1);
    expect(scanMarkup('<nav>never closed', (_, _) {}), 0);
  });

  group('importing', () {
    late String docs;
    setUp(() => docs = p.join(tmp.path, 'docs'));

    Future<(ImportedComic, Map<String, dynamic>)> import(
        String fixture, String as) async {
      final path = p.join(tmp.path, as);
      File('$fixtures/$fixture').copySync(path);
      final comic = await importCbz(
          cbzPath: path, docsDir: docs, sourceId: 'local');
      final meta = jsonDecode(File(p.join(docs, 'downloads', 'local',
              comic.comicId, 'metadata.json'))
          .readAsStringSync()) as Map<String, dynamic>;
      return (comic, meta);
    }

    test('a manga is filed under the series the book names', () async {
      final (comic, meta) =
          await import('store_manga.epub', '9781974700523.epub');
      expect((comic.seriesName, comic.number), ('Star Bakers', '3'));
      expect((comic.pageCount, comic.rightToLeft), (7, true));
      expect(meta['reading_direction'], 'rtl');
      expect(meta['page_count'], 7);
      expect(meta['info']['publisher'], 'Test Press');
      expect(
          File(p.join(docs, 'covers', 'local', '${comic.seriesId}.jpg'))
              .existsSync(),
          isTrue);
    });

    test('else by the file name, else by its title', () async {
      final (named, meta) = await import('mixed_wrappers.epub', 'Saga 004.epub');
      expect((named.seriesName, named.number), ('Saga', '4'));
      expect(meta.containsKey('reading_direction'), isFalse);
      final (titled, _) = await import('kcc.epub', '9780000000002.epub');
      expect((titled.seriesName, titled.number), ('Moon Dogs', '2'));
    });

    test('a zip of pictures called .epub opens as a CBZ', () async {
      final (comic, _) = await import('really_a_cbz.epub', 'Odd 001.epub');
      expect(comic.pageCount, 2);
    });

    for (final (fixture, error) in [
      ('locked.epub', LocalImportError.locked),
      ('novel.epub', LocalImportError.textBook),
      ('lettered.epub', LocalImportError.textBook),
      ('empty.epub', LocalImportError.noImages),
    ]) {
      test('$fixture says why and leaves nothing behind', () async {
        await expectLater(
            import(fixture, 'X 001.epub'),
            throwsA(isA<LocalImportException>()
                .having((e) => e.error, 'error', error)));
        final left = Directory(p.join(docs, 'downloads', 'local'));
        expect(left.existsSync() ? left.listSync() : const [], isEmpty);
      });
    }

    test('a CBZ is still a CBZ', () {
      final path = writeZip(tmp, 'A 001.cbz', {
        '10.jpg': [1], '2.jpg': [2], //
      });
      final got = unpackCbzSync(path, p.join(tmp.path, 'cbz'));
      expect(got.epub, isNull);
      expect(File(got.firstPage).readAsBytesSync(), [2]);
    });
  });
}
