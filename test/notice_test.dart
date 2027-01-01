import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Not in LCS or SpinRack: made for the tests, the guides and the stores.
const _notShipped = ['test/', 'docs/', 'fastlane/'];

/// Drawn or made, though their files are text.
final _made = RegExp(r'\.(svg|frag|glsl|metal)$', caseSensitive: false);

/// Every file in the repository that needs a word about who made it: all of
/// assets/, pictures in text form, and anything that isn't text.
List<String> needsNotice(String root) {
  final listed = Process.runSync('git', ['ls-files', '-z'],
      workingDirectory: root);
  expect(listed.exitCode, 0, reason: '${listed.stderr}');
  return (listed.stdout as String)
      .split('\x00')
      .where((f) => f.isNotEmpty && !_notShipped.any(f.startsWith))
      .where((f) {
    final file = File('$root/$f');
    if (!file.existsSync()) return false; // deleted, not committed yet
    return f.startsWith('assets/') || _made.hasMatch(f) || _isBinary(file);
  }).toList();
}

bool _isBinary(File f) {
  final open = f.openSync();
  try {
    return open.readSync(8000).contains(0);
  } finally {
    open.closeSync();
  }
}

/// The paths [notice] names. One that ends in / stands for all in that folder,
/// which assets/ may not use: a new file there always needs its own word.
Set<String> named(String notice) => RegExp(r'(?<![\w./:-])[\w.-]+/[\w./@-]*')
    .allMatches(notice)
    .map((m) => m[0]!.replaceFirst(RegExp(r'\.$'), ''))
    .toSet();

List<String> missing(Iterable<String> files, String notice) {
  final names = named(notice);
  return [
    for (final f in files)
      if (!names.contains(f) &&
          (f.startsWith('assets/') ||
              !names.any((n) => n.endsWith('/') && f.startsWith(n))))
        f,
  ];
}

void main() {
  final notice = File('NOTICE').readAsStringSync();

  test('NOTICE names every font, picture, sound, comic and model', () {
    expect(missing(needsNotice('.'), notice), isEmpty,
        reason: 'Say in NOTICE who made these and under which license, read '
            'at its source. If it is someone else\'s, add it to the app\'s own '
            'list too (assets/licenses.txt).');
  });

  test('NOTICE names nothing that is gone', () {
    final gone = named(notice).where((n) =>
        RegExp(r'^(assets|macos|ios|android|web|shaders|tools|test)/')
            .hasMatch(n) &&
        FileSystemEntity.typeSync(n) == FileSystemEntityType.notFound);
    expect(gone, isEmpty);
  });

  test('a new file is found, whatever it is', () {
    final repo = Directory.systemTemp.createTempSync('notice');
    addTearDown(() => repo.deleteSync(recursive: true));
    void put(String path, List<int> bytes) => File('${repo.path}/$path')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);
    put('assets/fonts/New.ttf', [0, 1, 0, 0]);
    put('assets/words.txt', 'hello'.codeUnits);
    put('macos/Runner/ping.aiff', [70, 79, 82, 77, 0, 0]);
    put('macos/Runner/AppIcon.icon/a.svg', '<svg/>'.codeUnits);
    put('lib/main.dart', 'void main() {}'.codeUnits);
    put('test/page.png', [137, 80, 0]);
    for (final args in [
      ['init', '-q'],
      ['add', '-A']
    ]) {
      expect(
          Process.runSync('git', args, workingDirectory: repo.path).exitCode, 0);
    }
    const wordy = '- assets/, macos/Runner/AppIcon.icon/: ours.';
    expect(missing(needsNotice(repo.path), wordy), [
      'assets/fonts/New.ttf',
      'assets/words.txt',
      'macos/Runner/ping.aiff',
    ]);
  });
}
