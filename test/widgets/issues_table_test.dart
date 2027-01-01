import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/widgets/issues_table.dart';

import '../screens/mac_first_run_fakes.dart';

SeriesIssue _issue(String? n, String title) => SeriesIssue(
      id: 'c${n ?? 'x'}',
      name: 'Saga ${(n ?? 'x').padLeft(3, '0')}.cbz',
      number: n,
      coverUrl: '',
      status: 'unread',
      title: title,
      totalPages: 20,
    );

final _issues = [
  _issue('1', 'Echo'),
  _issue('2', 'Delta'),
  _issue('10', 'Alpha'),
  _issue('1.5', 'Bravo'),
  _issue(null, 'Charlie'),
];

class _Reveals extends FakeMacServer {
  _Reveals() : super(macStatus());
  final revealed = <String>[];
  @override
  Future<void> revealAllInFinder(List<String> paths) async => revealed.addAll(paths);
}

final _marked = <(String, bool)>[];
Future<void> _marker(BuildContext context, List<SeriesIssue> issues,
        {required bool read}) async =>
    _marked.addAll([for (final i in issues) (i.id, read)]);

ServerSource _source(String url) => ServerSource(
    id: 'x', name: 'x', type: SourceType.custom, baseUrl: url, authType: AuthType.basic);

Future<_Reveals> _pump(WidgetTester t, {String url = 'http://127.0.0.1:18081'}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final mac = _Reveals();
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      activeSourceProvider.overrideWithValue(_source(url)),
      macServerClientProvider.overrideWithValue(mac),
      queuesProvider.overrideWith((ref) => Stream.value(const [])),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: IssuesTable(
          seriesId: 's1',
          issues: _issues,
          folderPath: '/lib/Saga',
          markIssueOverride: _marker,
        ),
      ),
    ),
  ));
  await t.pump();
  return mac;
}

/// The titles of the rows, top to bottom.
List<String> _order(WidgetTester t) {
  final rows = t.widgetList<Container>(find.byWidgetPredicate(
      (w) => w is Container && w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('issue-row-')));
  return [
    for (final r in rows)
      t.widget<Text>(find.descendant(of: find.byWidget(r), matching: find.byType(Text)).at(1)).data!
  ];
}

Color? _rowColor(WidgetTester t, String id) =>
    t.widget<Container>(find.byKey(ValueKey('issue-row-$id'))).color;

