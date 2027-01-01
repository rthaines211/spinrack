import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/library_filter.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/widgets/desktop_series_detail.dart';
import 'package:comic_reader_app/widgets/scan_report.dart';
import 'package:comic_reader_app/widgets/issues_table.dart';

SeriesIssue issue(String n,
        {String status = 'unread',
        int? page,
        String? date,
        String? name,
        String? writeback}) =>
    SeriesIssue(
      id: 'c$n',
      name: name ?? 'Saga ${n.padLeft(3, '0')}.cbz',
      number: n,
      coverUrl: '',
      status: status,
      currentPage: page,
      totalPages: 20,
      coverDate: date,
      writebackStatus: writeback,
    );

SeriesDetail series(List<SeriesIssue> issues,
        {int read = 0,
        String folder = '/lib/Saga',
        String writer = 'Tom King',
        String? description}) =>
    SeriesDetail(
      id: 's1',
      name: 'Saga',
      folderPath: folder,
      issueCount: issues.length,
      readCount: read,
      coverUrl: '',
      writer: writer,
      description: description,
      penciller: 'Fiona Staples',
      publisher: 'DC',
      startYear: 2016,
      issues: issues,
    );

final threeIssues = [
  issue('1', date: '2016-03-01'),
  issue('2', status: 'in_progress', page: 4, date: '2018-01-01'),
  issue('3', date: '2020-07-01'),
];

class _Queue extends ReviewQueueNotifier {
  _Queue(this.ids);
  final List<String> ids;
  @override
  Future<ReviewQueueState> build() async => ReviewQueueState(items: [
        for (final id in ids)
          ReviewItem(
            seriesId: id,
            name: 'x',
            state: 'unmatched',
            localCoverUrl: '',
            guessVolumeId: '',
            guessSource: '',
            guessName: '',
            guessPublisher: '',
            guessYear: '',
            guessIssueCount: 0,
            guessCoverUrl: '',
          )
      ]);
}

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class _NoCollections extends CollectionsNotifier {
  @override
  Future<List<Collection>> build() async => const [];
}

class _Reveals extends MacServer {
  final revealed = <String>[];
  @override
  Future<void> revealAllInFinder(List<String> paths) async => revealed.addAll(paths);
}

class _MacStatus extends MacServerNotifier {
  _MacStatus(this.matchingData);
  final String? matchingData;
  @override
  MacServerStatus? build() => MacServerStatus.fromMap(
      {'state': 'running', 'matchingData': matchingData});
}

class _NoMac extends MacServerNotifier {
  @override
  MacServerStatus? build() => null;
}

const macSource = ServerSource(
  id: 'mac',
  name: 'This Mac',
  type: SourceType.custom,
  baseUrl: 'http://127.0.0.1:18081',
  authType: AuthType.basic,
);

/// A server that scans one series: [answers] are what it says, one per ask.
class _Rescans extends ApiClient {
  _Rescans(this.answers) : super(baseUrl: 'http://t', deviceId: 'd');
  final List<SeriesScan?> answers;
  final asked = <String>[];
  ApiException? refuses;

  @override
  Future<void> rescanSeries(String seriesId) async {
    asked.add(seriesId);
    if (refuses case final e?) throw e;
  }

  @override
  Future<ScanStatus> getScanStatus() async => ScanStatus(
      seriesScan: answers.length > 1 ? answers.removeAt(0) : answers.first);
}

/// Overrides every desktop detail test needs; [extra] adds more.
Future<List<Object>> detailOverrides(SeriesDetail d,
    {List<String> review = const [],
    ServerSource source = macSource,
    bool lists = true,
    Stream<SeriesDetail> Function()? load,
    List<Object> extra = const []}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return [
    sharedPrefsProvider.overrideWithValue(prefs),
    seriesDetailProvider.overrideWith((ref, id) => load?.call() ?? Stream.value(d)),
    reviewQueueProvider.overrideWith(() => _Queue(review)),
    libraryFeaturesProvider.overrideWithValue(true),
    activeSourceProvider.overrideWithValue(source),
    issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
    coversDirProvider.overrideWithValue(null),
    if (lists) ...[
      queuesProvider.overrideWith((ref) => Stream.value(const [])),
      collectionsProvider.overrideWith(_NoCollections.new),
    ],
    ...extra,
  ];
}

