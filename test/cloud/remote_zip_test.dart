import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:comic_reader_app/services/cloud/remote_zip.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_dropbox.dart' show cbz;

/// Reads [file] by range, and says how much was read.
class _File {
  _File(this.file);
  final Uint8List file;
  int read = 0, calls = 0;

  Future<({Uint8List bytes, int total})> call(
      {int? start, required int length}) async {
    final a = start ?? max(0, file.length - length);
    final b = min(file.length, a + length);
    calls++;
    read += max(0, b - a);
    return (bytes: Uint8List.sublistView(file, min(a, b), b), total: file.length);
  }
}

List<int> _noise(int n, [int seed = 1]) {
  final r = Random(seed);
  return [for (var i = 0; i < n; i++) r.nextInt(256)];
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('remote_zip'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// The pages of [zip] as an import unpacks them.
  List<List<int>> unpacked(Uint8List zip) {
    final f = File('${tmp.path}/x.cbz')..writeAsBytesSync(zip);
    final out = '${tmp.path}/pages';
    if (Directory(out).existsSync()) Directory(out).deleteSync(recursive: true);
    unpackCbzSync(f.path, out);
    final files = Directory(out).listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    return [for (final f in files) f.readAsBytesSync()];
  }

  final names = {
    'Saga/page10.jpg': _noise(9000, 1),
    'Saga/page2.jpg': utf8.encode('two' * 5000),
    'Saga/page1.PNG': _noise(400, 3),
    'Saga/notes.txt': utf8.encode('no'),
    '__MACOSX/Saga/._page1.jpg': [1],
    'Saga/é 3.webp': _noise(70000, 4),
  };

  test('has the pages an import has, in the same order', () async {
    for (final store in [true, false]) {
      final zip = cbz(names, store: store, info: '<ComicInfo/>');
      final file = _File(zip);
      final remote = await RemoteZip.open(file.call);
      final pages = [for (final p in remote.pages) await remote.bytes(p)];
      expect(pages, unpacked(zip), reason: 'store $store');
      expect(utf8.decode(await remote.bytes(remote.comicInfo!)), '<ComicInfo/>');
    }
  });

  test('a page of a big comic costs that page, not the comic', () async {
    final zip = cbz({
      for (var i = 0; i < 30; i++) 'p$i.jpg': _noise(200000, i),
    }, store: true);
    final file = _File(zip);
    final remote = await RemoteZip.open(file.call);
    expect(remote.pages.length, 30);
    expect(file.read, lessThan(70000));
    file.read = 0;
    await remote.bytes(remote.pages[17]);
    expect(file.read, lessThan(202000));
  });

  test('a long list of files, and something in front of the zip', () async {
    final zip = cbz({
      for (var i = 0; i < 1500; i++) 'folder with a long name/$i.jpg': [i & 255, 7],
    });
    final shifted = Uint8List.fromList([..._noise(333), ...zip]);
    for (final z in [zip, shifted]) {
      final remote = await RemoteZip.open(_File(z).call);
      expect(remote.pages.length, 1500);
      expect(await remote.bytes(remote.pages[1201]), [1201 & 255, 7]);
    }
  });

  test('a zip64 list, as tools write for any size', () async {
    final page = utf8.encode('a page');
    final zip = _zip64('01.jpg', page);
    final remote = await RemoteZip.open(_File(zip).call);
    expect(await remote.bytes(remote.pages.single), page);
  });

  Future<void> refused(Uint8List file) async {
    await expectLater(() async {
      final z = await RemoteZip.open(_File(file).call);
      for (final p in z.pages) {
        await z.bytes(p);
      }
    }(), throwsA(isA<NotRemoteZip>()));
  }

  test('says so when it is no such zip', () async {
    await refused(Uint8List(0));
    await refused(Uint8List.fromList(_noise(100000)));
    await refused(
        File('test/fixtures/rar/synthetic_comic.cbr').readAsBytesSync());
    // Cut off: the list is at the end.
    final zip = cbz(names);
    await refused(Uint8List.sublistView(zip, 0, zip.length - 60));
    // A password.
    final locked = cbz({'1.jpg': [1, 2, 3]});
    final list = _find(locked, [0x50, 0x4b, 1, 2]);
    locked[list + 8] |= 1;
    await refused(locked);
  });

  test('damage anywhere ends in an answer, never a hang or a crash', () async {
    final zip = cbz(names, info: '<ComicInfo/>');
    final r = Random(5);
    for (var i = 0; i < 400; i++) {
      final bad = Uint8List.fromList(zip);
      for (var n = 0; n < 1 + r.nextInt(6); n++) {
        // Mostly in the list, where it hurts.
        final at = r.nextBool()
            ? bad.length - 1 - r.nextInt(500)
            : r.nextInt(bad.length);
        bad[at] = r.nextInt(256);
      }
      try {
        final z = await RemoteZip.open(_File(bad).call);
        for (final p in z.pages) {
          await z.bytes(p);
        }
      } on NotRemoteZip {
        // Said so.
      }
    }
  });

  test('a page that unpacks for ever is stopped', () async {
    final zip = cbz({'1.jpg': Uint8List(140 * 1024 * 1024)});
    // It says it is small.
    final list = _find(zip, [0x50, 0x4b, 1, 2]);
    ByteData.sublistView(zip).setUint32(list + 24, 1000, Endian.little);
    await refused(zip);
  });
}

int _find(Uint8List b, List<int> mark) {
  for (var i = 0; i < b.length - mark.length; i++) {
    if ([for (var j = 0; j < mark.length; j++) b[i + j] == mark[j]]
        .every((x) => x)) {
      return i;
    }
  }
  throw StateError('not there');
}

/// One stored file with every number in the zip64 records.
Uint8List _zip64(String name, List<int> data) {
  final out = BytesBuilder();
  void n(int v, int bytes) {
    for (var i = 0; i < bytes; i++) {
      out.addByte((v >> (8 * i)) & 255);
    }
  }

  void fields(List<(int, int)> list) {
    for (final (v, b) in list) {
      n(v, b);
    }
  }

  fields([(0x04034b50, 4), (45, 2), (0, 2), (0, 2), (0, 4), (0, 4)]);
  fields([(0xffffffff, 4), (0xffffffff, 4), (name.length, 2), (20, 2)]);
  out.add(utf8.encode(name));
  fields([(1, 2), (16, 2), (data.length, 8), (data.length, 8)]);
  out.add(data);
  final list = out.length;
  fields([(0x02014b50, 4), (45, 2), (45, 2), (0, 2), (0, 2), (0, 4), (0, 4)]);
  fields([(0xffffffff, 4), (0xffffffff, 4), (name.length, 2), (28, 2), (0, 2)]);
  fields([(0, 2), (0, 2), (0, 4), (0xffffffff, 4)]);
  out.add(utf8.encode(name));
  fields([(1, 2), (24, 2), (data.length, 8), (data.length, 8), (0, 8)]);
  final size = out.length - list, rec = out.length;
  fields([(0x06064b50, 4), (44, 8), (45, 2), (45, 2), (0, 4), (0, 4)]);
  fields([(1, 8), (1, 8), (size, 8), (list, 8)]);
  fields([(0x07064b50, 4), (0, 4), (rec, 8), (1, 4)]);
  fields([(0x06054b50, 4), (0, 2), (0, 2), (0xffff, 2), (0xffff, 2)]);
  fields([(0xffffffff, 4), (0xffffffff, 4), (0, 2)]);
  return out.takeBytes();
}
