import 'dart:convert';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'desktop_series_detail_test.dart' as d;

/// LCS's server: what it answers by method and path, and what it was sent.
class _Server extends ApiClient {
  _Server(this.answers)
      : super(baseUrl: 'http://127.0.0.1:18081', deviceId: 'd');
  final Map<String, Object?> answers;
  final did = <String>[];

  @override
  Future<dynamic> requestJson(String method, String path,
      {Object? body, Duration timeout = const Duration(seconds: 60)}) async {
    final asked = '$method ${Uri.decodeFull(path)}';
    if (method != 'GET') did.add('$asked${body == null ? '' : ' ${jsonEncode(body)}'}');
    if (!answers.containsKey(asked)) {
      if (method != 'GET') return null;
      throw ApiException(404, '');
    }
    final a = answers[asked];
    if (a is Exception) throw a;
    return jsonDecode(jsonEncode(a));
  }

  @override
  Future<List<VolumeHit>> searchReviewVolumes(String q, {String? seriesId}) async => [
        VolumeHit.fromJson(_extra),
        VolumeHit.fromJson({..._extra, 'source': 'gcd', 'name': 'Not these'}),
      ];
}

const _saga = {'source': 'comicvine', 'volume_id': '12', 'name': 'Saga', 'year': '2012', 'publisher': 'Image', 'issue_count': 3};
const _extra = {'source': 'comicvine', 'volume_id': '13', 'name': 'Saga: The Extra', 'year': '2013', 'publisher': 'Image', 'issue_count': 1};

Map<String, Object?> _issue(int id, String n, String title) =>
    {'id': id, 'number': n, 'title': title, 'cover_date': '2012-0$n-14'};

