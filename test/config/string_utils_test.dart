import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/config/string_utils.dart';

void main() {
  test('comicIdToPath decodes a Gutter comic id', () {
    final id = base64Url.encode(utf8.encode('Saga/Saga 001.cbz')).replaceAll('=', '');
    expect(comicIdToPath(id), 'Saga/Saga 001.cbz');
  });

  test('comicIdToPath leaves an opaque (Komga) id alone', () {
    // Valid base64 that decodes to text, but not a comic path.
    expect(comicIdToPath('YWJjZGVm'), 'YWJjZGVm');
    expect(comicIdToPath('0B6JRNE8N3GCV'), '0B6JRNE8N3GCV');
  });

  test('every kind of comic LCS lists loses its ending', () {
    for (final ext in ['cbz', 'CBR', 'cb7', 'cbt', 'zip', 'RAR', 'pdf', 'epub']) {
      expect(stripComicExtension('Saga 001.$ext'), 'Saga 001');
      final id = base64Url.encode(utf8.encode('Saga/Saga 001.$ext')).replaceAll('=', '');
      expect(comicIdToPath(id), 'Saga/Saga 001.$ext');
    }
  });

  test('a saved page is named after the comic, the page and its own format', () {
    expect(pageFileName('Saga #1', 0, [0x89, ...'PNG'.codeUnits]),
        'Saga #1 page 1.png');
    expect(pageFileName('Fables: 1/2.cbz', 9, [0xFF, 0xD8]),
        'Fables- 1-2 page 10.jpg');
    expect(pageFileName('', 1, 'RIFF....WEBP'.codeUnits), 'Comic page 2.webp');
  });
}
