// LCS's own order of series: ties from A to Z, and nothing to sort by last.
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/library_filter.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/services/mirror/library_view.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => isMac = false);

  final all = [
    for (final (name, year, publisher, issues) in [
      ('Saga', 2012, 'Image', 5),
      ('Bone', null, null, 5),
      ('Akira', 1982, 'Kodansha', 5),
      ('Descender', 2015, 'Image', 9),
      ('Chew', 0, '', 5),
    ])
      MirrorSeries(
          series: Series.fromJson({
        'id': name,
        'name': name,
        'year': year,
        'publisher': publisher,
        'issue_count': issues,
      })),
  ];
  List<String> by(String sort, String order) => [
        for (final s
            in applyLibraryFilter(all, LibraryFilter(sort: sort, order: order)))
          s.name,
      ];

  test('series that tie are A to Z both ways', () {
    isMac = true;
    expect(by('issue_count', 'asc'),
        ['Akira', 'Bone', 'Chew', 'Saga', 'Descender']);
    expect(by('issue_count', 'desc'),
        ['Descender', 'Akira', 'Bone', 'Chew', 'Saga']);
    expect(by('progress', 'desc'),
        ['Akira', 'Bone', 'Chew', 'Descender', 'Saga']);
  });

  test('an unknown year or publisher is last both ways', () {
    isMac = true;
    expect(by('year', 'asc'), ['Akira', 'Saga', 'Descender', 'Bone', 'Chew']);
    expect(by('year', 'desc'), ['Descender', 'Saga', 'Akira', 'Bone', 'Chew']);
    expect(by('publisher', 'asc'),
        ['Descender', 'Saga', 'Akira', 'Bone', 'Chew']);
    expect(by('publisher', 'desc'),
        ['Akira', 'Descender', 'Saga', 'Bone', 'Chew']);
  });

  test('names turn around, and SpinRack sorts as it did', () {
    isMac = true;
    expect(by('name', 'desc'), ['Saga', 'Descender', 'Chew', 'Bone', 'Akira']);
    isMac = false;
    expect(by('issue_count', 'desc'),
        ['Descender', 'Saga', 'Chew', 'Bone', 'Akira']);
    expect(by('year', 'asc').take(2), ['Bone', 'Chew']);
  });
}
