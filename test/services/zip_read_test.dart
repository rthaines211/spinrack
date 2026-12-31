import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package:comic_reader_app/services/comic_info_xml.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:comic_reader_app/services/zip_read.dart';

/// [zip] with every declared unpacked size [says] in its list of files.
Uint8List lying(List<int> zip, int says) {
  final bytes = Uint8List.fromList(zip);
  final d = ByteData.sublistView(bytes);
  for (var i = 0; i + 46 <= bytes.length; i++) {
    if (d.getUint32(i, Endian.little) == 0x02014b50) {
      d.setUint32(i + 24, says, Endian.little);
    }
  }
  return bytes;
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('zip_read'));
  tearDown(() => tmp.deleteSync(recursive: true));

  String write(String name, List<int> bytes) =>
      (File(p.join(tmp.path, name))..writeAsBytesSync(bytes)).path;

  List<int> zip(Map<String, List<int>> files,
      {CompressionType type = CompressionType.deflate}) {
    final a = Archive();
    files.forEach(
        (n, b) => a.add(ArchiveFile.bytes(n, b)..compression = type));
    return ZipEncoder().encode(a);
  }

  for (final type in CompressionType.values) {
    test('${type.name}: the bytes, twice, and no more than allowed', () {
      final data = List.generate(200000, (i) => (i * i) % 251);
      final path = write('a.zip', zip({'x': data}, type: type));
      final input = InputFileStream(path);
      addTearDown(input.closeSync);
      final entry = openZip(input).files.single;
      expect(readEntry(entry, most: 200000), data);
      expect(readEntry(entry, most: 200000), data);
      expect(() => readEntry(entry, most: 199999),
          throwsA(isA<ZipEntryTooLarge>()));
    });
  }

  test('a page that unpacks to more than it says is stopped early', () {
    final path = write('Bomb 1.cbz',
        lying(zip({'1.jpg': Uint8List(64 << 20)}), 1000));
    expect(File(path).lengthSync(), lessThan(1 << 20));
    final out = p.join(tmp.path, 'pages');
    expect(
        () => unpackCbzSync(path, out, maxBytes: 1 << 20),
        throwsA(isA<LocalImportException>()
            .having((e) => e.error, 'error', LocalImportError.tooLarge)));
    expect(File(p.join(out, '001.jpg')).lengthSync(),
        lessThanOrEqualTo(1 << 20));
  });

  test('a ComicInfo.xml that unpacks to more than it says is left out', () {
    final xml = '<ComicInfo><Title>x</Title></ComicInfo>${' ' * (8 << 20)}';
    final path =
        write('a.cbz', lying(zip({'ComicInfo.xml': xml.codeUnits}), 40));
    expect(readComicInfo(path), isEmpty);
  });

  test('links are left out, and not unpacked to see where they lead', () {
    final a = Archive()
      ..add(ArchiveFile.bytes('1.jpg', [1]))
      ..add(ArchiveFile.bytes('2.jpg', [2])..mode = 0xa1ff);
    final bytes = Uint8List.fromList(ZipEncoder().encode(a));
    final d = ByteData.sublistView(bytes);
    // Made on Unix, where the mode above means a link.
    for (var i = 0; i + 46 <= bytes.length; i++) {
      if (d.getUint32(i, Endian.little) == 0x02014b50) {
        bytes[i + 5] = 3;
        if (bytes[i + 46] == '2'.codeUnitAt(0)) {
          d.setUint32(i + 38, 0xa1ff << 16, Endian.little);
        }
      }
    }
    final input = InputMemoryStream(bytes);
    expect(openZip(input).files.map((f) => f.name), ['1.jpg']);
  });

  test('an entry said to go on past the end of the file ends', () {
    final bytes = Uint8List.fromList(
        zip({'1.jpg': [1, 2, 3]}, type: CompressionType.none));
    final d = ByteData.sublistView(bytes);
    for (var i = 0; i + 46 <= bytes.length; i++) {
      if (d.getUint32(i, Endian.little) == 0x02014b50) {
        d.setUint32(i + 20, 0xfffffff0, Endian.little);
      }
    }
    final input = InputFileStream(write('a.zip', bytes));
    addTearDown(input.closeSync);
    final got = readEntry(openZip(input).files.single, most: 1 << 20);
    expect(got.take(3), [1, 2, 3]);
  });

  test('an ePUB with a cover of its own keeps the cover and page 1', () {
    List<int> picture(int s) {
      final i = img.Image(width: 64, height: 64);
      for (final px in i) {
        final v = ((px.x * s + px.y * (17 - s)) * 7) % 256;
        px.setRgb(v, v, v);
      }
      return img.encodePng(i);
    }

    final cover = picture(11), page = picture(3);
    final path = write(
        'a.epub',
        zip({
          'c.opf': '<package><manifest>'
                  '<item id="c" href="c.png" media-type="image/png" '
                  'properties="cover-image"/>'
                  '<item id="p" href="1.xhtml" '
                  'media-type="application/xhtml+xml"/>'
                  '</manifest><spine><itemref idref="p"/></spine></package>'
              .codeUnits,
          '1.xhtml': '<html><body><img src="1.png"/></body></html>'.codeUnits,
          '1.png': page,
          'c.png': cover,
        }));
    final out = p.join(tmp.path, 'pages');
    expect(unpackCbzSync(path, out).pageCount, 2);
    expect(File(p.join(out, '001.png')).readAsBytesSync(), cover);
    expect(File(p.join(out, '002.png')).readAsBytesSync(), page);
  });
}
