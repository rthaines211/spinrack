import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/services/library_search.dart';
import 'package:flutter_test/flutter_test.dart';

Series _s(String id, String name,
        {String? publisher, String? writer, int? year}) =>
    Series(
        id: id,
        name: name,
        folderPath: '',
        issueCount: 1,
        readCount: 0,
        coverUrl: '',
        publisher: publisher,
        writer: writer,
        year: year,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026));

IssueText _i(String series, String number,
        {String? title, String people = '', String? own, String name = ''}) =>
    IssueText(
        id: '$series-$number$name',
        seriesId: series,
        position: int.tryParse(number) ?? 0,
        number: number.isEmpty ? null : number,
        title: title,
        people: people,
        ownSeries: own,
        name: name);

void main() {
  final series = [
    _s('bat', 'Batman', publisher: 'DC Comics', writer: 'Tom King [40724]', year: 2016),
    _s('xmen', 'X-Men', publisher: 'Marvel'),
    _s('spidey', 'Spider-Man: Blue', publisher: 'Marvel', writer: 'Jeph Loeb'),
    _s('ast', 'Astérix', writer: 'René Goscinny'),
    _s('cloak', 'Cloak & Dagger'),
    _s('shield', 'S.H.I.E.L.D.'),
    _s('dont', 'Don’t Go'),
    _s('akira', 'アキラ'),
    _s('odd', '!!!'),
  ];
  final issues = [
    _i('bat', '1', title: 'I Am Gotham'),
    _i('bat', '404', title: 'Who I Am, How I Came to Be', people: 'Frank Miller [12], David Mazzucchelli'),
    _i('bat', '040'),
    _i('spidey', '1', title: 'My Funny Valentine'),
    _i('cloak', '', name: 'The Lost Annual (2019) (digital).cbz'),
    _i('dont', '7', own: 'Moonshine'),
  ];
  final search = LibrarySearch(series, IssueIndex(issues));
  List<String> ids(String q) => search.find(q).seriesIds.toList();
  List<String> found(String q) => [for (final i in search.find(q).issues) i.id];

  test('names, however they are written', () {
    for (final (q, id) in [
      ('batman', 'bat'), ('BATM', 'bat'), ('tman', 'bat'), (' the batman ', 'bat'),
      ('x-men', 'xmen'), ('xmen', 'xmen'), ('x men', 'xmen'), ('X-M', 'xmen'),
      ('spiderman', 'spidey'), ('spider man blue', 'spidey'), ('blue spider', 'spidey'),
      ('asterix', 'ast'), ('ASTÉRIX', 'ast'), ('aste\u0301rix', 'ast'),
      ('cloak and dagger', 'cloak'), ('cloak dagger', 'cloak'), ('cloak&dagger', 'cloak'),
      ('shield', 'shield'), ('s.h.i.e.l.d', 'shield'),
      ('dont', 'dont'), ("don't", 'dont'), ('アキ', 'akira'), ('!!', 'odd'),
    ]) {
      final got = search.find(q);
      expect(got.seriesIds, contains(id), reason: q);
      expect(got.close, false, reason: q);
    }
  });

  test('publishers, people and years, with the name or without', () {
    expect(ids('marvel'), ['xmen', 'spidey']);
    expect(ids('loeb'), ['spidey']);
    expect(ids('goscinny'), ['ast']);
    expect(ids('batman tom king 2016'), ['bat']);
    expect(ids('40724'), isEmpty); // ComicVine's id isn't part of a name
    expect(ids(''), isEmpty);
  });

  test('issues by number, title and people', () {
    expect(found('batman 404'), ['bat-404']);
    expect(found('batman #40'), ['bat-040']);
    expect(found('gotham'), ['bat-1']);
    expect(found('batman miller'), ['bat-404']);
    expect(found('mazzuc'), ['bat-404']);
    expect(found('moonshine'), ['dont-7']);
    expect(found('lost annual'), ['cloak-The Lost Annual (2019) (digital).cbz']);
    expect(found('digital'), isEmpty);
    // The series is enough: its comics aren't listed again under it.
    expect(found('batman'), isEmpty);
    // A title comes before what only a number or a name matches.
    expect(found('i am'), ['bat-1', 'bat-404']);
  });

  test('a slip of the finger, only when nothing matches as typed', () {
    for (final (q, id) in [
      ('batmna', 'bat'), ('batmn', 'bat'), ('spidrman', 'spidey'),
      ('asterxi', 'ast'), ('batmam', 'bat'),
    ]) {
      final got = search.find(q);
      expect((got.close, got.seriesIds.contains(id)), (true, true), reason: q);
    }
    expect(search.find('batmna 404').issues.single.id, 'bat-404');
    expect(search.find('mazuchelli').issues.single.id, 'bat-404');
    expect(search.find('blorp').isEmpty, true);
    // Too short to guess at.
    expect(search.find('bxt').isEmpty, true);
    // Numbers are never guessed.
    expect(search.find('batman 405').isEmpty, true);
  });

  test('what may not show is not found, not even by its issues', () {
    final without = LibrarySearch(series.skip(1), IssueIndex(issues));
    for (final q in ['batman', 'batmna', 'batman 404', 'gotham', 'gothma', 'miller']) {
      expect(without.find(q).isEmpty, true, reason: q);
    }
    expect(search.find('gotham', where: (s) => s.id != 'bat').isEmpty, true);
    expect(search.find('gotham', issueWhere: (_) => false).isEmpty, true);
  });

  test('before the issues are read, only series and no guesses', () {
    final early = LibrarySearch(series, null);
    expect(early.find('batman').seriesIds, {'bat'});
    expect(early.find('batmna').isEmpty, true);
    expect(early.withIssues(IssueIndex(issues)).find('batmna').seriesIds, {'bat'});
  });

  test('at most ${LibrarySearch.maxIssues} issues', () {
    final many = LibrarySearch(series,
        IssueIndex([for (var i = 0; i < 90; i++) _i('bat', '$i', title: 'Zero Year')]));
    expect(many.find('zero').issues, hasLength(LibrarySearch.maxIssues));
  });
}
