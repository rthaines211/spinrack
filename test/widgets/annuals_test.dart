import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/desktop_series_detail.dart';
import 'package:comic_reader_app/widgets/issue_grid_view.dart';
import 'package:comic_reader_app/widgets/issue_list_view.dart';
import 'package:comic_reader_app/widgets/issues_table.dart';
import 'package:comic_reader_app/widgets/look_series.dart';
import 'package:comic_reader_app/widgets/series_detail_panel.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Net extends ConnectivityNotifier {
  _Net(this.online);
  final bool online;
  @override
  bool build() => online;
}

/// Records what is asked of LCS.
class _Lcs extends ApiClient {
  _Lcs() : super(baseUrl: 'http://127.0.0.1:18081', deviceId: 't');
  final asked = <String>[];
  bool down = false;

  @override
  Future<void> setAnnualOf(String annualId, String? seriesId) async {
    asked.add('$annualId in ${seriesId ?? 'none'}');
    if (down) throw ApiException(500, 'no');
  }

  @override
  Future<void> setReadAfter(String comicId, String after) async {
    asked.add('$comicId after "$after"');
    if (down) throw ApiException(500, 'no');
  }
}

Map<String, dynamic> _issue(String id, String number, String date,
        {bool annual = false, String status = 'unread', String? after}) =>
    {
      'id': id,
      'name': annual ? 'Batman Annual 00$number.cbz' : 'Batman 00$number.cbz',
      'number': number,
      'cover_date': date,
      'status': status,
      'current_page': status == 'completed' ? 20 : null,
      'total_pages': 20,
      if (annual) 'annual': true,
      if (annual) 'annual_series_id': 'ann',
      'read_after': ?after,
    };

SeriesDetail _batman(
        {bool count = true, List<String> read = const [], String? after}) =>
    SeriesDetail.fromJson({
      'id': 'bat',
      'name': 'Batman',
      'folder_path': '/lib/Batman',
      'issue_count': 5,
      'read_count': read.length,
      'issues': [
        for (final (id, n, date) in [
          ('r1', '1', '2016-08'),
          ('r2', '2', '2016-09'),
          ('r3', '3', '2016-11'),
        ])
          _issue(id, n, date,
              status: read.contains(id) ? 'completed' : 'unread'),
        for (final (id, n, date) in [
          ('a1', '1', '2016-09'),
          ('a2', '2', '2017-11'),
        ])
          _issue(id, n, date,
              annual: true,
              status: read.contains(id) ? 'completed' : 'unread',
              after: id == 'a1' ? after : null),
      ],
      'annual_series': [
        {'id': 'ann', 'name': 'Batman Annual'}
      ],
    }, countAnnuals: count);

/// [_batman] with only the issues whose id [keep] takes.
SeriesDetail _only(bool Function(String id) keep) {
  final d = _batman();
  return SeriesDetail(
    id: d.id,
    name: d.name,
    folderPath: d.folderPath,
    issueCount: 2,
    readCount: 0,
    coverUrl: '',
    issues: [
      for (final i in d.issues)
        if (keep(i.id)) i,
    ],
  );
}

/// Annuals LCS left by themselves.
SeriesDetail _loose({bool suggest = true}) => SeriesDetail.fromJson({
      'id': 'ann',
      'name': 'Batman Annual',
      'issue_count': 2,
      'issues': [
        {'id': 'a1', 'name': 'Batman Annual 001.cbz', 'number': '1'},
        {'id': 'a2', 'name': 'Batman Annual 002.cbz', 'number': '2'},
      ],
      'is_annual': true,
      if (suggest) 'annual_suggestion': {'id': 'bat', 'name': 'Batman'},
    });

const _lcs = ServerSource(
  id: 'mac',
  name: 'LCS',
  type: SourceType.custom,
  baseUrl: 'http://127.0.0.1:18081',
  authType: AuthType.basic,
);

MirrorSeries _inLibrary(String id, String name) => MirrorSeries(
    series: Series.fromJson({'id': id, 'name': name, 'issue_count': 3}),
    lastReadAt: null);

