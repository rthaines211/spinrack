// Details of several series at once, what is missing, the last changes, what
// was set aside, and the library as a table.
import 'dart:convert';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/mac_actions.dart';
import 'package:comic_reader_app/widgets/mac_changes.dart';
import 'package:comic_reader_app/widgets/mac_details_editor.dart';
import 'package:comic_reader_app/widgets/mac_inbox.dart';
import 'package:comic_reader_app/widgets/mac_many_editor.dart';
import 'package:comic_reader_app/widgets/mac_missing.dart';
import 'package:comic_reader_app/widgets/series_menu.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens/mac_first_run_fakes.dart';
import 'desktop_series_detail_test.dart' as d;

/// Answers by path; one that isn't there is an older server's 404.
class _Server extends ApiClient {
  _Server(this.answers)
      : super(baseUrl: 'http://127.0.0.1:18081', deviceId: 'd');
  final Map<String, Object?> answers;
  final sent = <(String, Object?)>[];

  @override
  Future<dynamic> requestJson(String method, String path,
      {Object? body, Duration timeout = const Duration(seconds: 60)}) async {
    if (method != 'GET') sent.add((path, body));
    final a = answers[path];
    if (a is Exception) throw a;
    if (a == null) throw ApiException(404, '');
    return jsonDecode(jsonEncode(a));
  }

  @override
  Future<ReviewAnswer> fetchReviewQueue() async => (
        count: 0, items: const <ReviewItem>[], waiting: 0, problem: null,
        setAside: answers['aside'] as int? ?? 0,
        matching: matchingFrom(answers['matching']),
      );
  @override
  Future<void> resetMatch(String id) async => sent.add(('reset', id));
  @override
  Future<void> patchComicMetadata(String id, Map<String, dynamic> f) async =>
      sent.add((id, f));
  @override
  Future<Uint8List> fetchLibraryTable() async => answers['table'] == null
      ? throw ApiException(404, '')
      : Uint8List.fromList([80, 75]);
}

class _Mirror extends MirrorDatabase {
  _Mirror(this.all) : super(NativeDatabase.memory());
  final List<SeriesDetail> all;
  @override
  Stream<SeriesDetail?> watchSeriesDetail(String id,
          {bool countAnnuals = true}) =>
      Stream.value(all.where((s) => s.id == id).firstOrNull);
  @override
  Future<void> updateIssuePayloadLocal(
      String id, Map<String, dynamic> changes) async {}
}

class _Up extends MacServerNotifier {
  @override
  MacServerStatus? build() => MacServerStatus.fromMap({'state': 'running'});
}

SeriesDetail _detail(String id, String publisher, {String writer = 'Ann'}) =>
    SeriesDetail(
      id: id, name: 'Series $id', folderPath: '', issueCount: 3, readCount: 0,
      coverUrl: '', publisher: publisher, writer: writer, issues: d.threeIssues,
    );

Series _series(String id) => Series.fromJson({
      'id': id, 'name': 'Series $id', 'cover_url': '', 'issue_count': 3,
      'read_count': 0,
    });

late MirrorDatabase db;

