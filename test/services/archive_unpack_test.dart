import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package:comic_reader_app/services/archive_unpack.dart';
import 'package:comic_reader_app/services/local_import.dart';

/// CB7 and CBT, from files made by 7-Zip and GNU tar
/// (`test/fixtures/cb7/make_cb7s.sh`).
void main() {
  late Directory tmp;
  late String docs, pagesDir;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('archive_unpack');
    docs = p.join(tmp.path, 'docs');
    pagesDir = p.join(tmp.path, 'pages');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  List<int> bytes(String f) => File('test/fixtures/cb7/$f').readAsBytesSync();
  String write(String name, List<int> data) =>
      (File(p.join(tmp.path, name))..writeAsBytesSync(data)).path;
  Future<ImportedComic> import(String path) =>
      importCbz(cbzPath: path, docsDir: docs, sourceId: 'local');
  Matcher failsWith(LocalImportError error) => throwsA(
      isA<LocalImportException>().having((e) => e.error, 'error', error));

  /// Which page of the fixture each picture in [dir] is, in the order of the
  /// file names.
  List<num> pagesIn(String dir) {
    final files = Directory(dir).listSync().cast<File>()
      ..sort((a, b) => a.path.compareTo(b.path));
    return [
      for (final f in files)
        img.decodePng(f.readAsBytesSync())!.getPixel(0, 0).r / 40,
    ];
  }

  for (final file in [
    'solid.cb7', 'not_solid.cb7', 'stored.cb7', //
    'gnu.cbt', 'v7.cbt', 'pax.cbt',
  ]) {
    test('$file imports its pages in order, with its details', () async {
      final ext = p.extension(file);
      final got = await import(write('Saga 001$ext', bytes(file)));
      expect((got.seriesName, got.number, got.pageCount), ('Saga', '1', 3));
      final dir = p.join(docs, 'downloads', 'local', got.comicId);
      expect(pagesIn(p.join(dir, 'pages')), [1, 2, 3]);
      final meta =
          jsonDecode(File(p.join(dir, 'metadata.json')).readAsStringSync());
      expect(meta['info'], containsPair('publisher', 'Image'));
    });
  }

  test('the first bytes decide, not the name', () async {
    expect((await import(write('A 001.cbz', bytes('solid.cb7')))).pageCount, 3);
    expect((await import(write('A 002.cbr', bytes('gnu.cbt')))).pageCount, 3);
    expect((await import(write('A 003.cb7', bytes('gnu.cbt')))).pageCount, 3);
  });

  test('what cannot be opened says why and leaves nothing', () async {
    for (final (file, error) in [
      ('encrypted.cb7', LocalImportError.encrypted),
      ('encrypted_names.cb7', LocalImportError.encrypted),
      ('ppmd.cb7', LocalImportError.unsupported),
      ('no_pictures.cb7', LocalImportError.noImages),
    ]) {
      await expectLater(
          import(write('Saga 001.cb7', bytes(file))), failsWith(error),
          reason: file);
    }
    for (final (file, keep) in [('solid.cb7', 200), ('gnu.cbt', 1050)]) {
      await expectLater(
          import(write('Cut 001${p.extension(file)}',
              bytes(file).sublist(0, keep))),
          failsWith(LocalImportError.notAZip),
          reason: file);
    }
    final left = Directory(p.join(docs, 'downloads', 'local'));
    expect(left.existsSync() ? left.listSync() : const [], isEmpty);
  });

  test('a block over the limit is refused before it is unpacked', () async {
    final path = write('Saga 001.cb7', bytes('solid.cb7'));
    await expectLater(unpackSevenZipOrTar(path, pagesDir, maxBlockBytes: 200),
        failsWith(LocalImportError.tooLarge));
    expect(maxSevenZipBlockBytes, 512 * 1024 * 1024);
  });

  test('pages over the ceiling are refused before any is written', () async {
    for (final file in ['solid.cb7', 'gnu.cbt']) {
      await expectLater(
          unpackArchive(write(file, bytes(file)), pagesDir, maxBytes: 100),
          failsWith(LocalImportError.tooLarge));
      expect(Directory(pagesDir).existsSync(), false);
    }
  });

  test('a damaged file never fails with anything but an import error',
      () async {
    final random = Random(7);
    for (final file in ['solid.cb7', 'not_solid.cb7', 'gnu.cbt', 'pax.cbt']) {
      for (var i = 0; i < 150; i++) {
        final data = [...bytes(file)];
        for (var n = 0; n < 3; n++) {
          data[8 + random.nextInt(data.length - 8)] = random.nextInt(256);
        }
        try {
          await unpackSevenZipOrTar(write('Bad.cb7', data), pagesDir);
        } on LocalImportException {
          // What it should say.
        }
        final dir = Directory(pagesDir);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    }
  });

  test('isSevenZip and isTar', () {
    expect(isSevenZip(bytes('solid.cb7')), true);
    expect(isSevenZip(bytes('gnu.cbt')), false);
    expect(isSevenZip([]), false);
    for (final f in ['gnu.cbt', 'v7.cbt', 'pax.cbt']) {
      expect(isTar(bytes(f)), true, reason: f);
    }
    expect(isTar(bytes('solid.cb7')), false);
    expect(isTar(List.filled(1024, 0)), false);
    expect(isTar([]), false);
  });

  test('a TAR that holds a PDF is still a TAR', () {
    final data = [...bytes('gnu.cbt')]..setAll(600, ascii.encode('%PDF-1.7'));
    expect(isPdf(data), false);
  });
}
