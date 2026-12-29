import 'package:flutter_test/flutter_test.dart';

import 'package:comic_reader_app/services/comic_files.dart';
import 'package:comic_reader_app/services/local_import.dart';

/// (path under the picked folder, size); no folder: picked by itself.
List<String> names(List<(String, int?)> files) => importNames([
      for (final (i, (path, size)) in files.indexed)
        (
          index: i,
          name: path.split('/').last,
          folder: (path.split('/')..removeLast()).join('/'),
          size: size,
        )
    ]);

void main() {
  test('a name that says which comic it is stays', () {
    expect(
        names([
          ('Saga 001.cbz', 1),
          ('Comics/Saga/Saga 002 (2012).cbz', 2),
          ('Comics/Saga/300.pdf', 3),
          ('001.cbz', 4),
        ]),
        [
          'Saga 001.cbz',
          'Saga 002 (2012).cbz',
          'Saga 300.pdf',
          '001.cbz', // nothing to go by
        ]);
  });

  test('a bare number takes its folder, and reads as that series', () {
    for (final (path, series, number) in [
      ('Comics/Saga/001.cbz', 'Saga', '1'),
      ('Comics/Saga (2012)/Issue 03.cbz', 'Saga', '3'),
      ('Comics/Saga/#4.cbr', 'Saga', '4'),
      ('Comics/One Piece/Chapter 12.5.cbz', 'One Piece', '12.5'),
      ('Comics/One Piece/c012.cbz', 'One Piece', '12'),
      ('Comics/Bone/Vol. 2.pdf', 'Bone', '2'),
      ('Comics/Bone/v02.pdf', 'Bone', '2'),
      ('Comics/Saga/2014/07.cbz', 'Saga 2014', '7'),
      ('Comics/Bone/Vol 1/003.cbz', 'Bone Vol 1', '3'),
      ('Манга/Том/005.cbz', 'Том', '5'),
    ]) {
      final parsed = parseComicFileName(names([(path, 1)]).single);
      expect((parsed.series, parsed.number), (series, number), reason: path);
    }
  });

  test('two different comics with one name get their folders', () {
    expect(names([('C/Saga/Annual 1.cbz', 5), ('C/Bone/Annual 1.cbz', 6)]),
        ['Saga Annual 1.cbz', 'Bone Annual 1.cbz']);
    // As deep as it takes.
    expect(names([('C/A/Saga/001.cbz', 5), ('C/B/Saga/001.cbz', 6)]),
        ['A Saga 001.cbz', 'B Saga 001.cbz']);
  });

  test('the same comic twice stays one', () {
    expect(names([('C/Read/Saga 001.cbz', 5), ('C/New/Saga 001.cbz', 5)]),
        ['Saga 001.cbz', 'Saga 001.cbz']);
  });

  test('one name that folders cannot tell apart ends the search', () {
    expect(names([('C/Saga 001.cbz', 5), ('C/Saga 001.pdf', 6)]),
        ['Saga 001.cbz', 'Saga 001.pdf']);
    expect(names([('Saga 001.cbz', 5), ('Saga 001.pdf', 6)]),
        ['Saga 001.cbz', 'Saga 001.pdf']);
  });
}
