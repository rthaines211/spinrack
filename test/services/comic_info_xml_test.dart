import 'package:comic_reader_app/services/comic_info_xml.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads what the Library shows, and leaves out what is empty', () {
    expect(
        parseComicInfo('''\u{FEFF}<?xml version="1.0"?>
<ComicInfo>
  <Title>The Lamp</Title><Series>Moth Season</Series><Number>1</Number>
  <Volume>2023</Volume><Year>2024</Year><Month>3</Month>
  <Summary> A moth finds a lamp &amp; stays. </Summary>
  <Writer>Ines Calder, Tomas Reyk</Writer><CoverArtist>Ada Quill</CoverArtist>
  <Penciller></Penciller><Publisher>Lantern Press</Publisher>
  <Genre>Mystery, Sea</Genre><Characters>Moth, Lamp</Characters>
</ComicInfo>'''),
        {
          'title': 'The Lamp',
          'series': 'Moth Season',
          'number': '1',
          'summary': 'A moth finds a lamp & stays.',
          'writer': 'Ines Calder, Tomas Reyk',
          'publisher': 'Lantern Press',
          'cover_date': '2024-03',
          'start_year': 2023,
          'genres': ['Mystery', 'Sea'],
          'characters': ['Moth', 'Lamp'],
          'creators': [
            {'name': 'Ines Calder', 'role': 'writer'},
            {'name': 'Tomas Reyk', 'role': 'writer'},
            {'name': 'Ada Quill', 'role': 'cover'},
          ],
        });
  });

  test('a volume that is a number, not a year, is no start year', () {
    expect(
        parseComicInfo('<ComicInfo><Volume>2</Volume><Year>-1</Year></ComicInfo>'),
        isEmpty);
  });

  test('a broken file or none is empty, never an error', () {
    expect(parseComicInfo('<ComicInfo><Title>'), isEmpty);
    expect(parseComicInfo(''), isEmpty);
    expect(readComicInfo('/nowhere.cbz'), isEmpty);
  });
}
