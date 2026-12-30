import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/services/bundled_licenses.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one entry per section, named by its header', () async {
    final dir = Directory.systemTemp.createTempSync('licenses');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/bundled-licenses.txt')
      ..writeAsStringSync('=== LCS server\nAGPL text\n\nmore === text\n'
          '=== unarr\nLGPL text\n');
    final entries = await bundledLicenses(file).toList();
    expect(entries.map((e) => e.packages.single), ['LCS server', 'unarr']);
    expect(entries.first.paragraphs.map((p) => p.text),
        ['AGPL text', 'more === text']);
  });

  test('a build without the file adds nothing', () async {
    expect(await bundledLicenses(File('/nonexistent')).toList(), isEmpty);
  });

  test('the asset credits the font, CBR reading and the panel finder', () {
    final text = File('assets/licenses.txt').readAsStringSync();
    expect(parseBundledLicenses(text).map((e) => e.packages.single), [
      'Bangers (font)',
      'koni_rar (reading CBR)',
      'YOLOX (panel finder)',
    ]);
    // koni_rar's NOTICE has to ship with the app, and Flutter's own list only
    // takes a package's LICENSE. Copy it again when the package changes.
    final config = jsonDecode(
            File('.dart_tool/package_config.json').readAsStringSync())
        as Map<String, dynamic>;
    final koni = (config['packages'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((p) => p['name'] == 'koni_rar');
    final notice =
        File.fromUri(Uri.parse('${koni['rootUri']}/NOTICE')).readAsStringSync();
    expect(text, contains(notice.trim()));
  });
}