late _Lcs _client;
var _closed = 0;

Future<void> _pump(WidgetTester t, SeriesDetail d,
    {bool online = true,
    bool gutter = true,
    Size size = const Size(700, 1500)}) async {
  _client = _Lcs();
  _closed = 0;
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = MirrorDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(() => _Net(online)),
      activeSourceProvider.overrideWithValue(_lcs),
      isCustomSourceProvider.overrideWithValue(gutter),
      isLocalSourceProvider.overrideWithValue(false),
      libraryFeaturesProvider.overrideWithValue(false),
      onDeviceProvider.overrideWithValue(
          (comicIds: const <String>{}, perSeries: const <String, int>{})),
      downloadedComicIdsProvider
          .overrideWith((ref, id) async => const <String>{}),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
      coversDirProvider.overrideWithValue(null),
      queuesProvider.overrideWith((ref) => Stream.value(const [])),
      seriesDetailProvider.overrideWith((ref, id) => Stream.value(d)),
      // The menu's lock row reads this one.
      wholeLibraryProvider.overrideWith((ref) => Stream.value(const [])),
      mirrorLibraryProvider.overrideWith((ref) => Stream.value([
            _inLibrary('x', 'Aquaman'),
            _inLibrary('ann', 'Batman Annual'),
            _inLibrary('bat', 'Batman'),
            _inLibrary('bb', 'Batgirl'),
          ])),
      apiClientProvider.overrideWithValue(_client),
      syncQueueProvider.overrideWithValue(null),
      syncEngineProvider.overrideWithValue(null),
      downloadManagerProvider.overrideWithValue(null),
      mirrorDbProvider.overrideWithValue(db),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      home: Scaffold(
        body: Builder(builder: (_) {
          return isMac
              ? DesktopSeriesDetail(seriesId: d.id, onBack: () => _closed++)
              : SeriesDetailPanel(
                  seriesId: d.id,
                  accent: Colors.orange,
                  onClose: () => _closed++);
        }),
      ),
    ),
  ));
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

double _top(WidgetTester t, Finder f) => t.getTopLeft(f).dy;

Finder _tile(String id) => find.byWidgetPredicate((w) =>
    w is LookIssueTile && w.issue.id == id ||
    w is LookIssueRow && w.issue.id == id ||
    w is IssueGridTile && w.issue.id == id ||
    w is IssueListRow && w.issue.id == id);

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await _settle(t);
}

ReaderScreen _reader(WidgetTester t) =>
    t.widget<ReaderScreen>(find.byType(ReaderScreen, skipOffstage: false));

