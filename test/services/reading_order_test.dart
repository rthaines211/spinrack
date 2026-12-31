import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/models/reading_progress.dart';
import 'package:comic_reader_app/models/comic_info.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/services/arc_list_matcher.dart';
import 'package:comic_reader_app/services/issue_gaps.dart';
import 'package:comic_reader_app/services/reading_order.dart';
import 'package:comic_reader_app/widgets/resume_hero_card.dart';
import 'package:flutter_test/flutter_test.dart';

SeriesIssue _issue(String id,
        {String? name,
        String? number,
        String? date,
        String? format,
        String status = 'unread',
        bool annual = false,
        String? after,
        String? series}) =>
    SeriesIssue(
        id: id,
        name: name ?? 'Batman $id.cbz',
        number: number ?? id,
        coverUrl: '',
        status: status,
        coverDate: date,
        format: format,
        annual: annual,
        readAfter: after,
        seriesName: series);

List<String> _ids(Iterable<SeriesIssue> issues) => [for (final i in issues) i.id];

void main() {
  test('specials LCS puts in a series are called what they are', () {
    for (final (file, number, name) in [
      ('Giant-Size X-Men 001 (1975).cbz', '1', 'Giant-Size 1'),
      ('Marvel/Giant Size X Men.cbr', null, 'Giant-Size'),
      ('Spider-Man King-Size Special 002.cbz', '2', 'King-Size 2'),
      ('Batman 80 Page Giant 1.cbz', '1', '80-Page Giant 1'),
      ('Batman 100-Page Super Spectacular 014.cbz', '14', '100-Page Spectacular 14'),
      ('Superman Special 001.cbz', '1', 'Special 1'),
      ('Superman Special (1983).cbz', '', 'Special'),
      // Annuals, and what LCS has among them under a plain name.
      ('Spider-Man King-Size Annual 005.cbz', '5', 'Annual 5'),
      ('Batman 001.cbz', '1', 'Annual 1'),
      ('Special Forces 001.cbz', '1', 'Annual 1'),
    ]) {
      expect(annualNameOf(file, number), name, reason: file);
    }
    final all = groupAnnuals([
      _issue('1', number: '1'),
      _issue('s', name: 'X-Men Giant-Size 1.cbz', number: '1', annual: true),
    ]);
    expect(all.last.nameIn('X-Men'), 'X-Men Giant-Size 1');
  });

  group('reading order, the cases LCS has too', () {
    final cases = jsonDecode(
        File('test/fixtures/reading_order.json').readAsStringSync()) as List;
    for (final c in cases.cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final issues = [
          for (final i in (c['issues'] as List).cast<List<dynamic>>())
            _issue(i[0] as String,
                date: i[1] as String,
                annual: i.length > 2 && i[2] == 'annual',
                after: i.length > 3 ? i[3] as String : null),
        ];
        expect(_ids(readingOrder(issues)), c['want']);
      });
    }
  });

  group('annuals among the issues', () {
    test('go after the regular ones and get a name', () {
      final d = SeriesDetail.fromJson({
        'id': 's',
        'name': 'Batman',
        'issue_count': 5,
        'read_count': 1,
        'issues': [
          {'id': 'a', 'name': 'Batman Annual 01.cbz', 'number': '1'},
          {'id': '1', 'name': 'Batman 001.cbz', 'number': '1'},
          {'id': 'b', 'name': 'x.cbz', 'number': '2', 'format': 'annual'},
          {'id': '2', 'name': 'Batman 002.cbz', 'number': '2'},
          {'id': 'c', 'name': 'Batman 2024 Annual 001.cbz', 'number': '1'},
        ],
      });
      expect(_ids(d.issues), ['1', '2', 'a', 'b', 'c']);
      expect([for (final i in d.annuals) i.displayName],
          ['Annual 1', 'Annual 2', '2024 Annual']);
      expect(d.annuals.last.nameIn('Batman'), 'Batman 2024 Annual');
      expect(d.issueCount, 5);
      // Only LCS can keep a place for one, and this server didn't say so.
      expect(d.annuals.any((i) => i.movable), isFalse);
    });

    test('the format says so over the file name', () {
      final issues = groupAnnuals([
        _issue('1'),
        _issue('2', name: 'The Annual Meeting 002.cbz', format: 'single issue'),
      ]);
      expect(issues.any((i) => i.annual), isFalse);
    });

    test('that all restart at 1 are told apart by year', () {
      final issues = groupAnnuals([
        _issue('1'),
        _issue('a', name: 'Batman Annual 1.cbz', number: '1', date: '2016-11'),
        _issue('b', name: 'Batman Annual 1.cbz', number: '1', date: '2017-11'),
      ]);
      expect([for (final i in issues.skip(1)) i.displayName],
          ['2016 Annual', '2017 Annual']);
    });

    test('a series of only annuals stays as it was', () {
      final d = SeriesDetail.fromJson({
        'id': 's',
        'name': 'Batman Annual',
        'issues': [
          {'id': 'a', 'name': 'Batman Annual 01.cbz', 'number': '1'},
          {'id': 'b', 'name': 'Batman Annual 02.cbz', 'number': '2'},
        ],
      }, countAnnuals: false);
      expect(d.annuals, isEmpty);
      expect(d.issues.first.displayName, '#1');
      expect(d.issues.first.nameIn(d.name), 'Batman Annual #1');
    });

    test('left out of the counts when they do not count', () {
      final json = {
        'id': 's',
        'name': 'Batman',
        'issue_count': 3,
        'read_count': 2,
        'issues': [
          {'id': '1', 'name': '1.cbz', 'number': '1', 'status': 'completed'},
          {'id': '2', 'name': '2.cbz', 'number': '2', 'status': 'completed'},
          {'id': 'a', 'name': 'Annual 1.cbz', 'number': '1', 'annual': true},
        ],
      };
      final on = SeriesDetail.fromJson(json);
      expect((on.readCount, on.issueCount), (2, 3));
      final off = SeriesDetail.fromJson(json, countAnnuals: false);
      expect((off.readCount, off.issueCount), (2, 2));
      expect(off.issues, hasLength(3));
      expect(off.annuals.single.movable, isTrue);
    });

    test('LCS sends an annual\'s number apart', () {
      SeriesDetail read(Map<String, String> annual) => SeriesDetail.fromJson({
            'id': 's',
            'name': 'Batman',
            'issue_count': 2,
            'read_count': 0,
            'issues': [
              {'id': '1', 'name': 'Batman 001.cbz', 'number': '1'},
              {'id': 'a', 'name': 'Batman Annual 001.cbz', 'annual': true, ...annual},
            ],
          });
      for (final sent in [
        {'number': '', 'annual_number': '1'}, // from LCS 1.3.0 (19)
        {'number': '1'}, // before
      ]) {
        expect(read(sent).annuals.single.displayName, 'Annual 1');
        expect(read(sent).annuals.single.number, '1');
      }
    });

    test('neither make nor hide a gap', () {
      final issues = groupAnnuals([
        for (final n in ['1', '2', '4', '5']) _issue(n),
        _issue('a', name: 'Batman Annual 3.cbz', number: '3'),
        _issue('b', name: 'Batman Annual 9.cbz', number: '9'),
      ]);
      expect(missingIssueNumbers(issues), [3]);
    });
  });

  group('what to read next', () {
    List<SeriesIssue> run(Map<String, String> states) => [
          for (final e in states.entries)
            _issue(e.key,
                status: e.value,
                annual: e.key.startsWith('A'),
                date: e.key.startsWith('A')
                    ? '2016-0${e.key.substring(1)}'
                    : '2016-0${e.key}'),
        ];

    test('an annual comes up when it came out', () {
      expect(
          nextUnreadOf(run({
            '1': 'completed',
            '2': 'completed',
            '3': 'unread',
            'A2': 'unread',
          }))?.id,
          'A2');
    });

    test('one read past waits until the rest is done', () {
      expect(
          nextUnreadOf(run({
            '1': 'completed',
            '2': 'completed',
            '3': 'completed',
            '4': 'unread',
            'A2': 'unread',
          }))?.id,
          '4');
      expect(
          nextUnreadOf(run({
            '1': 'completed',
            '2': 'completed',
            '3': 'completed',
            'A2': 'unread',
          }))?.id,
          'A2');
    });

    test('one half read is still next', () {
      expect(
          nextUnreadOf(run({
            '1': 'completed',
            '2': 'completed',
            '3': 'completed',
            '4': 'unread',
            'A2': 'in_progress',
          }))?.id,
          'A2');
    });

    test('without annuals: the first that is not read, as ever', () {
      expect(nextUnreadOf(run({'1': 'completed', '2': 'unread', '3': 'completed'}))?.id,
          '2');
      expect(nextUnreadOf(run({'1': 'completed'})), isNull);
    });
  });

  test('a comic opened by itself is called an annual too', () {
    String hero(String file, String series, String number) => heroTitle(
        ReadingProgress(
            comicId: 'x', currentPage: 1, totalPages: 9, issueName: file),
        ComicInfo(title: '', pageCount: 9, series: series, number: number));
    expect(hero('Batman Annual 02.cbz', 'Batman', '2'), 'Batman Annual 2');
    expect(hero('Batman Annual 02.cbz', 'Batman Annual', '2'), 'Batman Annual #2');
    expect(hero('Batman 002.cbz', 'Batman', '2'), 'Batman #2');
  });

  test('a pasted reading list tells #1 from Annual 1', () {
    final issues = [
      _issue('1', series: 'Batman (2016)'),
      _issue('a', number: '1', annual: true, series: 'Batman (2016)'),
    ];
    final m = matchArcList('Batman #1\nBatman Annual #1', issues);
    expect([for (final l in m) l.issue?.id], ['1', 'a']);
  });
}
