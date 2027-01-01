import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// LCS's guide for whoever changes it: a part has to fit on one screen, and
/// its table has to lead to each of them.
void main() {
  final guide = File('docs/lcs/GUIDE.md').readAsStringSync();
  final parts = guide.split('\n## ').skip(1).toList();
  String name(String part) => part.split('\n').first;

  test('each part of docs/lcs/GUIDE.md fits on one screen', () {
    for (final part in parts) {
      final lines = part.trimRight().split('\n');
      expect(lines.length, lessThanOrEqualTo(50),
          reason: '"${name(part)}" is too long: split it in two');
      for (final line in lines) {
        expect(line.length, lessThanOrEqualTo(160),
            reason: 'in "${name(part)}", wrap at 100: $line');
      }
    }
  });

  test('its table names each part once, in order, and links to it', () {
    final rows = RegExp(r'^\| \[(.+)\]\(#(.+)\) \|', multiLine: true)
        .allMatches(guide.split('\n## ').first);
    expect([for (final r in rows) r[1]], [for (final p in parts) name(p)]);
    for (final r in rows) {
      // How GitHub makes a heading's link.
      expect(
          r[2],
          r[1]!
              .toLowerCase()
              .replaceAll(RegExp(r'[^\p{L}\p{N}\- ]', unicode: true), '')
              .replaceAll(' ', '-'));
    }
  });

  test('CLAUDE.md leads to it', () {
    expect(File('CLAUDE.md').readAsStringSync(), contains('docs/lcs/GUIDE.md'));
  });
}
