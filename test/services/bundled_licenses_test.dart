import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/services/bundled_licenses.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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

  test('a byte that is not UTF-8 costs that letter, not the page', () async {
    final dir = Directory.systemTemp.createTempSync('licenses');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/bundled-licenses.txt')
      ..writeAsBytesSync([
        ...utf8.encode('=== LCS server\nAGPL\n=== PDFium\ncopyright '),
        0xA9, // the copyright sign in Latin-1, as FreeType's license had it
        ...utf8.encode(' FreeType\n=== Sparkle\nMIT\n'),
      ]);
    final entries = await bundledLicenses(file).toList();
    expect(entries.map((e) => e.packages.single),
        ['LCS server', 'PDFium', 'Sparkle']);
    expect(entries[1].paragraphs.single.text, 'copyright \uFFFD FreeType');
  });

  testWidgets('a file that cannot be read still leaves the page its list',
      (t) async {
    final dir = Directory.systemTemp.createTempSync('licenses');
    addTearDown(() => dir.deleteSync(recursive: true));
    LicenseRegistry.reset();
    addTearDown(LicenseRegistry.reset);
    LicenseRegistry.addLicense(() => Stream.value(
        const LicenseEntryWithLineBreaks(['Another package'], 'MIT')));
    LicenseRegistry.addLicense(() => bundledLicenses(_Unreadable(dir.path)));
    await t.pumpWidget(
        const MaterialApp(home: LicensePage(applicationName: 'LCS')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.text('Another package'), findsWidgets);
    expect(find.text('LCS server'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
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
      'Material Icons (font)',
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

/// There, but reading it fails.
class _Unreadable extends Fake implements File {
  _Unreadable(this.path);
  @override
  final String path;
  @override
  Future<bool> exists() async => true;
  @override
  Future<Uint8List> readAsBytes() async =>
      throw FileSystemException('Cannot open file', path);
}
