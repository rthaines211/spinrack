import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_offline.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/issues_table.dart';
import 'package:comic_reader_app/widgets/mac_details_editor.dart';
import 'package:comic_reader_app/widgets/series_shelves.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'desktop_series_detail_test.dart' as d;

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  final sent = <(String, Map<String, dynamic>)>[];
  Object? fail;

  Future<void> _take(String id, Map<String, dynamic> fields) async {
    if (fail case final e?) throw e;
    sent.add((id, fields));
  }

  @override
  Future<void> patchSeriesMetadata(String id, Map<String, dynamic> f) =>
      _take(id, f);
  @override
  Future<void> patchComicMetadata(String id, Map<String, dynamic> f) =>
      _take(id, f);
}

class _Mirror extends MirrorDatabase {
  _Mirror() : super(NativeDatabase.memory());
  final wrote = <(String, Map<String, dynamic>)>[];
  @override
  Future<void> updateSeriesPayloadLocal(
          String id, Map<String, dynamic> changes) async =>
      wrote.add((id, changes));
  @override
  Future<void> updateIssuePayloadLocal(
          String id, Map<String, dynamic> changes) async =>
      wrote.add((id, changes));
}

class _Mac extends MacServerNotifier {
  _Mac(this.folders, {this.serverState = 'running'});
  final Map<String, bool> folders;
  final String serverState;
  @override
  MacServerStatus? build() => MacServerStatus.fromMap({
        'state': serverState,
        'folders': [
          for (final MapEntry(:key, :value) in folders.entries)
            {'path': key, 'online': value},
        ],
      });
}

final _long = List.filled(40, 'A soldier and a thief run.').join(' ');

SeriesDetail _saga({List<SeriesIssue>? issues, String? description}) =>
    SeriesDetail(
      id: 's1',
      name: 'Saga',
      folderPath: '/Volumes/NAS/Comics/Saga',
      issueCount: 3,
      readCount: 0,
      coverUrl: '',
      writer: 'Tom King',
      penciller: 'Fiona Staples',
      publisher: 'Image',
      genres: const ['Fantasy', 'War'],
      year: 2014,
      startYear: 2012,
      description: description ?? _long,
      issues: issues ?? d.threeIssues,
    );

Finder _field(String key) => find.descendant(
    of: find.byKey(ValueKey('details-$key')), matching: find.byType(TextField));

/// One save, for [id], of exactly [fields].
void isOnly(List<(String, Map<String, dynamic>)> saves, String id,
    Map<String, dynamic> fields) {
  expect(saves, hasLength(1));
  expect(saves.single.$1, id);
  expect(saves.single.$2, fields);
}

