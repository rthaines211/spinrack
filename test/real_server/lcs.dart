import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;

/// The LCS program to test against, built from the server's own repo:
/// tools/real_server_tests.sh does that and sets this. Null in the everyday
/// suite, which skips these tests.
final lcsProgram = Platform.environment['LCS_SERVER'];

const lcsPassword = 'the right password';

/// How the server makes a comic's id: its path in the library, encoded.
String idOf(String path) => base64Url.encode(utf8.encode(path)).replaceAll('=', '');

/// A running LCS with a made-up library of its own.
class RealLcs {
  RealLcs._(this.dir, this.url, this._process);

  final Directory dir;
  final String url;
  final Process _process;

  Map<String, String> login([String password = lcsPassword]) =>
      {'Authorization': 'Basic ${base64Encode(utf8.encode('spinrack:$password'))}'};

  File get log => File('${dir.path}/server.log');

  /// [open]: without a password, for what can't send one in a test.
  static Future<RealLcs> start({bool open = false}) async {
    final dir = Directory.systemTemp.createTempSync('real_lcs_');
    writeLibrary(Directory('${dir.path}/comics'));
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    final config = File('${dir.path}/config.yaml')
      ..writeAsStringSync(jsonEncode({
        'port': port,
        'comic_dirs': ['${dir.path}/comics'],
        'db_path': '${dir.path}/gutter.db',
        'cover_dir': '${dir.path}/covers',
        'writeback_disabled': true,
      }));
    final process = await Process.start(lcsProgram!, ['-config', config.path],
        workingDirectory: dir.path,
        // None of this computer's settings: they could name a real library.
        includeParentEnvironment: false,
        environment: {
          'PATH': Platform.environment['PATH'] ?? '',
          'HOME': dir.path,
          if (open) 'GUTTER_AUTH': 'off' else 'GUTTER_PASSWORD': lcsPassword,
        });
    final log = File('${dir.path}/server.log').openWrite();
    process.stdout.listen(log.add);
    process.stderr.listen(log.add);
    final lcs = RealLcs._(dir, 'http://127.0.0.1:$port', process);
    await lcs._until('it to start and scan', () async {
      final scan = await lcs.json('/library/refresh/status') as Map;
      return scan['is_scanning'] == false &&
          scan['pipeline_running'] != true &&
          '${scan['last_scan_at'] ?? '0001'}'.compareTo('0002') > 0;
    });
    return lcs;
  }

  Future<void> _until(String what, Future<bool> Function() done) async {
    for (var i = 0; i < 300; i++) {
      try {
        if (await done()) return;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw 'waited 30 seconds for $what:\n${log.readAsStringSync()}';
  }

  /// What the server says, before the app has read it.
  Future<Object?> json(String path) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse('$url$path'));
      login().forEach(req.headers.set);
      final res = await req.close();
      return jsonDecode(await utf8.decodeStream(res));
    } finally {
      client.close();
    }
  }

  Future<void> stop() async {
    _process.kill();
    await _process.exitCode;
    dir.deleteSync(recursive: true);
  }
}

/// Pages 200 × 300, one color each, and one twice as wide.
Uint8List realPage(int r, int g, int b, {bool wide = false}) {
  final page = img.Image(width: wide ? 400 : 200, height: 300);
  img.fill(page, color: img.ColorRgb8(r, g, b));
  return img.encodeJpg(page);
}

/// Saga #1 to #3 and an annual, with details; Akira #1, right to left; Bone #1,
/// without any.
void writeLibrary(Directory root) {
  void comic(String path, int color, [Map<String, String> info = const {}]) {
    final zip = Archive();
    for (var i = 0; i < 4; i++) {
      final page = realPage(color, i * 60, 120, wide: i == 2);
      zip.addFile(ArchiveFile('00${i + 1}.jpg', page.length, page));
    }
    if (info.isNotEmpty) {
      final xml = utf8.encode('<?xml version="1.0"?><ComicInfo>'
          '${[for (final e in info.entries) '<${e.key}>${e.value}</${e.key}>'].join()}'
          '</ComicInfo>');
      zip.addFile(ArchiveFile('ComicInfo.xml', xml.length, xml));
    }
    File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsBytesSync(ZipEncoder().encode(zip));
  }

  for (final n in [1, 2, 3]) {
    comic('Saga (2012)/Saga 00$n.cbz', 40 * n, {
      'Series': 'Saga',
      'Number': '$n',
      'Volume': '2012',
      'Title': 'Chapter $n',
      'Summary': 'What happens in $n.',
      'Year': '2012',
      'Month': '$n',
      'Writer': 'Brian K. Vaughan',
      'Penciller': 'Fiona Staples',
      'Publisher': 'Image',
      'Genre': 'Science Fiction',
      'Characters': 'Alana, Marko',
    });
  }
  comic('Akira/Akira 001.cbz', 200,
      {'Series': 'Akira', 'Number': '1', 'Manga': 'YesAndRightToLeft'});
  comic('Bone/Bone 001.cbz', 240);
}
