import 'dart:async';
import 'dart:convert';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/mac_details_editor.dart';
import 'package:comic_reader_app/widgets/mac_inbox.dart';
import 'package:comic_reader_app/widgets/match_picker.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'desktop_series_detail_test.dart' as d;

const _cvPage = 'https://comicvine.gamespot.com/volume/4050-12/';

Map<String, dynamic> _hit(String id, String name, String year,
        {String also = '', bool online = false}) =>
    {
      'source': 'comicvine', 'volume_id': id, 'name': name, 'year': year,
      'publisher': 'Image', 'issue_count': 66, 'also_named': also,
      'url': 'https://comicvine.gamespot.com/volume/4050-$id/',
      if (online) 'online': true,
    };

/// LCS's server: what it answers by path, and what it was sent.
class _Server extends ApiClient {
  _Server([this.answers = const {}])
      : super(baseUrl: 'http://127.0.0.1:18081', deviceId: 'd');
  Map<String, Object?> answers;
  final asked = <String>[], did = <String>[];
  Completer<void>? online;
  SeriesDetail? detail;
  Object? fail;

  @override
  Future<dynamic> requestJson(String method, String path,
      {Object? body, Duration timeout = const Duration(seconds: 60)}) async {
    asked.add(path);
    if (path.contains('online=only')) await online?.future;
    for (final MapEntry(:key, :value) in answers.entries) {
      if (path.startsWith(key) && !(key == '/review/search' && path.contains('online'))) {
        return jsonDecode(jsonEncode(value));
      }
      if (key == 'online' && path.contains('online=only')) {
        if (value is Exception) throw value;
        return jsonDecode(jsonEncode(value));
      }
    }
    throw ApiException(404, '');
  }

  @override
  Future<List<VolumeHit>> searchReviewVolumes(String q, {String? seriesId}) async => [
        for (final h in answers['/review/search'] as List? ?? const [])
          VolumeHit.fromJson(h as Map<String, dynamic>),
      ];
  @override
  Future<SeriesMatch> fetchSeriesMatch(String id) async =>
      SeriesMatch(seriesId: id, name: 'Saga', state: 'no_match');
  @override
  Future<void> pinReviewVolume(String id, VolumeHit h, {bool replace = false}) async =>
      did.add('pick ${h.volumeId}');
  @override
  Future<void> handBackDetail(String field,
      {required String seriesId, String? comicId}) async {
    if (fail case final e?) throw e;
    did.add('back $field of ${comicId ?? seriesId}');
  }

  @override
  Future<SeriesDetail> fetchSeriesDetail(String id) async => detail!;
  @override
  Future<void> patchSeriesMetadata(String id, Map<String, dynamic> f) async =>
      did.add('save $f');
}

class _Mirror extends MirrorDatabase {
  _Mirror() : super(NativeDatabase.memory());
  @override
  Future<void> updateSeriesPayloadLocal(
      String id, Map<String, dynamic> changes) async {}
}

class _Mac extends MacServer {
  final opened = <String>[], shown = <String>[];
  bool key = true;
  @override
  Future<bool> hasComicVineKey() async => key;
  @override
  Future<void> openUrl(String url) async => opened.add(url);
  @override
  Future<void> revealInFinder(String path) async => shown.add(path);
}

class _Queue extends ReviewQueueNotifier {
  _Queue(this.item);
  final ReviewItem item;
  @override
  Future<ReviewQueueState> build() async => ReviewQueueState(items: [item]);
}

class _Up extends MacServerNotifier {
  @override
  MacServerStatus? build() => MacServerStatus.fromMap({'state': 'running'});
}

Future<void> _pumpInbox(WidgetTester t, _Server s, ReviewItem i) async {
  t.view.physicalSize = const Size(1100, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final overrides = await d.detailOverrides(d.series(d.threeIssues), extra: [
    ..._with(s),
    macServerProvider.overrideWith(_Up.new),
    allSeriesProvider.overrideWithValue(const []),
  ]);
  // Its own Inbox queue, instead of the one here.
  overrides.removeAt(2);
  await t.pumpWidget(ProviderScope(
    overrides: [
      ...overrides,
      reviewQueueProvider.overrideWith(() => _Queue(i)),
    ].cast(),
    child: const MaterialApp(home: Scaffold(body: MacInbox())),
  ));
  await _container(t).read(macHasKeyProvider.future);
  await t.pumpAndSettle();
}

ProviderContainer _container(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(MacInbox)));

  // ignore: library_private_types_in_public_api
late _Mac mac;
late MirrorDatabase db;

List<Object> _with(_Server s) => [
      apiClientProvider.overrideWithValue(s),
      macServerClientProvider.overrideWithValue(mac),
      syncEngineProvider.overrideWithValue(null),
      mirrorDbProvider.overrideWithValue(db),
    ];

SeriesDetail _saga({String publisher = 'DC', String? description}) => SeriesDetail(
      id: 's1', name: 'Saga', folderPath: '/lib/Saga', issueCount: 3,
      readCount: 0, coverUrl: '', publisher: publisher,
      description: description, issues: d.threeIssues,
    );