final _choices = {
  'issue_id': 101, 'by_hand': false, 'volume': _saga,
  'issues': [_issue(101, '1', 'Chapter One'), _issue(102, '2', 'Chapter Two'), _issue(103, '3', '')],
};

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  List<Object> with_(_Server s) => [
        apiClientProvider.overrideWithValue(s),
        macServerClientProvider.overrideWithValue(MacServer()),
        syncEngineProvider.overrideWithValue(null),
      ];

  Map<String, Object?> details(Map<String, Object?> more) =>
      {'GET /series/s1/details': {'url': 'https://comicvine.gamespot.com/volume/4050-12/', ...more}};

  Future<void> menu(WidgetTester t, SeriesDetail s) async {
    await t.pump();
    await t.tap(find.byKey(ValueKey('issue-${s.issues.first.id}')),
        buttons: kSecondaryButton);
    await t.pumpAndSettle();
  }

  Future<void> quiet(WidgetTester t) async {
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
  }

  group('Pick Issue', () {
    final series = d.series(d.threeIssues);
    final id = series.issues.first.id;
    final at = '/comics/$id/match';

    Future<_Server> open(WidgetTester t, [Map<String, Object?> more = const {}]) async {
      final s = _Server({...details({'can_pick': true}), 'GET $at': _choices, ...more});
      await d.pumpDetail(t, series, extra: with_(s));
      await menu(t, series);
      await t.tap(find.text('Pick Issue…'));
      await t.pumpAndSettle();
      return s;
    }

    testWidgets('one click picks it, and Undo gives the match back', (t) async {
      final s = await open(t);
      expect(find.text('Issues of Saga (2012)'), findsOneWidget);
      expect(find.text('Now'), findsOneWidget);
      expect(find.text('Let LCS Choose'), findsNothing);
      await t.tap(find.text('#2, Chapter Two'));
      await t.pumpAndSettle();
      expect(find.text('Which issue is this?'), findsNothing);
      expect(s.did, ['PUT $at {"volume_id":12,"issue_id":102}']);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(s.did.last, 'DELETE $at');
      await quiet(t);
    });

    testWidgets('from another series, and Undo goes back to the pick before', (t) async {
      final s = await open(t, {
        'GET $at': {..._choices, 'by_hand': true, 'picked': {'volume_id': 0, 'issue_id': 0}},
        'GET $at?volume=13': {'issue_id': 0, 'picked': {'volume_id': 0, 'issue_id': 0}, 'volume': _extra, 'issues': [_issue(131, '1', 'Extra')]},
      });
      expect(find.text('Let LCS Choose'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, 'extra');
      await t.tap(find.text('Search'));
      await t.pumpAndSettle();
      expect(find.textContaining('Not these'), findsNothing); // only ComicVine has issues here
      await t.tap(find.text('Saga: The Extra (2013)'));
      await t.pumpAndSettle();
      await t.tap(find.text('#1, Extra'));
      await t.pumpAndSettle();
      expect(s.did, ['PUT $at {"volume_id":13,"issue_id":131}']);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(s.did.last, 'PUT $at {"volume_id":0,"issue_id":0}');
      await quiet(t);
    });

    testWidgets('by its address; an address of nothing says so', (t) async {
      const page = 'https://comicvine.gamespot.com/saga-3/4000-103/';
      await open(t, {
        'GET $at?address=$page': {..._choices, 'suggest': 103},
        'GET $at?address=4000-9': ApiException(404, '{"error":"ComicVine has nothing at that address."}'),
      });
      Future<void> ask(String words) async {
        await t.enterText(find.byType(TextField).last, words);
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
      }

      await ask('4000-9');
      expect(find.text('ComicVine has nothing at that address.'), findsOneWidget);
      await ask(page);
      expect(find.textContaining('nothing at that'), findsNothing);
      expect(find.text('#3'), findsNWidgets(2)); // and on its shelf
    });

    testWidgets('None of These; a failure keeps the panel open', (t) async {
      final s = await open(t, {'PUT $at': ApiException(502, '{"error":"No answer."}')});
      await t.tap(find.text('None of These'));
      await t.pumpAndSettle();
      expect(find.text('No answer.'), findsOneWidget);
      s.answers.remove('PUT $at');
      await t.tap(find.text('None of These'));
      await t.pumpAndSettle();
      expect(s.did.last, 'PUT $at {"volume_id":0,"issue_id":0}');
      expect(find.text('Which issue is this?'), findsNothing);
      await quiet(t);
    });

    testWidgets('an older LCS has no such line', (t) async {
      await d.pumpDetail(t, series, extra: with_(_Server(details({}))));
      await menu(t, series);
      expect(find.text('Edit Details…'), findsWidgets);
      expect(find.text('Pick Issue…'), findsNothing);
    });
  });

  testWidgets('names the other folder of the same series, and opens it', (t) async {
    final c = await d.pumpDetail(t, d.series(d.threeIssues), extra: with_(_Server(details({
      'same_as': [{'id': 's2', 'name': 'Saga Digital'}],
    }))));
    await t.pump();
    expect(find.text('The same series as'), findsOneWidget);
    await t.ensureVisible(find.text('Saga Digital'));
    await t.tap(find.text('Saga Digital'));
    expect(c.read(desktopSeriesProvider), 's2');
  });

  group("the match's name", () {
    testWidgets('is taken with one click, with Undo', (t) async {
      final s = _Server(details({'name': 'Batman'}));
      await d.pumpDetail(t, d.series(d.threeIssues), extra: with_(s));
      await t.pump();
      expect(find.textContaining('is called Batman.'), findsOneWidget);
      s.answers.addAll(details({})); // answered: not offered again
      await t.tap(find.text('Use This Name'));
      await t.pumpAndSettle();
      expect(find.text('Use This Name'), findsNothing);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(s.did, [
        'POST /series/s1/match-name {"answer":"yes"}',
        'POST /series/s1/match-name {"answer":"undo"}',
      ]);
      await quiet(t);
    });

    testWidgets('No Thanks is the end of it', (t) async {
      final s = _Server(details({'name': 'Batman'}));
      await d.pumpDetail(t, d.series(d.threeIssues), extra: with_(s));
      await t.pump();
      s.answers.addAll(details({}));
      await t.tap(find.text('No Thanks'));
      await t.pumpAndSettle();
      expect(s.did, ['POST /series/s1/match-name {"answer":"no"}']);
      expect(find.text('No Thanks'), findsNothing);
    });
  });

  test('what a choice fits, in words', () {
    String line(int fits, int of) =>
        VolumeHit.fromJson({..._saga, 'fits': fits, 'of': of}).fitLine;
    expect(line(0, 0), '');
    expect(line(18, 20), 'fits 18 of your 20');
    expect(line(20, 20), 'fits all 20 of yours');
    expect(line(0, 20), 'fits none of your 20');
    expect(line(1, 1), 'has the one you have');
    expect(line(0, 1), "doesn't have yours");
  });
}