Future<void> _rightClick(WidgetTester t, Finder f) async {
  final g = await t.startGesture(t.getCenter(f),
      kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
  await g.up();
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  setUp(_marked.clear);

  test("a file's path: in the series' folder, or in one inside it", () {
    SeriesIssue at(String path) => SeriesIssue(
        id: base64Url.encode(utf8.encode(path)).replaceAll('=', ''),
        name: path.split('/').last,
        coverUrl: '',
        status: 'unread');
    expect(issuePath('/lib/Saga', at('Saga/Saga 1.cbz')), '/lib/Saga/Saga 1.cbz');
    expect(issuePath('/lib/Naruto', at('Naruto/Volume 1/Ch 1.cbz')),
        '/lib/Naruto/Volume 1/Ch 1.cbz');
    expect(issuePath('/lib/Manga/Naruto', at('Manga/Naruto/Specials/ナルト.cbz')),
        '/lib/Manga/Naruto/Specials/ナルト.cbz');
    // Another server's id, or a folder it isn't in: the old way.
    expect(issuePath('/lib/Saga', _issues.first), '/lib/Saga/Saga 001.cbz');
    expect(issuePath('/lib/Saga', at('Other/Saga 1.cbz')), '/lib/Saga/Saga 1.cbz');
    // One of a joined series, in a folder of its own.
    expect(
        issuePath(
            '/lib/Saga',
            SeriesIssue.fromJson({
              'id': base64Url.encode(utf8.encode('Saga 2012/Saga 9.cbz')),
              'name': 'Saga 9.cbz', 'cover_url': '', 'status': 'unread',
              'library_folder': '/two/Saga 2012', 'joined_series_id': 's2',
            })),
        '/two/Saga 2012/Saga 9.cbz');
  });

  test('natural number compare', () {
    expect(compareIssueNumbers('2', '10'), lessThan(0));
    expect(compareIssueNumbers('1.5', '2'), lessThan(0));
    final numbers = ['10A', '2A', 'AU', '10', '.5', '2', '1/2', '1', '2B', '1.5', '0'];
    expect(numbers..sort(compareIssueNumbers),
        ['0', '.5', '1/2', '1', '1.5', '2', '2A', '2B', '10', '10A', 'AU']);
    expect(compareIssueNumbers('1', '1.5'), lessThan(0));
  });

  testWidgets('default sort is natural number', (t) async {
    await _pump(t);
    expect(_order(t), ['Echo', 'Bravo', 'Delta', 'Alpha', 'Charlie']);
  });

  testWidgets('header click reverses', (t) async {
    await _pump(t);
    await t.tap(find.text('#'));
    await t.pump();
    expect(_order(t), ['Alpha', 'Delta', 'Bravo', 'Echo', 'Charlie']);
    await t.tap(find.text('Title'));
    await t.pump();
    expect(_order(t), ['Alpha', 'Bravo', 'Charlie', 'Delta', 'Echo']);
  });

  testWidgets('selection survives sort', (t) async {
    await _pump(t);
    await t.tap(find.text('Alpha'));
    await t.pump();
    final selected = _rowColor(t, 'c10');
    expect(selected, isNot(_rowColor(t, 'c2')));
    await t.tap(find.text('Title'));
    await t.pump();
    expect(_order(t).first, 'Alpha');
    expect(_rowColor(t, 'c10'), selected);
    await t.pump(kDoubleTapTimeout); // let the row's double-tap timer lapse
  });

  testWidgets('mark read applies to every selected issue', (t) async {
    await _pump(t);
    await t.tap(find.text('Echo'));
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.tap(find.text('Delta'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    await _rightClick(t, find.text('Bravo'));
    await t.tap(find.text('Mark as Read'));
    await t.pump();
    expect(_marked.toSet(), {('c1', true), ('c1.5', true), ('c2', true)});
  });

  testWidgets('right-click on an unselected row acts on that row', (t) async {
    await _pump(t);
    await t.tap(find.text('Echo'));
    await t.pump();
    await _rightClick(t, find.text('Alpha'));
    await t.tap(find.text('Mark as Unread'));
    await t.pump();
    expect(_marked, [('c10', false)]);
  });

  testWidgets('cmd-A selects all', (t) async {
    await _pump(t);
    await t.tap(find.text('Echo'));
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump();
    await _rightClick(t, find.text('Alpha'));
    await t.tap(find.text('Mark as Read'));
    await t.pump();
    expect(_marked.length, 5);
  });

  testWidgets('show in finder hidden for remote sources', (t) async {
    await _pump(t, url: 'https://lcs.example');
    await _rightClick(t, find.text('Alpha'));
    expect(find.text('Mark as Read'), findsOneWidget);
    expect(find.text('Show in Finder'), findsNothing);
  });

  testWidgets('show in finder reveals the file', (t) async {
    final mac = await _pump(t);
    await _rightClick(t, find.text('Echo'));
    await t.tap(find.text('Show in Finder'));
    await t.pump();
    expect(mac.revealed, ['/lib/Saga/Saga 001.cbz']);
  });

  Future<void> ctrl(WidgetTester t, Future<void> Function() during) async {
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await during();
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('Control-click opens the menu, on the row it is over', (t) async {
    await _pump(t);
    await t.tap(find.text('Echo'));
    await t.pump();
    await ctrl(t, () => t.tap(find.text('Alpha')));
    await t.tap(find.text('Mark as Unread'));
    await t.pump();
    expect(_marked, [('c10', false)]);
  });

  testWidgets('by keyboard: arrows select, ⇧ selects more, ⌃Return is the menu',
      (t) async {
    await _pump(t);
    // The headings come first; then the table itself.
    for (var i = 0; i < 12 && _rowColor(t, 'c1') == Colors.transparent; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
    expect(_rowColor(t, 'c1'), isNot(Colors.transparent));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    await ctrl(t, () => t.sendKeyEvent(LogicalKeyboardKey.enter));
    expect(find.text('Mark as Read'), findsOneWidget);
    // The menu goes by the arrow keys too: Mark as Read comes after Preview.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(_marked.toSet(), {('c1.5', true), ('c2', true)});
    // And the keys are the table's again.
    await t.sendKeyEvent(LogicalKeyboardKey.end);
    await t.pump();
    await ctrl(t, () => t.sendKeyEvent(LogicalKeyboardKey.enter));
    _marked.clear();
    await t.tap(find.text('Mark as Unread'));
    await t.pumpAndSettle();
    expect(_marked, [('cx', false)]);
  });

  testWidgets('VoiceOver: a sentence per comic, selected, and how it is sorted',
      (t) async {
    final semantics = t.ensureSemantics();
    await _pump(t);
    expect(find.semantics.byLabel('Number, sorted ascending'), findsOne);
    expect(find.semantics.byLabel('Title'), findsOne);
    const row = '#1, Echo, file Saga 001.cbz, 20 pages, Unread';
    expect(find.semantics.byLabel(row), findsOne);
    t.semantics.tap(find.semantics.byLabel(row));
    await t.pump();
    expect(find.semantics.byLabel('$row, selected'), findsOne);
    t.semantics.tap(find.semantics.byLabel('Number, sorted ascending'));
    await t.pump();
    expect(find.semantics.byLabel('Number, sorted descending'), findsOne);
    expect(find.semantics.byLabel('$row, selected'), findsOne);

    t.semantics.tap(find.semantics.byLabel('Menu for #10'));
    await t.pumpAndSettle();
    await t.tap(find.text('Mark as Read'));
    await t.pumpAndSettle();
    expect(_marked, [('c10', true)]);
    semantics.dispose();
  });

  testWidgets('VoiceOver hears the row the arrow keys come to', (t) async {
    final semantics = t.ensureSemantics();
    final said = <String>[];
    t.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
        SystemChannels.accessibility, (m) async {
      if (m case {'type': 'announce', 'data': {'message': final String s}}) {
        said.add(s);
      }
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility, null));
    await _pump(t);
    await t.tap(find.text('Echo'));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump(kDoubleTapTimeout);
    expect(said, ['#1.5, Bravo, file Saga 1.5.cbz, 20 pages, Unread, selected']);
    semantics.dispose();
  });
}