Future<ProviderContainer> pumpDetail(WidgetTester t, SeriesDetail d,
    {List<String> review = const [],
    ServerSource source = macSource,
    VoidCallback? onBack,
    String? matchingData = '/cv.db',
    MacServerNotifier Function()? mac,
    Stream<SeriesDetail> Function()? load,
    List<Object> extra = const []}) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  final overrides = await detailOverrides(d, review: review, source: source, load: load, extra: [
    connectivityProvider.overrideWith(_Online.new),
    macServerProvider.overrideWith(mac ?? () => _MacStatus(matchingData)),
    ...extra,
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: overrides.cast(),
    child: MaterialApp(
      home: Scaffold(
        body: DesktopSeriesDetail(seriesId: 's1', onBack: onBack ?? () {}),
      ),
    ),
  ));
  await t.pump();
  await t.pump();
  return ProviderScope.containerOf(t.element(find.byType(DesktopSeriesDetail)));
}

const _unsure = "LCS isn't sure which series this is.";

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  testWidgets('a description keeps its paragraphs', (t) async {
    await pumpDetail(t, series(threeIssues, description: 'One.\n\nTwo.'));
    expect(find.text('One.\n\nTwo.'), findsOneWidget);
  });

  testWidgets('header shows publisher, years, creators, progress', (t) async {
    await pumpDetail(t, series(threeIssues));
    expect(find.text('Saga'), findsOneWidget);
    expect(find.text('DC'), findsOneWidget);
    expect(find.text('2016–2020'), findsOneWidget);
    expect(find.text('Tom King'), findsOneWidget);
    expect(find.text('0 of 3 read'), findsOneWidget);
  });

  for (final gone in [false, true]) {
    testWidgets(
        gone ? 'a series that left the library says so' : "a page that can't load",
        (t) async {
      var tries = 0;
      await pumpDetail(t, series(threeIssues), load: () {
        tries++;
        return Stream.error(
            const FormatException('SqliteException(11): malformed'));
      }, extra: [
        mirrorLibraryProvider.overrideWith((ref) => Stream.value([
              if (!gone)
                MirrorSeries(
                    series: Series.fromJson(
                        {'id': 's1', 'name': 'Saga', 'cover_url': ''})),
            ])),
      ]);
      expect(
          find.text(gone
              ? "This series isn't in your library any more"
              : "Couldn't open this series"),
          findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      final before = tries;
      await t.tap(find.text('Try Again'));
      await t.pump();
      expect(tries, before + 1);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('a name opens every series by them, with nothing else filtered',
      (t) async {
    final c = await pumpDetail(t, series(threeIssues));
    final filters = c.read(libraryFilterProvider.notifier);
    for (final (name, by) in [
      ('DC', (LibraryFilter f) => f.publisher),
      ('Tom King', (LibraryFilter f) => f.writer),
      ('Fiona Staples', (LibraryFilter f) => f.penciller),
    ]) {
      filters
        ..setStatus('unread')
        ..setQuery('zzz')
        ..setGenre('War')
        ..setSort('year');
      c.read(desktopSeriesProvider.notifier).open('s1');
      await t.tap(find.text(name));
      await t.pump();
      final f = c.read(libraryFilterProvider);
      expect(by(f), name);
      expect((f.activeFilterCount, f.status, f.query, f.sort),
          (1, 'all', '', 'year'));
      expect(c.read(navigationProvider), NavDestination.library);
      expect(c.read(desktopSeriesProvider), isNull);
    }
  });

  group('Rescan', () {
    Future<_Rescans> rescan(WidgetTester t, _Rescans api) async {
      await pumpDetail(t, series(threeIssues), extra: [
        apiClientProvider.overrideWithValue(api),
        syncEngineProvider.overrideWithValue(null),
      ]);
      await t.tap(find.byIcon(Icons.more_horiz_rounded));
      await t.pumpAndSettle();
      await t.tap(find.text('Rescan'));
      await t.pumpAndSettle();
      return api;
    }

    testWidgets('waits for the scan, then says what it found', (t) async {
      final api = await rescan(
          t,
          _Rescans([
            const SeriesScan(seriesId: 's1', running: true),
            const SeriesScan(seriesId: 's1', newIssues: 3),
          ]));
      expect(api.asked, ['s1']);
      expect(find.text('Scanning Saga…'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('Scanning Saga…'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('Scanning Saga…'), findsNothing);
      expect(find.text('3 new issues in Saga.'), findsOneWidget);
    });

    testWidgets('says so while another scan runs', (t) async {
      await rescan(t, _Rescans([null])..refuses = ApiException(409, 'x'));
      expect(find.textContaining('LCS is scanning already'), findsOneWidget);
    });

    testWidgets('says why the server refuses', (t) async {
      await rescan(
          t,
          _Rescans([null])
            ..refuses = ApiException(503, '{"error": "Its drive is away."}'));
      expect(find.text('Its drive is away.'), findsOneWidget);
    });

    test('in words', () {
      String line(SeriesScan s) => seriesScanLine(s, 'Saga');
      expect(line(const SeriesScan(seriesId: 's')), 'Nothing new in Saga.');
      expect(line(const SeriesScan(seriesId: 's', newIssues: 1)),
          '1 new issue in Saga.');
      expect(line(const SeriesScan(seriesId: 's', removedIssues: 2)),
          '2 issues left Saga.');
      expect(line(const SeriesScan(seriesId: 's', newIssues: 1, stillCopying: 1)),
          '1 new issue in Saga. 1 comic is still being copied, and comes in by itself.');
      expect(line(const SeriesScan(seriesId: 's', gone: true, removedIssues: 3)),
          "Saga isn't in the library any more.");
      expect(line(const SeriesScan(seriesId: 's', failed: true)),
          startsWith("Couldn't scan Saga."));
      final s = ScanStatus.fromJson({
        'series_scan': {'series_id': 'saga', 'running': false, 'new_issues': 2, 'still_copying': 1}
      }).seriesScan!;
      expect((s.seriesId, s.running, s.newIssues, s.stillCopying),
          ('saga', false, 2, 1));
      expect(ScanStatus.fromJson({}).seriesScan, isNull);
    });
  });

  testWidgets('several writers are several links, and ids are left off',
      (t) async {
    final c = await pumpDetail(
        t, series(threeIssues, writer: 'Mark Waid [40724], Tom King'));
    await t.tap(find.text('Mark Waid'));
    expect(c.read(libraryFilterProvider).writer, 'Mark Waid');
    expect(find.text('Tom King'), findsOneWidget);
  });

  testWidgets('the … button has the menu a right-click has', (t) async {
    await pumpDetail(t, series(threeIssues));
    await t.tap(find.byIcon(Icons.more_horiz_rounded));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Mark as Read'), findsOneWidget);
    expect(find.text('Mark as Unread'), findsOneWidget); // one is half read
    expect(find.text('New Collection…'), findsOneWidget);
    // Clear of the buttons that say the same.
    expect(find.text('Show in Finder'), findsNWidgets(2));
    expect(find.text('Find a Match…'), findsNWidgets(2));

    await t.tap(find.text('Find a Match…').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Close'), findsOneWidget); // the picker
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Read says which issue; Show in Finder opens the folder',
      (t) async {
    final mac = _Reveals();
    await pumpDetail(t, series(threeIssues),
        extra: [macServerClientProvider.overrideWithValue(mac)]);
    expect(find.text('Read #2'), findsOneWidget); // the one in progress
    expect(find.textContaining('Continue'), findsNothing);
    await t.tap(find.text('Show in Finder'));
    expect(mac.revealed, ['/lib/Saga']);
  });

  testWidgets('a server elsewhere has no Show in Finder', (t) async {
    await pumpDetail(t, series(threeIssues),
        source: const ServerSource(
            id: 'x', name: 'x', type: SourceType.custom,
            baseUrl: 'https://lcs.example', authType: AuthType.basic));
    expect(find.text('Show in Finder'), findsNothing);
  });

  testWidgets('issues stand on shelves with their status', (t) async {
    await pumpDetail(
        t, series([issue('1', status: 'completed'), ...threeIssues.skip(1)]));
    for (final s in ['#1', 'Read', '#2', 'Page 5 of 20', '#3', 'Unread']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.byType(IssuesTable), findsNothing);
  });

  testWidgets('right-clicking a cover marks that issue', (t) async {
    await pumpDetail(t, series(threeIssues));
    await t.tap(find.text('#3'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Mark as Read'), findsOneWidget);
    expect(find.text('Mark as Unread'), findsOneWidget);
  });

  testWidgets("a cover's menu by Control-click, by keyboard and by VoiceOver",
      (t) async {
    final semantics = t.ensureSemantics();
    await pumpDetail(t, series(threeIssues));
    Future<void> closeMenu() async {
      expect(find.text('Mark as Read'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Mark as Read'), findsNothing);
      expect(find.byType(ReaderScreen, skipOffstage: false), findsNothing);
    }

    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.tap(find.text('#3'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await closeMenu();

    Focus.of(t.element(find.text('#3'))).requestFocus();
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    await closeMenu();
    expect(Focus.of(t.element(find.text('#3'))).hasPrimaryFocus, isTrue);

    expect(find.semantics.byLabel('#3, Unread'), findsOne);
    t.semantics.tap(find.semantics.byLabel('Menu for #3'));
    await t.pumpAndSettle();
    await closeMenu();
    semantics.dispose();
  });

  testWidgets('Read on your iPad opens the scan code, and can be hidden',
      (t) async {
    await pumpDetail(t, series(threeIssues), mac: _NoMac.new);
    await t.ensureVisible(find.text('Read on your iPad or iPhone'));
    await t.tap(find.text('Read on your iPad or iPhone'));
    await t.pumpAndSettle();
    expect(find.text('Connect your iPad or iPhone'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Hide this line'));
    await t.pumpAndSettle();
    expect(find.text('Read on your iPad or iPhone'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('mac_ipad_line'), isFalse);
  });

  testWidgets('clicking a cover opens that issue', (t) async {
    await pumpDetail(t, series(threeIssues));
    await t.tap(find.text('#3'));
    await t.pump();
    expect(
        t
            .widget<ReaderScreen>(find.byType(ReaderScreen, skipOffstage: false))
            .comicId,
        'c3');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  testWidgets('Files stays chosen for the next series', (t) async {
    final c = await pumpDetail(t, series(threeIssues));
    await t.tap(find.byTooltip('Files'));
    await t.pump();
    expect(find.byType(IssuesTable), findsOneWidget);
    expect(c.read(seriesFilesProvider), isTrue);
  });

  testWidgets('Read opens the in-progress issue', (t) async {
    await pumpDetail(t, series(threeIssues));
    await t.tap(find.text('Read #2'));
    await t.pump();
    final route = t.widget<ReaderScreen>(
        find.byType(ReaderScreen, skipOffstage: false));
    expect((route.comicId, route.initialPage), ('c2', 4));
    // The real reader leaves timers behind; let them lapse.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  test('Read falls back to the first unread, then the first issue', () {
    expect(resumeIssueOf(series([issue('1', status: 'completed'), issue('2')]))!.id,
        'c2');
    expect(
        resumeIssueOf(series([
          issue('1', status: 'completed'),
          issue('2', status: 'completed')
        ]))!
            .id,
        'c1');
    expect(resumeIssueOf(series([])), isNull);
  });

  testWidgets('banner when unmatched', (t) async {
    await pumpDetail(t, series(threeIssues), review: ['s1']);
    expect(find.text(_unsure), findsOneWidget);
    await t.tap(find.text('Choose…'));
    await t.pump();
    expect(find.text('Close'), findsOneWidget); // the picker
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the button says whether there is a match to change', (t) async {
    await pumpDetail(t, series(threeIssues));
    expect(find.text('Find a Match…'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await pumpDetail(
        t,
        SeriesDetail.fromJson(
            {'id': 's1', 'name': 'Saga', 'enrichment_status': 'auto'}));
    expect(find.text('Change Match…'), findsOneWidget);
  });

  testWidgets('no banner while matching is off', (t) async {
    await pumpDetail(t, series(threeIssues), review: ['s1'], matchingData: null);
    expect(find.text(_unsure), findsNothing);
  });

  testWidgets('no banner when matched', (t) async {
    await pumpDetail(t, series(threeIssues), review: ['other']);
    expect(find.text(_unsure), findsNothing);
  });

  testWidgets('esc goes back', (t) async {
    var back = 0;
    await pumpDetail(t, series(threeIssues), onBack: () => back++);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(back, 1);
    await t.tap(find.text('Series'));
    expect(back, 2);
  });

  group('files tab', () {
    Future<void> openFiles(WidgetTester t, SeriesDetail d) async {
      await pumpDetail(t, d);
      await t.tap(find.byTooltip('Files'));
      await t.pump();
    }

    testWidgets('files tab shows path and files', (t) async {
      await openFiles(t, series(threeIssues));
      expect(find.text('/lib/Saga'), findsOneWidget);
      expect(find.text('Saga 001.cbz'), findsOneWidget);
    });

    testWidgets('copy puts the path on the clipboard', (t) async {
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await openFiles(t, series(threeIssues));
      await t.tap(find.text('Copy'));
      await t.pump();
      expect(copied, '/lib/Saga');
    });

    testWidgets('writeback badge only when status set', (t) async {
      await openFiles(t, series([
        issue('1', writeback: 'error'),
        issue('2'),
      ]));
      expect(find.byIcon(Icons.sync_problem), findsOneWidget);
    });

    testWidgets('empty path explains', (t) async {
      await openFiles(t, series(threeIssues, folder: ''));
      expect(find.text("This source doesn't share file locations."), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
      expect(find.text('Saga 001.cbz'), findsOneWidget);
    });
  });

  test('the years drop missing parts', () {
    expect(seriesYears(series([issue('1', date: '2016-01-01')])), '2016');
  });

  test("a year of 0 means the server doesn't know it", () {
    final d = SeriesDetail.fromJson(
        {'id': 's1', 'name': 'Saga', 'publisher': 'Test Press', 'year': 0, 'start_year': 0});
    expect(seriesYears(d), '');
  });
}