void main() {
  tearDown(() {
    newLook = false;
    isMac = false;
  });

  group('look D', () {
    setUp(() => newLook = true);

    testWidgets('annuals have a tab of their own, at the top of the list',
        (t) async {
      final semantics = t.ensureSemantics();
      await _pump(t, _batman(read: ['r1', 'a1']));
      // Issues first, with the way to the annuals above them.
      expect(find.text('3 issues'), findsOneWidget);
      expect(find.textContaining('2 of 5 read'), findsOneWidget);
      expect(_tile('r3'), findsOneWidget);
      expect(_tile('a1'), findsNothing);
      expect(_top(t, find.text('Annuals')), lessThan(_top(t, _tile('r1'))));
      expect(find.bySemanticsLabel('Change annuals'), findsNothing);

      await _tap(t, find.text('Annuals'));
      expect(find.text('2 annuals, 1 read'), findsOneWidget);
      expect(find.text('Annual 1'), findsOneWidget);
      expect(find.text('Annual 2'), findsOneWidget);
      expect(find.text('Missing'), findsNothing);
      expect(_tile('r1'), findsNothing);
      expect(_top(t, find.text('Annuals')), lessThan(_top(t, _tile('a1'))));

      // The same in the list.
      await _tap(t, find.bySemanticsLabel('Show a list'));
      expect(_top(t, _tile('a2')), greaterThan(_top(t, _tile('a1'))));
      expect(_tile('r1'), findsNothing);

      // By state, each tab sorts its own.
      await _tap(t, find.bySemanticsLabel('Show unread first'));
      expect(_top(t, _tile('a1')), greaterThan(_top(t, _tile('a2'))));
      await _tap(t, find.text('Issues'));
      expect(_tile('a1'), findsNothing);
      expect(_top(t, _tile('r1')), greaterThan(_top(t, _tile('r3'))));
      semantics.dispose();
    });

    testWidgets('no annuals, no tabs', (t) async {
      await _pump(t, _only((i) => !i.startsWith('a')));
      expect(find.text('Issues'), findsOneWidget);
      expect(find.text('Annuals'), findsNothing);
      expect(_tile('r1'), findsOneWidget);
    });

    testWidgets('nothing but annuals: they are what the page lists', (t) async {
      await _pump(t, _only((i) => i.startsWith('a')));
      expect(find.text('Issues'), findsNothing);
      expect(find.text('Annuals'), findsOneWidget);
      expect(_tile('a1'), findsOneWidget);
    });

    testWidgets('the tabs fit a phone with large text', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(t, _batman(), size: const Size(390, 1800));
      await _tap(t, find.text('Annuals'));
      expect(_tile('a1'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('not counted: the series is finished without them', (t) async {
      await _pump(t, _batman(count: false, read: ['r1', 'r2', 'r3']));
      expect(find.textContaining('All 3 read'), findsOneWidget);
      expect(find.text('Read again'), findsOneWidget);
      await _tap(t, find.text('Annuals'));
      expect(find.text('2 annuals, not counted'), findsOneWidget);
    });

    testWidgets('the button and Next follow the reading order', (t) async {
      await _pump(t, _batman(read: ['r1', 'r2']));
      expect(find.text('Read Annual 1'), findsOneWidget);
      await _tap(t, find.text('Read Annual 1'));
      final reader = _reader(t);
      expect(reader.comicId, 'a1');
      expect([for (final i in reader.seriesIssues!) i.id],
          ['r1', 'r2', 'a1', 'r3', 'a2']);
      expect(reader.currentIssueIndex, 2);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a hold chooses when an annual is read', (t) async {
      await _pump(t, _batman());
      await _tap(t, find.text('Annuals'));
      await t.longPress(_tile('a1'));
      await _settle(t);
      expect(find.text('Batman Annual 1'), findsOneWidget);
      expect(find.text('After #2'), findsOneWidget);
      await _tap(t, find.text('Choose when to read it'));
      await _tap(t, find.text('After #1'));
      expect(_client.asked, ['a1 after "r1"']);

      await t.longPress(_tile('a1'));
      await _settle(t);
      await _tap(t, find.text('Choose when to read it'));
      await _tap(t, find.text('At the end'));
      expect(_client.asked.last, 'a1 after "end"');
    });

    testWidgets('going back to when it came out', (t) async {
      await _pump(t, _batman(after: 'r1'));
      await _tap(t, find.text('Annuals'));
      await t.longPress(_tile('a1'));
      await _settle(t);
      expect(find.text('After #1'), findsOneWidget);
      await _tap(t, find.text('Choose when to read it'));
      await _tap(t, find.text('When it came out'));
      expect(_client.asked, ['a1 after ""']);
    });

    testWidgets('a regular issue has none of that', (t) async {
      await _pump(t, _batman());
      await t.longPress(_tile('r1'));
      await _settle(t);
      expect(find.text('Batman #1'), findsOneWidget);
      expect(find.text('Choose when to read it'), findsNothing);
      expect(find.text('Show as its own series'), findsNothing);
    });

    testWidgets('a series with nothing in it still opens', (t) async {
      await _pump(t, SeriesDetail.fromJson({'id': 'e', 'name': 'Empty'}));
      expect(t.takeException(), isNull);
      expect(find.text('This series has no issues.'), findsOneWidget);
    });

    testWidgets('annuals come out again, with Undo', (t) async {
      final semantics = t.ensureSemantics();
      await _pump(t, _batman());
      await _tap(t, find.text('Annuals'));
      await _tap(t, find.bySemanticsLabel('Change annuals'));
      await _tap(t, find.text('Batman Annual'));
      expect(_client.asked, ['ann in none']);
      expect(find.text('Batman Annual is its own series now.'), findsOneWidget);
      await _tap(t, find.text('Undo'));
      expect(_client.asked.last, 'ann in bat');
      semantics.dispose();
    });

    testWidgets('a change that does not reach LCS says so', (t) async {
      await _pump(t, _loose());
      _client.down = true;
      await _tap(t, find.textContaining('Tap to put them there'));
      expect(find.textContaining("That didn't save."), findsOneWidget);
      expect(_closed, 0);
    });

    testWidgets('annuals by themselves: the likely series is one tap away',
        (t) async {
      await _pump(t, _loose());
      expect(find.text('Annuals'), findsNothing);
      expect(find.text('#1'), findsOneWidget);
      await _tap(t, find.textContaining('Tap to put them there'));
      expect(_client.asked, ['ann in bat']);
      expect(_closed, 1);
      expect(find.text('Batman Annual is now in Batman.'), findsOneWidget);
      await _tap(t, find.text('Undo'));
      expect(_client.asked.last, 'ann in none');
    });

    testWidgets('or any other, from the menu, the likely one first', (t) async {
      final semantics = t.ensureSemantics();
      await _pump(t, _loose(suggest: false));
      expect(find.textContaining('These look like'), findsNothing);
      await _tap(t, find.bySemanticsLabel('More').first);
      await _tap(t, find.text('Put in another series'));
      expect(_top(t, find.text('Batman')), lessThan(_top(t, find.text('Aquaman'))));
      await _tap(t, find.text('Aquaman'));
      expect(_client.asked, ['ann in x']);
      semantics.dispose();
    });

    testWidgets('offline, and on another server, nothing can be moved',
        (t) async {
      final semantics = t.ensureSemantics();
      await _pump(t, _batman(), online: false);
      await _tap(t, find.text('Annuals'));
      expect(_tile('a1'), findsOneWidget);
      expect(find.bySemanticsLabel('Change annuals'), findsNothing);
      await _pump(t, _loose(), online: false);
      expect(find.textContaining('put them there'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await _pump(t, _loose(), gutter: false);
      expect(find.textContaining('put them there'), findsNothing);
      semantics.dispose();
    });
  });

  group('the old look', () {
    testWidgets('has the tab in both views', (t) async {
      final semantics = t.ensureSemantics();
      await _pump(t, _batman(), size: const Size(700, 2200));
      expect(find.text('3 issues'), findsOneWidget);
      expect(_tile('a1'), findsNothing);
      expect(_top(t, find.text('Annuals')), lessThan(_top(t, _tile('r1'))));
      await _tap(t, find.text('Annuals'));
      expect(find.text('2 annuals'), findsOneWidget);
      expect(_tile('a1'), findsOneWidget);
      expect(_tile('r1'), findsNothing);
      await _tap(t, find.bySemanticsLabel('Grid view'));
      expect(find.text('Annual 1'), findsWidgets);
      expect(_tile('r1'), findsNothing);
      await _tap(t, find.text('Issues').last);
      expect(_tile('r1'), findsOneWidget);
      expect(_tile('a1'), findsNothing);
      semantics.dispose();
    });

    testWidgets('and fits a phone', (t) async {
      await _pump(t, _batman(count: false), size: const Size(600, 2200));
      await _tap(t, find.text('Annuals'));
      expect(find.text('2 annuals, not counted'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('and the same choices', (t) async {
      await _pump(t, _batman(), size: const Size(700, 2200));
      await _tap(t, find.text('Annuals'));
      await t.longPress(_tile('a1'));
      await _settle(t);
      await _tap(t, find.text('Choose When to Read It'));
      await _tap(t, find.text('At the end'));
      expect(_client.asked, ['a1 after "end"']);
      await t.longPress(_tile('a2'));
      await _settle(t);
      await _tap(t, find.text('Show as Its Own Series'));
      expect(_client.asked.last, 'ann in none');
    });

    testWidgets('annuals by themselves', (t) async {
      await _pump(t, _loose(), size: const Size(700, 2200));
      await _tap(t, find.text('Put them in Batman'));
      expect(_client.asked, ['ann in bat']);
      expect(_closed, 1);
    });
  });

  group('LCS on the Mac', () {
    setUp(() => isMac = true);
    const window = Size(1280, 900);

    testWidgets('annuals have a tab of their own, and come out again',
        (t) async {
      await _pump(t, _batman(), size: window);
      expect(_top(t, find.text('Annuals')), lessThan(_top(t, find.text('#3'))));
      expect(find.text('Annual 1'), findsNothing);
      await _tap(t, find.text('Annuals'));
      expect(find.text('Annual 1'), findsOneWidget);
      expect(find.text('#3'), findsNothing);
      await _tap(t, find.text('Change…'));
      // In LCS's look, with its words and a way out.
      expect(find.textContaining('Click one that'), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      await _tap(t, find.widgetWithText(ShopButton, 'Cancel'));
      expect(_client.asked, isEmpty);
      await _tap(t, find.text('Change…'));
      await _tap(t, find.text('Batman Annual'));
      expect(_client.asked, ['ann in none']);
      // The message goes away by itself, and Undo works until then.
      final said = find.text('Batman Annual is its own series now.');
      await t.pump(const Duration(seconds: 5));
      expect(said, findsOneWidget);
      expect(find.text('Undo').hitTestable(), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await _settle(t);
      expect(said, findsNothing);
    });

    testWidgets('right-click chooses when one is read, not where its file is',
        (t) async {
      await _pump(t, _batman(), size: window);
      await _tap(t, find.text('Annuals'));
      await t.tap(find.text('Annual 1'), buttons: kSecondaryButton);
      await _settle(t);
      expect(find.text('Show in Finder'), findsOneWidget); // the series' own
      await _tap(t, find.text('Choose When to Read It…'));
      await _tap(t, find.text('After #3'));
      expect(_client.asked, ['a1 after "r3"']);
    });

    testWidgets('files have the tab too, and list them as A1', (t) async {
      await _pump(t, _batman(), size: window);
      ProviderScope.containerOf(t.element(find.byType(DesktopSeriesDetail)))
          .read(seriesFilesProvider.notifier)
          .show(true);
      await _settle(t);
      List<String> rows() => [
            for (final i
                in t.widget<IssuesTable>(find.byType(IssuesTable)).issues)
              i.id
          ];
      expect(rows(), ['r1', 'r2', 'r3']);
      expect(find.text('A1'), findsNothing);
      await _tap(t, find.text('Annuals'));
      expect(rows(), ['a1', 'a2']);
      expect(find.text('A1'), findsOneWidget);
    });

    testWidgets('no annuals, no tabs', (t) async {
      await _pump(t, _only((i) => !i.startsWith('a')), size: window);
      expect(find.text('Annuals'), findsNothing);
      expect(find.text('#1'), findsOneWidget);
    });

    test('a mixed list still keeps annuals after the rest', () {
      final all = _batman().issues;
      expect([for (final i in sortIssues(all, IssueSort.number, true)) i.id],
          ['r1', 'r2', 'r3', 'a1', 'a2']);
      expect([for (final i in sortIssues(all, IssueSort.number, false)) i.id],
          ['r3', 'r2', 'r1', 'a2', 'a1']);
    });

    testWidgets('annuals by themselves', (t) async {
      await _pump(t, _loose(), size: window);
      expect(find.text('Put in Another Series…'), findsOneWidget);
      expect(find.textContaining('Tap'), findsNothing);
      await _tap(t, find.widgetWithText(ShopButton, 'Put them in Batman'));
      expect(_client.asked, ['ann in bat']);
    });
  });
}