void main() {
  setUp(() {
    isMac = true;
    mac = _Mac();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = _Mirror();
  });
  tearDown(() async {
    isMac = false;
    await db.close();
  });

  group('the series page', () {
    testWidgets('says which issues are missing, and credits ComicVine', (t) async {
      final s = _Server({
        '/series/s1/details': {
          'url': _cvPage, 'missing': [7, 12, 13], 'typed': [], 'issues': {},
        },
      });
      await d.pumpDetail(t, d.series(d.threeIssues), extra: _with(s));
      await t.pump();
      expect(find.text('Missing 7, 12 and 13'), findsOneWidget);
      await t.ensureVisible(find.text('Details from ComicVine'));
      await t.tap(find.text('Details from ComicVine'));
      expect(mac.opened, [_cvPage]);
    });

    testWidgets('says nothing of that when complete, or from an older LCS',
        (t) async {
      for (final answers in [
        {'/series/s1/details': {'url': '', 'typed': [], 'issues': {}}},
        <String, Object?>{},
      ]) {
        await d.pumpDetail(t, d.series(d.threeIssues),
            extra: _with(_Server(answers)));
        await t.pump();
        expect(find.textContaining('Missing'), findsNothing);
        expect(find.textContaining('Details from'), findsNothing);
        await t.pumpWidget(const SizedBox());
      }
    });
  });

  test('missing issues in words', () {
    String line(List<int> n) =>
        DetailSources.fromJson({'missing': n}).missingLine;
    expect(line([]), '');
    expect(line([7]), 'Missing 7');
    expect(line([7, 8]), 'Missing 7 and 8');
    expect(line([3, 4, 5, 6, 9]), 'Missing 3–6 and 9');
    expect(line([1, 3, 5, 7, 9, 11, 13, 15]), 'Missing 1, 3, 5, 7, 9, 11 and 2 more');
  });

  group('the match picker', () {
    Future<void> open(WidgetTester t, _Server s, {String? file}) async {
      final c = await d.pumpDetail(t, _saga(), matchingData: file, extra: _with(s));
      await c.read(macHasKeyProvider.future);
      await t.pumpAndSettle();
      await t.tap(find.text('Find a Match…'));
      await t.pumpAndSettle();
    }

    testWidgets('links each series to its page, and says its other name',
        (t) async {
      await open(t, _Server({
        '/review/search': [_hit('12', 'Saga', '2012', also: 'La Saga')],
      }));
      expect(find.text('Also called La Saga'), findsOneWidget);
      await t.tap(find.byTooltip('See it on ComicVine'));
      expect(mac.opened, [_cvPage]);
      expect(find.text('Series and covers from ComicVine'), findsOneWidget);
      expect(find.textContaining('Newer, on'), findsNothing); // no data file
    });

    testWidgets('says how many of yours each fits, and what it is about',
        (t) async {
      await open(t, _Server({
        '/review/search': [
          {
            ..._hit('12', 'Saga', '2012', also: 'La Saga'), 'fits': 2, 'of': 3,
            'description': 'Two soldiers from both sides of a war fall in love, '
                'have a child and run from everyone who would rather they had not.',
          },
          _hit('13', 'Saga', '1980'),
        ],
      }));
      expect(find.text('66 issues, fits 2 of your 3'), findsOneWidget);
      expect(find.text('66 issues'), findsOneWidget); // not known yet
      expect(find.textContaining('Two soldiers'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('with a data file and a key ComicVine is asked too', (t) async {
      final s = _Server({
        '/review/search': [_hit('12', 'Saga', '2012')],
        'online': [
          _hit('12', 'Saga', '2012'),
          _hit('99', 'Saga of Tomorrow', '2026', online: true),
        ],
      })
        ..online = Completer();
      await open(t, s, file: '/cv.db');
      // What the file has is there at once.
      expect(find.text('Use This'), findsOneWidget);
      expect(find.text('Newer, on ComicVine'), findsOneWidget);
      expect(find.text('Searching…'), findsOneWidget);
      s.online!.complete();
      await t.pumpAndSettle();
      expect(find.text('Use This'), findsNWidgets(2)); // 12 once
      await t.tap(find.text('Use This').last);
      await t.pumpAndSettle();
      expect(s.did, ['pick 99']);
      await t.pump(const Duration(seconds: 11));
      await t.pumpAndSettle();
    });

    testWidgets("ComicVine can't be reached: the file's own are still there",
        (t) async {
      await open(
          t,
          _Server({
            '/review/search': [_hit('12', 'Saga', '2012')],
            'online': ApiException(502, '{"error":"Couldn\'t reach ComicVine. Try again."}'),
          }),
          file: '/cv.db');
      expect(find.text('Use This'), findsOneWidget);
      expect(find.textContaining("Couldn't reach ComicVine"), findsOneWidget);
    });

    testWidgets('nothing found: the details can be typed, and are saved',
        (t) async {
      final s = _Server();
      await open(t, s);
      expect(find.textContaining('Nothing found.'), findsOneWidget);
      await t.tap(find.text('Type the Details…'));
      await t.pumpAndSettle();
      await t.enterText(
          find.descendant(
              of: find.byKey(const ValueKey('details-publisher')),
              matching: find.byType(TextField)),
          'My Press');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(s.did, ['save {publisher: My Press}']);
      expect(find.byType(MatchPicker), findsNothing);
    });
  });

  group('Edit Details', () {
    Future<void> open(WidgetTester t, _Server s, SeriesDetail detail) async {
      await d.pumpDetail(t, detail, extra: _with(s));
      await t.pump();
      await t.tap(find.text('Edit Details…'));
      await t.pumpAndSettle();
    }

    String text(WidgetTester t, String key) => t
        .widget<TextField>(find.descendant(
            of: find.byKey(ValueKey('details-$key')),
            matching: find.byType(TextField)))
        .controller!
        .text;

    _Server typed(String url) => _Server({
          '/series/s1/details': {
            'url': url, 'typed': ['publisher', 'description'], 'issues': {},
          },
        })
          ..detail = _saga(publisher: 'Image', description: 'theirs');

    testWidgets('one click gives a typed field back to the match', (t) async {
      final s = typed(_cvPage);
      await open(t, s, _saga(publisher: 'Me', description: 'mine'));
      expect(find.text('Typed'), findsNWidgets(2));
      await t.tap(find.text("Use the match's own").first);
      await t.pumpAndSettle();
      expect(s.did, ['back publisher of s1']);
      expect(text(t, 'publisher'), 'Image');
      expect(text(t, 'description'), 'mine');
      expect(find.text('Typed'), findsOneWidget);

      // Undo only fills the field; Save is what keeps it.
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(text(t, 'publisher'), 'Me');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(s.did.last, 'save {publisher: Me}');
    });

    testWidgets('a failure leaves it as typed', (t) async {
      final s = typed('')..fail = ApiException(502, '{"error":"No answer."}');
      await open(t, s, _saga(publisher: 'Me'));
      await t.tap(find.text("Use the file's own").first); // no match
      await t.pumpAndSettle();
      expect(find.text("That wasn't changed. No answer."), findsOneWidget);
      expect(text(t, 'publisher'), 'Me');
      expect(find.text('Typed'), findsNWidgets(2));
    });

    testWidgets('nothing typed, or an older LCS: no marks', (t) async {
      await open(t, _Server(), _saga());
      expect(find.byType(MacDetailsEditor), findsOneWidget);
      expect(find.text('Typed'), findsNothing);
    });
  });

  group('the Inbox', () {
    ReviewItem item(Map<String, dynamic> more) => ReviewItem.fromJson(
        {'series_id': 's1', 'name': 'Saga', 'state': 'no_match', ...more});

    testWidgets('lists the files, and shows one in Finder', (t) async {
      await _pumpInbox(t, _Server(), item({}));
      expect(find.text('Saga 001.cbz'), findsOneWidget);
      await t.tap(find.text('Saga 002.cbz'));
      expect(mac.shown, ['/lib/Saga/Saga 002.cbz']);
    });

    testWidgets('annuals inside another series say so, and open it', (t) async {
      await _pumpInbox(t, _Server(), item({'parent_id': 'p', 'parent_name': 'Big Saga'}));
      expect(find.text('Inside Big Saga'), findsOneWidget);
      expect(find.textContaining('They show inside Big Saga.'), findsOneWidget);
      await t.tap(find.text('Open Big Saga'));
      await t.pump();
      expect(_container(t).read(desktopSeriesProvider), 'p');
    });

    testWidgets('what LCS matched by itself, each with Change', (t) async {
      final s = _Server({
        '/review/matched': {
          'count': 1,
          'items': [
            {
              'series_id': 's9', 'name': 'Batman', 'year': 2016,
              'issue_count': 12, 'at': 1, 'match': _hit('5', 'Batman', '2011'),
            },
          ],
        },
      });
      await _pumpInbox(t, s, item({}));
      expect(s.asked.where((p) => p == '/review/matched'), isEmpty);
      await t.tap(find.text('Matched by LCS'));
      await t.pumpAndSettle();
      expect(find.text('2016'), findsOneWidget);
      expect(find.text('2011'), findsOneWidget);
      expect(find.text('Image, 66 issues'), findsOneWidget);
      await t.tap(find.text('Change…'));
      await t.pumpAndSettle();
      expect(find.byType(MatchPicker), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      await t.tap(find.text('Back to Inbox'));
      await t.pumpAndSettle();
      expect(find.text('Open Series'), findsOneWidget);
    });

    testWidgets('no answer about them: Try Again', (t) async {
      await _pumpInbox(t, _Server(), item({}));
      await t.tap(find.text('Matched by LCS'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(ShopButton, 'Try Again'), findsOneWidget);
    });
  });
}