/// A window with [open] as its one button.
Future<void> _pump(WidgetTester t, _Server s,
    {void Function(BuildContext)? open, Widget? page}) async {
  t.view.physicalSize = const Size(1100, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final overrides = await d.detailOverrides(d.series(d.threeIssues), extra: [
    apiClientProvider.overrideWithValue(s),
    macServerClientProvider.overrideWithValue(FakeMacServer(macStatus())),
    macServerProvider.overrideWith(_Up.new),
    syncEngineProvider.overrideWithValue(null),
    mirrorDbProvider.overrideWithValue(db),
    allSeriesProvider.overrideWithValue(const []),
    navigationProvider.overrideWith(_OnInbox.new),
  ]);
  overrides.removeAt(2); // its own Inbox, instead of an empty one
  await t.pumpWidget(ProviderScope(
    overrides: overrides.cast(),
    child: MaterialApp(
      home: Scaffold(
        body: page ??
            Builder(
                builder: (c) => TextButton(
                    onPressed: () => open!(c), child: const Text('Open'))),
      ),
    ),
  ));
  await t.pumpAndSettle();
  if (open != null) {
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
  }
}

class _OnInbox extends NavigationNotifier {
  @override
  NavDestination build() => NavDestination.review;
}

/// Closes what is open: each panel opens only once at a time.
Future<void> _shut(WidgetTester t) async {
  t.state<NavigatorState>(find.byType(Navigator)).popUntil((r) => r.isFirst);
  await t.pumpAndSettle();
}

Finder _field(String key) => find.descendant(
    of: find.byKey(ValueKey(key)), matching: find.byType(TextField));

String _text(WidgetTester t, String key) =>
    t.widget<TextField>(_field(key)).controller!.text;

Map<String, Object?> _change(int id, String state,
        {bool can = true, bool undone = false, bool lcs = false}) =>
    {
      'id': id, 'at': 1767200000000, 'kind': 'match', 'series_id': 's$id',
      'name': 'Series $id', 'by_lcs': lcs,
      'was': {'state': 'open'},
      'now': {
        'state': state,
        if (state == 'matched')
          'match': {'name': 'Saga', 'year': '2012', 'volume_id': '1'},
      },
      'can_undo': can, 'undone': undone,
    };

void main() {
  setUp(() {
    isMac = true;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = _Mirror([_detail('a', 'Image'), _detail('b', 'DC'), _detail('c', '')]);
  });
  tearDown(() async {
    isMac = false;
    await db.close();
  });

  testWidgets('one publisher for three series, in one request, with Undo',
      (t) async {
    final s = _Server({
      '/series/metadata': {'change': 9, 'done': ['a', 'b', 'c']},
      '/changes/9/undo': {'series_ids': ['a', 'b', 'c']},
    });
    await _pump(t, s,
        open: (c) => showSelectionMenu(
            c, const Offset(100, 100), [for (final i in ['a', 'b', 'c']) _series(i)],
            onDeselect: () {}));
    await t.tap(find.text('Edit Details…'));
    await t.pumpAndSettle();
    expect(find.text('Edit 3 Series'), findsOneWidget);
    // The same in all of them shows; what differs doesn't.
    expect(_text(t, 'many-writer'), 'Ann');
    expect(_text(t, 'many-publisher'), '');
    expect(find.text('Not the same in all'), findsOneWidget);
    await t.enterText(_field('many-publisher'), 'Dark Horse');
    await t.enterText(_field('many-genres'), 'Horror, , Crime');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(s.sent.single.$1, '/series/metadata');
    expect(s.sent.single.$2, {
      'series_ids': ['a', 'b', 'c'],
      'publisher': 'Dark Horse',
      'genres': ['Horror', 'Crime'],
    });
    expect(find.text('Changed 3 series.'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(s.sent.last.$1, '/changes/9/undo');
  });

  testWidgets('a field cleared in all of them is sent empty; nothing changed '
      'sends nothing', (t) async {
    final s = _Server({'/series/metadata': {'change': 1, 'done': []}});
    final list = [_detail('a', 'Image'), _detail('b', 'Image')];
    void open(BuildContext c) => showDialog<void>(
        context: c, builder: (_) => Dialog(child: MacManyEditor(list)));
    await _pump(t, s, open: open);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(s.sent, isEmpty);
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.enterText(_field('many-publisher'), '');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(s.sent.single.$2, {'series_ids': ['a', 'b'], 'publisher': ''});
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
  });

  testWidgets('an older server: it says so, and keeps what was typed',
      (t) async {
    await _pump(t, _Server({}),
        open: (c) => editManySeries(c, [_series('a'), _series('b')]));
    await t.enterText(_field('many-publisher'), 'X');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.textContaining('too old'), findsOneWidget);
    expect(_text(t, 'many-publisher'), 'X');
  });

  testWidgets('Missing Details: each row opens its editor at the empty field',
      (t) async {
    await _pump(
        t,
        _Server({
          '/library/missing': {
            'publisher': [{'id': 'c', 'name': 'Series c'}],
            'year': [{'id': 'a', 'name': 'Series a'}],
            'number': [
              {
                'id': d.threeIssues.first.id, 'file': 'lost.cbz',
                'series_id': 'b', 'series': 'Series b',
              },
            ],
          },
        }),
        open: openMacMissing);
    expect(find.text('Series c'), findsOneWidget);
    expect(find.text('Series a'), findsNothing);
    await t.tap(find.text('Edit…'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(_field('details-publisher')).autofocus, isTrue);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.tap(find.text('No Number, 1'));
    await t.pumpAndSettle();
    expect(find.text('Series b'), findsOneWidget);
    await t.tap(find.text('Edit…'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(_field('details-number')).autofocus, isTrue);
    await _shut(t);
  });

  testWidgets('Missing Details with nothing missing, or an older server',
      (t) async {
    await _pump(
        t,
        _Server({
          '/library/missing': {'publisher': [], 'year': [], 'number': []},
        }),
        open: openMacMissing);
    expect(find.textContaining('Nothing is missing'), findsOneWidget);
    await _shut(t);
    await t.pumpWidget(const SizedBox());
    await _pump(t, _Server({}), open: openMacMissing);
    expect(find.textContaining('too old'), findsOneWidget);
    await _shut(t);
  });

  testWidgets('Recent Changes: what it was and is, by whom, with Undo',
      (t) async {
    final s = _Server({
      '/changes': {
        'items': [
          {
            'id': 4, 'at': 1767200000000, 'kind': 'details', 'series': 30,
            'fields': {'publisher': 'Image', 'genres': ''}, 'can_undo': true,
          },
          _change(3, 'matched', lcs: true, can: false),
          _change(2, 'skipped', can: false, undone: true),
        ],
      },
      '/changes/4/undo': {'series_ids': []},
    });
    await _pump(t, s, open: openMacChanges);
    expect(find.text('Details of 30 series'), findsOneWidget);
    expect(find.text('Publisher: Image, Genres: none'), findsOneWidget);
    expect(find.text('From not decided to Saga (2012)'), findsOneWidget);
    expect(find.text('From not decided to No Match'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^LCS, ')), findsOneWidget);
    expect(find.text('Changed since'), findsOneWidget);
    expect(find.text('Undone'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(s.sent.single.$1, '/changes/4/undo');
    expect(find.text('Details of 30 series are as they were.'), findsOneWidget);
    await _shut(t);
  });

  testWidgets("an undo that's refused gives the server's reason", (t) async {
    await _pump(
        t,
        _Server({
          '/changes': {'items': [_change(3, 'matched')]},
          '/changes/3/undo': ApiException(409, '{"error":"It was changed again."}'),
        }),
        open: openMacChanges);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.text("That wasn't undone. It was changed again."), findsOneWidget);
    await _shut(t);
  });

  testWidgets('the Inbox counts up while LCS matches, and stops', (t) async {
    final s = _Server({
      'matching': {'done': 40, 'total': 130},
      '/review/matching': {'matching': {'done': 55, 'total': 130}},
    });
    await _pump(t, s, page: const MacInbox());
    expect(find.text('Matched 40 of 130 series.'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(find.text('Matched 55 of 130 series.'), findsOneWidget);
    s.answers['/review/matching'] = <String, Object?>{};
    s.answers.remove('matching');
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.textContaining('Matched 55'), findsNothing);
    expect(find.textContaining('Every series has been decided'), findsOneWidget);
  });

  testWidgets('Set aside: a series goes back to the Inbox', (t) async {
    final s = _Server({
      'aside': 4,
      '/review/set-aside': {
        'count': 1,
        'items': [{'series_id': 'a', 'name': 'Fanzine', 'issue_count': 2, 'year': 1999}],
      },
    });
    await _pump(t, s, page: const MacInbox());
    await t.tap(find.text('Set aside, 4'));
    await t.pumpAndSettle();
    expect(find.text('Set Aside'), findsOneWidget);
    expect(find.text('1999, 2 issues'), findsOneWidget);
    await t.tap(find.text('Return to Inbox'));
    await t.pumpAndSettle();
    expect(s.sent, [('reset', 'a')]);
    expect(find.text('Fanzine is in the Inbox again.'), findsOneWidget);
    await t.tap(find.text('Back to Inbox'));
    await t.pumpAndSettle();
    expect(find.text('Recent changes'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
  });

  testWidgets("a comic's cover date and colorist can be typed", (t) async {
    final issue = d.threeIssues.first;
    final s = _Server({
      '/comics/${issue.id}/people': {'colorist': 'Bo', 'editor': ''},
    });
    await _pump(t, s, open: (c) => showIssueEditor(c, issue, 's1'));
    expect(_text(t, 'details-colorist'), 'Bo');
    await t.enterText(_field('details-colorist'), 'Cy');
    await t.enterText(_field('details-cover_date'), '2012-03');
    await t.ensureVisible(find.text('Save'));
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(s.sent, [
      (issue.id, {'colorist': 'Cy', 'cover_date': '2012-03'}),
    ].map((e) => isA<(String, Object?)>()
        .having((x) => x.$1, 'comic', e.$1)
        .having((x) => x.$2, 'fields', e.$2)));
  });

  testWidgets('an older server has no such fields', (t) async {
    await _pump(t, _Server({}),
        open: (c) => showIssueEditor(c, d.threeIssues.first, 's1'));
    expect(find.text('Colorist'), findsNothing);
    expect(find.text('Writer'), findsOneWidget);
  });

  testWidgets('Save Library as a Table', (t) async {
    final calls = <MethodCall>[];
    const ch = MethodChannel('app.spinrack/reader');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      calls.add(c);
      return true;
    });
    addTearDown(() =>
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
    await _pump(t, _Server({'table': 1}), open: saveLibraryTable);
    expect(calls.single.arguments['name'],
        matches(RegExp(r'^LCS Library \d{4}-\d\d-\d\d\.xlsx$')));
    expect(find.text('Saved your library as a table.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await _pump(t, _Server({}), open: saveLibraryTable);
    expect(find.textContaining('too old'), findsOneWidget);
    expect(calls, hasLength(1));
  });

  test("teams come with a comic's characters", () {
    final i = SeriesIssue.fromJson({
      'id': 'x', 'name': 'x.cbz', 'characters': ['Alana'], 'teams': ['X-Men'],
    });
    expect(i.teams, ['X-Men']);
    expect(i.copyWith().teams, ['X-Men']);
  });
}