void main() {
  late _Api api;
  late _Mirror db;
  setUp(() {
    isMac = true;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    api = _Api();
    db = _Mirror();
  });
  tearDown(() async {
    isMac = false;
    await db.close();
  });

  Future<ProviderContainer> page(WidgetTester t,
          {SeriesDetail? detail,
          Map<String, bool> folders = const {},
          String state = 'running'}) =>
      d.pumpDetail(t, detail ?? _saga(),
          mac: () => _Mac(folders, serverState: state), extra: [
        apiClientProvider.overrideWithValue(api),
        mirrorDbProvider.overrideWithValue(db),
        syncEngineProvider.overrideWithValue(null),
      ]);

  Future<void> edit(WidgetTester t, {SeriesDetail? detail}) async {
    await page(t, detail: detail);
    await t.tap(find.text('Edit Details…'));
    await t.pumpAndSettle();
    expect(find.byType(MacDetailsEditor), findsOneWidget);
  }

  Future<void> save(WidgetTester t) async {
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester t, Finder f) async {
    final g = await t.startGesture(t.getCenter(f),
        kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await g.up();
    await t.pumpAndSettle();
  }

  testWidgets('a series: only what was changed is saved', (t) async {
    await edit(t);
    expect(t.widget<TextField>(_field('year')).controller!.text, '2012');
    await t.enterText(_field('writer'), ' Brian K. Vaughan ');
    await t.enterText(_field('genres'), 'Space Opera, , Fantasy');
    await t.enterText(_field('year'), '2013');
    await save(t);
    expect(find.byType(MacDetailsEditor), findsNothing);
    final want = {
      'writer': 'Brian K. Vaughan',
      'genres': ['Space Opera', 'Fantasy'],
      'year': 2013,
    };
    isOnly(api.sent, 's1', want);
    // The page shows the start year first.
    isOnly(db.wrote, 's1', {...want, 'start_year': 2013});
  });

  testWidgets('nothing changed, nothing sent', (t) async {
    await edit(t);
    await save(t);
    expect(find.byType(MacDetailsEditor), findsNothing);
    expect(api.sent, isEmpty);
  });

  testWidgets('a name and a full year are asked for; no year is fine',
      (t) async {
    await edit(t);
    await t.enterText(_field('name'), '  ');
    await save(t);
    expect(find.text('Type a name for the series.'), findsOneWidget);
    await t.enterText(_field('name'), 'Saga');
    await t.enterText(_field('year'), '12');
    await save(t);
    expect(find.text('Type the year with four digits.'), findsOneWidget);
    expect(api.sent, isEmpty);
    await t.enterText(_field('year'), '');
    await save(t);
    isOnly(api.sent, 's1', {'year': 0});
  });

  testWidgets('a save that fails says so and keeps what was typed', (t) async {
    await edit(t);
    api.fail = ApiException(404, '{"error": "series not found"}');
    await t.enterText(_field('publisher'), 'Vertigo');
    await save(t);
    expect(find.text("That wasn't saved. series not found."), findsOneWidget);
    expect(t.widget<TextField>(_field('publisher')).controller!.text, 'Vertigo');
    expect(db.wrote, isEmpty);
    api.fail = null;
    await save(t);
    isOnly(api.sent, 's1', {'publisher': 'Vertigo'});
  });

  testWidgets('Esc asks before it drops what was typed', (t) async {
    await edit(t);
    await t.enterText(_field('name'), 'Sagas');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Close without saving?'), findsOneWidget);
    await t.tap(find.text('Cancel').last);
    await t.pumpAndSettle();
    expect(find.byType(MacDetailsEditor), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.tap(find.text("Don't Save"));
    await t.pumpAndSettle();
    expect(find.byType(MacDetailsEditor), findsNothing);
    expect(api.sent, isEmpty);
  });

  testWidgets("a comic: from its menu, also an annual's number", (t) async {
    const annual = SeriesIssue(
        id: 'a1',
        name: 'Saga Annual 01.cbz',
        number: '1',
        coverUrl: '',
        status: 'unread',
        annual: true,
        movable: true);
    await page(t, detail: _saga(issues: const [annual]));
    await rightClick(t, find.text('Annual 1'));
    await t.tap(find.text('Edit Details…').last);
    await t.pumpAndSettle();
    expect(find.text('Saga Annual 01.cbz'), findsOneWidget);
    await t.enterText(_field('number'), '2');
    await t.enterText(_field('title'), 'Home');
    await t.tap(find.text('Not set'));
    await t.pumpAndSettle();
    await t.tap(find.text('Annual').last);
    await t.pumpAndSettle();
    await save(t);
    final want = {'number': '2', 'title': 'Home', 'format': 'annual'};
    isOnly(api.sent, 'a1', want);
    isOnly(db.wrote, 'a1', {...want, 'annual_number': '2'});
  });

  testWidgets('several comics at once have no Edit Details', (t) async {
    final c = await page(t);
    c.read(seriesFilesProvider.notifier).show(true);
    await t.pumpAndSettle();
    final row = find.byWidgetPredicate(
        (w) => w.key is ValueKey && '${w.key}'.contains('issue-row-'));
    await t.tap(row.first);
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump();
    await rightClick(t, row.first);
    expect(find.text('Mark as Read'), findsOneWidget);
    expect(find.text('Edit Details…'), findsOneWidget); // the page's button
  });

  testWidgets('genres are links, and a long description folds', (t) async {
    final c = await page(t);
    final text = find.text(_long);
    final folded = t.getSize(text).height;
    await t.ensureVisible(find.text('More'));
    await t.tap(find.text('More'));
    await t.pumpAndSettle();
    expect(t.getSize(text).height, greaterThan(folded * 2));
    await t.ensureVisible(find.text('Less'));
    await t.tap(find.text('Less'));
    await t.pumpAndSettle();
    expect(t.getSize(text).height, folded);
    await t.ensureVisible(find.text('War'));
    await t.tap(find.text('War'));
    await t.pump();
    expect(c.read(libraryFilterProvider).genre, 'War');
  });

  testWidgets('a short description has no More', (t) async {
    await page(t, detail: _saga(description: 'A family runs.'));
    expect(find.text('A family runs.'), findsOneWidget);
    expect(find.text('More'), findsNothing);
  });

  group('an offline folder', () {
    test('is the nearest one a series is in', () {
      const folders = [
        MacFolder(path: '/Volumes/NAS', online: false),
        MacFolder(path: '/Volumes/NAS/Comics', online: true),
        MacFolder(path: '/Volumes/USB', online: false),
      ];
      expect(offlineFolderOf('/Volumes/NAS/Manga/Akira', folders), '/Volumes/NAS');
      expect(offlineFolderOf('/Volumes/NAS/Comics/Saga', folders), isNull);
      expect(offlineFolderOf('/Volumes/USB', folders), '/Volumes/USB');
      expect(offlineFolderOf('/Volumes/USB 2/Saga', folders), isNull);
      expect(offlineFolderOf('', folders), isNull);
    });

    testWidgets('its page says so, and its comics say why they stay shut',
        (t) async {
      const here = SeriesIssue(
          id: 'here',
          name: 'Saga 4.cbz',
          number: '4',
          coverUrl: '',
          status: 'unread',
          libraryFolder: '/Users/me/Comics');
      await page(t,
          detail: _saga(issues: [...d.threeIssues, here]),
          folders: {'/Volumes/NAS/Comics': false, '/Users/me/Comics': true});
      expect(
          find.text('/Volumes/NAS/Comics is offline. Connect its drive or '
              'network share to read these comics.'),
          findsOneWidget);
      expect(find.text('Offline'), findsNWidgets(3));
      await t.tap(find.text('#1'));
      await t.pumpAndSettle();
      expect(find.text("This comic's folder is offline"), findsOneWidget);
      expect(find.byType(ReaderScreen), findsNothing);
    });

    testWidgets('a series in it is dimmed on the shelves', (t) async {
      final overrides = await d.detailOverrides(_saga(), extra: [
        macServerProvider.overrideWith(() => _Mac(
            {'/Volumes/NAS/Comics': false, '/Users/me/Comics': true})),
        allSeriesProvider.overrideWithValue(const []), // no mirror opened
      ]);
      await t.pumpWidget(ProviderScope(
        overrides: overrides.cast(),
        child: MaterialApp(
          home: Row(children: [
            for (final path in ['/Volumes/NAS/Comics/Saga', '/Users/me/Comics/Bone'])
              SizedBox(
                width: 120,
                height: 240,
                child: SeriesOnShelf(
                    series: Series.fromJson({
                  'id': path,
                  'name': path.split('/').last,
                  'folder_path': path,
                  'issue_count': 2,
                })),
              ),
          ]),
        ),
      ));
      await t.pump();
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('2 issues'), findsOneWidget);
      expect(
          [for (final c in t.widgetList<ShelfCover>(find.byType(ShelfCover))) c.dimmed],
          [true, false]);
    });
  });

  test('pages: what the file has, not the 1 a mark leaves', () {
    SeriesIssue i({int? total, int? file}) => SeriesIssue.fromJson({
          'id': 'x',
          'name': 'x.cbz',
          'total_pages': total,
          'file_pages': file,
        });
    expect(issuePages(i(file: 24)), 24);
    expect(issuePages(i(total: 1, file: 24)), 24);
    expect(issuePages(i(total: 1)), isNull);
    expect(issuePages(i(total: 22)), 22);
    expect(issuePages(i()), isNull);
  });
}
