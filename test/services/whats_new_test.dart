import 'dart:io';

import 'package:comic_reader_app/services/whats_new.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the list under New wins over an earlier one', () {
    expect(
        parseWhatsNew('Intro\n\n- A Mac\n\n## New in this version\n\n'
            '- **Faster** scans, see [help](https://x.y/z)\n'
            '  on a share\n- Two\n\n## Good to know\n\n- Three\n'),
        ['Faster scans, see help on a share', 'Two']);
    expect(parseWhatsNew("## What's new\nSoon.\n\n## Newer Macs\n- One"), ['One']);
  });

  test('without such a heading, the first list; eight at most', () {
    expect(parseWhatsNew('First.\n\n1. Not this\n\n- One\n- Two\n\nMore.\n- Three'),
        ['One', 'Two']);
    expect(parseWhatsNew([for (var i = 0; i < 20; i++) '- $i'].join('\n')),
        hasLength(8));
    expect(parseWhatsNew('Nothing listed.'), isEmpty);
  });

  test('the notes in this repo give a list', () {
    for (final f in Directory('docs/lcs/releases').listSync().cast<File>()) {
      final news = parseWhatsNew(f.readAsStringSync());
      expect(news, isNotEmpty, reason: f.path);
      expect(news.join(), isNot(contains('**')));
    }
  });

  test('a missing file is no news', () async {
    expect(await readWhatsNew(File('/nowhere/whats-new.md')), isEmpty);
  });

  test('versions compare by number', () {
    expect(isNewerVersion('1.10.0', '1.9.3'), isTrue);
    expect(isNewerVersion('1.4', '1.3.9'), isTrue);
    expect(isNewerVersion('1.3.0', '1.3'), isFalse);
    expect(isNewerVersion('1.3.0', '1.4.0'), isFalse);
  });
}
