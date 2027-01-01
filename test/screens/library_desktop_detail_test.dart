import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/mac_history_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/desktop_series_detail.dart';
import 'package:comic_reader_app/widgets/mac_filter_panel.dart';
import 'package:comic_reader_app/widgets/series_detail_panel.dart';
import 'package:comic_reader_app/widgets/series_grid_tile.dart';
import 'package:comic_reader_app/widgets/series_shelves.dart';
import 'package:comic_reader_app/widgets/views_pill_row.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../widgets/desktop_series_detail_test.dart' as d;
import 'mac_first_run_fakes.dart';

class _Connectivity extends ConnectivityNotifier {
  _Connectivity(this.online);
  final bool online;
  @override
  bool build() => online;
}

class _Mac extends MacServerNotifier {
  _Mac(this.serverState);
  final String serverState;
  @override
  MacServerStatus? build() => MacServerStatus.fromMap({
        'state': serverState,
        // What it waits for.
        if (serverState == 'offline')
          'folders': [
            {'path': '/Volumes/NAS', 'online': false},
            {'path': '/Users/me/Comics', 'online': true},
          ],
      });

  void now(String is0, {String? problem}) =>
      state = MacServerStatus.fromMap({'state': is0, 'problem': ?problem});
}

class _Adds extends FakeMacServer {
  _Adds() : super(macStatus());
  int folderAsks = 0;
  @override
  Future<MacServerStatus?> addFolder() async {
    folderAsks++;
    return null;
  }
}

class _Starts extends MacServer {
  final VoidCallback onStart;
  _Starts(this.onStart);
  @override
  Future<void> start() async => onStart();
}

class _FakeApi extends ApiClient {
  _FakeApi([this.scan = const ScanStatus()])
      : super(baseUrl: 'http://t', deviceId: 'd');
  final ScanStatus scan;
  @override
  Future<ScanStatus> getScanStatus() async => scan;
  @override
  Future<List<SmartFilter>> fetchSmartFilters() async => const [];
  @override
  Future<List<Series>> fetchSmartFilterSeries(int id) async => [
        for (final name in ['Akira', 'Bone', 'Saga'])
          Series.fromJson({'id': name, 'name': name, 'cover_url': ''}),
      ];
}

const _bars = {
  'stopped': 'The server is stopped.',
  'offline': '/Volumes/NAS is offline. Connect its drive or network share to '
      'read these comics.',
};

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<void> pumpLibrary(WidgetTester t,
      {String state = 'running',
      bool online = true,
      int count = 1,
      Size size = const Size(1280, 800),
      List<MirrorSeries> mirror = const [],
      List<Series>? library,
      MacServer? client,
      ScanStatus scan = const ScanStatus(),
      List<Object> extra = const []}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final overrides = await d.detailOverrides(d.series(d.threeIssues), extra: [
      connectivityProvider.overrideWith(() => _Connectivity(online)),
      isCustomSourceProvider.overrideWithValue(true),
      apiClientProvider.overrideWithValue(_FakeApi(scan)),
      macServerProvider.overrideWith(() => _Mac(state)),
      macServerClientProvider.overrideWith((ref) => client ?? _Starts(
          () => (ref.read(macServerProvider.notifier) as _Mac).now('running'))),
      syncEngineProvider.overrideWithValue(null),
      mirrorLibraryProvider.overrideWith((ref) => Stream.value(mirror)),
      if (library != null) allSeriesProvider.overrideWithValue(library),
      libraryProvider.overrideWith((ref) => Stream.value(library ?? [
            Series.fromJson({'id': 's1', 'name': 'Saga', 'cover_url': ''}),
            for (var i = 2; i <= count; i++)
              Series.fromJson({'id': 's$i', 'name': 'Series $i', 'cover_url': ''}),
          ].take(count).toList())),
      ...extra,
    ]);
    await t.pumpWidget(ProviderScope(
      overrides: overrides.cast(),
      child: const MaterialApp(home: LibraryScreen()),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  for (final state in ['stopped', 'offline']) {
    testWidgets('$state: series still list, under a banner to Server', (t) async {
      await pumpLibrary(t, state: state);
      expect(find.byType(SeriesOnShelf), findsOneWidget);
      expect(find.text(_bars[state]!), findsOneWidget);
      final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
      c.read(navigationProvider.notifier).go(NavDestination.library);
      if (state == 'stopped') {
        // One click starts it, and the bar goes with it.
        await t.tap(find.text('Start Server'));
        await t.pump();
        expect(find.text(_bars[state]!), findsNothing);
      } else {
        await t.tap(find.text('Server'));
        expect(c.read(navigationProvider), NavDestination.server);
      }
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final state in ['stopped', 'offline']) {
    testWidgets('$state: the one banner stays with a series open', (t) async {
      await pumpLibrary(t, state: state);
      await t.tap(find.byType(SeriesOnShelf));
      await t.pump();
      await t.pump();
      expect(find.byType(DesktopSeriesDetail), findsOneWidget);
      expect(find.text(_bars[state]!).hitTestable(), findsOneWidget);
      expect(find.text(_bars[state]!, skipOffstage: false),
          findsOneWidget);
      final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
      c.read(navigationProvider.notifier).go(NavDestination.library);
      if (state == 'stopped') {
        // One click starts it, and the bar goes with it.
        await t.tap(find.text('Start Server'));
        await t.pump();
        expect(find.text(_bars[state]!), findsNothing);
      } else {
        await t.tap(find.text('Server'));
        expect(c.read(navigationProvider), NavDestination.server);
      }
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final mac in [true, false]) {
    testWidgets('${mac ? 'Mac: no' : 'iPad: an'} "On iPad" view, offline too',
        (t) async {
      isMac = mac;
      await pumpLibrary(t, state: 'stopped', online: false);
      // The Mac's views are in its sidebar.
      expect(find.byType(ViewsPillRow), mac ? findsNothing : findsOneWidget);
      expect(find.byIcon(Icons.download_done_rounded),
          mac ? findsNothing : findsOneWidget);
      final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
      expect(c.read(libraryFilterProvider).status, mac ? 'all' : 'on_device');
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('desktop tap opens full detail, not split', (t) async {
    await pumpLibrary(t);
    expect(find.text('The server is stopped.'), findsNothing);
    await t.tap(find.byType(SeriesOnShelf));
    await t.pump();
    await t.pump();
    expect(find.byType(DesktopSeriesDetail), findsOneWidget);
    expect(find.byType(SeriesDetailPanel), findsNothing);
    // The grid stays mounted (offstage) so Back keeps its scroll position.
    expect(find.byType(SeriesOnShelf, skipOffstage: false), findsOneWidget);

    await t.tap(find.text('Series').first); // the back link
    await t.pump();
    expect(find.byType(DesktopSeriesDetail), findsNothing);
    expect(find.byType(SeriesOnShelf), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('shelves: covers fill each one, and the last is left-aligned',
      (t) async {
    await pumpLibrary(t, count: 12, size: const Size(960, 800));
    final tops = [
      for (final e in find.byType(SeriesOnShelf).evaluate())
        t.getTopLeft(find.byWidget(e.widget)),
    ];
    // 960 without the sidebar: 6 to a shelf.
    expect(tops.where((o) => o.dy == tops.first.dy), hasLength(6));
    expect(tops[6].dx, tops.first.dx);
    expect(find.text('Series 7'), findsOneWidget);
    expect(find.byType(SeriesGridTile), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the header names the view the sidebar chose', (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    expect(find.text('Series'), findsOneWidget);
    c.read(libraryFilterProvider.notifier).setStatus('in_progress');
    await t.pump();
    expect(find.text('In Progress'), findsOneWidget);
    c.read(libraryFilterProvider.notifier).setStatus('unread');
    await t.pump();
    expect(find.text('Unread'), findsOneWidget);
    c.read(activeCollectionProvider.notifier).select(99); // since deleted
    await t.pump();
    expect(find.text('Collection'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('search and sort work in a smart list, and the count follows',
      (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    c.read(librarySmartFilterProvider.notifier).select(1);
    await t.pump();
    await t.pump();
    Iterable<String> shown() =>
        t.widgetList<SeriesOnShelf>(find.byType(SeriesOnShelf)).map((s) => s.series.name);
    expect(shown(), ['Akira', 'Bone', 'Saga']);
    expect(find.text('3'), findsOneWidget);
    c.read(libraryFilterProvider.notifier).setOrder('desc');
    await t.pump();
    expect(shown(), ['Saga', 'Bone', 'Akira']);
    await t.enterText(find.byType(TextField), 'bo');
    await t.pump();
    expect(shown(), ['Bone']);
    expect(find.text('1'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'zzz');
    await t.pump();
    expect(find.text('Nothing matches'),
        findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('sorting: a new one takes its own order, then turns around',
      (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    Future<void> pick(String shown, String option) async {
      await t.tap(find.text(shown));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.text(option).last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    await pick('Name', 'Recently Added');
    expect((c.read(libraryFilterProvider).sort, c.read(libraryFilterProvider).order),
        ('recent', 'desc'));
    await pick('Recently Added', 'Ascending');
    expect((c.read(libraryFilterProvider).sort, c.read(libraryFilterProvider).order),
        ('recent', 'asc'));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('search filters; Esc clears it', (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    await t.enterText(find.byType(TextField), 'sag');
    expect(c.read(libraryFilterProvider).query, 'sag');
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(c.read(libraryFilterProvider).query, '');
    expect(find.byTooltip('Clear search'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a filter shows as a chip that drops it, and Series drops all',
      (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    final filters = c.read(libraryFilterProvider.notifier);
    expect(find.byType(SeriesFilterChips), findsOneWidget);
    filters
      ..setWriter('Tom King')
      ..setYearRange(1990, null);
    await t.pump();
    expect(find.text('Years: from 1990'), findsOneWidget);
    await t.tap(find.text('Writer: Tom King'));
    await t.pump();
    expect(c.read(libraryFilterProvider).writer, isNull);
    expect(c.read(libraryFilterProvider).yearMin, 1990);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the search box follows a search changed elsewhere', (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    await t.enterText(find.byType(TextField), 'saga');
    await t.pump();
    c.read(libraryFilterProvider.notifier).setQuery('');
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Filter… opens a card on the page, not a phone sheet', (t) async {
    await pumpLibrary(t);
    await t.tap(find.text('Filter…'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(BottomSheet), findsNothing);
    expect(
        find.descendant(
            of: find.byType(Dialog), matching: find.byType(MacFilterPanel)),
        findsOneWidget);
    expect(find.text('Publisher'), findsOneWidget);
    await t.tap(find.text('Done'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(MacFilterPanel), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Filter… lists every name, and takes more than one',
      (t) async {
    final writers = [
      for (var i = 0; i < 2000; i++)
        MirrorSeries(
            series: Series.fromJson({
              'id': 'w$i',
              'name': 'Series $i',
              'cover_url': '',
              'writer': 'Writer ${'$i'.padLeft(4, '0')}',
            })),
    ];
    await pumpLibrary(t, mirror: writers);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    await t.tap(find.text('Filter…'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Writer'));
    await t.pump();
    await t.pump();
    final list = find.descendant(
        of: find.byType(MacFilterPanel), matching: find.byType(CustomScrollView));
    expect(find.text('Writer 0000'), findsOneWidget);
    // Only the rows in sight are built.
    expect(find.textContaining('Writer 0').evaluate().length, lessThan(60));
    final position = t.state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first)
        .position;
    Future<void> toEnd() async {
      for (var i = 0; i < 5; i++) {
        position.jumpTo(position.maxScrollExtent);
        await t.pump();
      }
    }

    await toEnd();
    expect(find.text('Writer 1999'), findsOneWidget);
    await t.tap(find.text('Writer 1999'));
    await t.pump();
    await t.pump();
    expect(c.read(libraryFilterProvider).writer, 'Writer 1999');
    // Still there, with the rest to add to it.
    expect(find.text('Writer 1998'), findsOneWidget);
    await t.tap(find.text('Writer 1998'));
    await t.pump();
    expect(c.read(libraryFilterProvider).writers, ['Writer 1999', 'Writer 1998']);
    // The heading stays in reach; another kind closes this one.
    await toEnd();
    expect(find.text('Writer').hitTestable(), findsOneWidget);
    await t.tap(find.text('Genre'));
    await t.pump();
    expect(find.text('Writer 1997'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('nothing matches: the page says why, and one click clears it',
      (t) async {
    await pumpLibrary(t,
        count: 0, extra: [macNoFoldersProvider.overrideWithValue(false)]);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    c.read(libraryFilterProvider.notifier)
      ..setSort('recent')
      ..setQuery('sag')
      ..setPublisher('DC')
      ..setYearRange(1990, 1990);
    await t.pump();
    expect(
        find.textContaining('your search for “sag” and the filters '
            'Publisher: DC, Year: 1990.'),
        findsOneWidget);
    await t.tap(find.text('Clear Search and Filters'));
    await t.pump();
    final f = c.read(libraryFilterProvider);
    expect((f.narrows, f.sort), (false, 'recent'));
    // Sorted, not filtered: the library itself is empty.
    expect(find.text('No comics found'), findsOneWidget);

    c.read(libraryFilterProvider.notifier).setQuery('x');
    await t.pump();
    expect(find.text('Clear Search'), findsOneWidget);
    c.read(libraryFilterProvider.notifier)
      ..setQuery('')
      ..setWriter('Tom King');
    await t.pump();
    expect(find.text('Clear Filter'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    // The search's look into the mirror closes a tick later.
    await t.pump(const Duration(milliseconds: 1));
  });

  testWidgets('an empty view says so, and goes to all series', (t) async {
    await pumpLibrary(t,
        count: 0, extra: [macNoFoldersProvider.overrideWithValue(false)]);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    c.read(libraryFilterProvider.notifier).setStatus('in_progress');
    await t.pump();
    expect(find.text('Nothing in progress'), findsOneWidget);
    await t.tap(find.text('Show All Series'));
    await t.pump();
    expect(c.read(libraryFilterProvider).status, 'all');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a search that empties a smart list can be cleared there',
      (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    c.read(librarySmartFilterProvider.notifier).select(4);
    c.read(libraryFilterProvider.notifier).setQuery('zzz');
    await t.pump();
    await t.pump();
    await t.tap(find.text('Clear Search'));
    await t.pump();
    await t.pump();
    expect(find.byType(SeriesEmpty), findsNothing);
    expect(find.text('Akira'), findsOneWidget);
    expect(c.read(librarySmartFilterProvider), 'smart:4');
    await t.pumpWidget(const SizedBox());
    // The search's look into the mirror closes a tick later.
    await t.pump(const Duration(milliseconds: 1));
  });

  testWidgets('no folders yet: Add Folder… opens the folder chooser',
      (t) async {
    final mac = _Adds();
    await pumpLibrary(t, count: 0, client: mac, extra: [
      macNoFoldersProvider.overrideWithValue(true),
      macHasKeyProvider.overrideWith((ref) => true),
    ]);
    // Not even a search left from before hides the button.
    ProviderScope.containerOf(t.element(find.byType(LibraryScreen)))
        .read(libraryFilterProvider.notifier)
        .setQuery('sag');
    await t.pump();
    await t.tap(find.text('Add Folder…'));
    expect(mac.folderAsks, 1);
    // The search above starts to read the issues' words.
    await t.pump(const Duration(milliseconds: 1));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('without a ComicVine key a card says what one is for, until closed',
      (t) async {
    const card = 'No writers, dates or summaries?';
    Future<void> pump({required bool key, String? writer}) => pumpLibrary(t,
        mirror: [
          MirrorSeries(
            series: Series.fromJson({
              'id': 's1', 'name': 'Saga', 'cover_url': '', 'writer': writer,
            }),
          ),
        ],
        extra: [macHasKeyProvider.overrideWith((ref) => key)]);

    await pump(key: true);
    expect(find.textContaining(card), findsNothing);
    await t.pumpWidget(const SizedBox());
    await pump(key: false, writer: 'Brian K. Vaughan'); // the files say it all
    expect(find.textContaining(card), findsNothing);
    await t.pumpWidget(const SizedBox());

    await pump(key: false);
    expect(find.textContaining(card), findsOneWidget);
    await t.tap(find.text('Add a Key…'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Open ComicVine'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.byTooltip('Hide this'));
    await t.pump();
    expect(find.textContaining(card), findsNothing);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    expect(c.read(sharedPrefsProvider).getBool('mac_key_card'), isFalse);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('leaving a series puts focus back on its cover', (t) async {
    await pumpLibrary(t, count: 3);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    final sidebar = FocusNode(debugLabel: 'sidebar row');
    final attachment = sidebar.attach(t.element(find.byType(LibraryScreen)));
    attachment.reparent();
    sidebar.requestFocus();
    await t.pump();
    Future<void> openAndLeave(String id) async {
      c.read(desktopSeriesProvider.notifier).open(id);
      await t.pump();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await t.pump();
      expect(c.read(desktopSeriesProvider), isNull);
    }

    await openAndLeave('s2');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'cover s2');
    // Not on a shelf: the shelves, not the sidebar.
    sidebar.requestFocus();
    await t.pump();
    await openAndLeave('gone');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'shelves');
    attachment.detach();
    sidebar.dispose();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the server could not start: the bar leads to why', (t) async {
    await pumpLibrary(t, state: 'stopped');
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    (c.read(macServerProvider.notifier) as _Mac).now('stopped', problem: 'port');
    await t.pump();
    expect(find.text('Start Server'), findsNothing);
    expect(find.text('Server'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the first scan shows how far it is, sorted any way', (t) async {
    await pumpLibrary(t,
        count: 0,
        scan: const ScanStatus(isScanning: true, scanned: 120, total: 583),
        extra: [macNoFoldersProvider.overrideWithValue(false)]);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    for (final sort in ['name', 'recent', 'year']) {
      c.read(libraryFilterProvider.notifier).setSort(sort);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('120 of 583 series'), findsWidgets, reason: sort);
      expect(find.textContaining('fits'), findsNothing);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a search that finds nothing in a view looks in all series',
      (t) async {
    await pumpLibrary(t,
        count: 0, extra: [macNoFoldersProvider.overrideWithValue(false)]);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    final filters = c.read(libraryFilterProvider.notifier);
    filters
      ..setStatus('unread')
      ..setQuery('batman');
    await t.pump();
    await t.tap(find.text('Search All Series'));
    await t.pump();
    expect(c.read(libraryFilterProvider).status, 'all');
    expect(c.read(libraryFilterProvider).query, 'batman');
    // In all of them already, there is nowhere else to look.
    expect(find.text('Search All Series'), findsNothing);
    expect(find.text('Clear Search'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 1)); // the mirror closes
  });

  testWidgets('VoiceOver hears how many were found, once typing stops',
      (t) async {
    final h = t.ensureSemantics();
    final heard = <String>[];
    t.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility,
            (m) async {
      if ((m as Map)['type'] == 'announce') {
        heard.add((m['data'] as Map)['message'] as String);
      }
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<dynamic>(
            SystemChannels.accessibility, null));
    await pumpLibrary(t, count: 14);
    for (final typed in ['s', 'se', 'ser']) {
      await t.enterText(find.byType(TextField), typed);
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(heard, isEmpty);
    await t.pump(const Duration(seconds: 1));
    expect(heard, ['14 series']);
    await t.pumpWidget(const SizedBox());
    h.dispose();
  });

  testWidgets('a series added lately has a New label, not a whole new library',
      (t) async {
    final now = DateTime.now();
    Series added(String id, Duration ago, {int read = 0}) => Series.fromJson({
          'id': id,
          'name': id,
          'cover_url': '',
          'issue_count': 3,
          'read_count': read,
          'created_at': now.subtract(ago).toUtc().toIso8601String(),
        });
    final all = [
      added('First', const Duration(days: 40)),
      added('Fresh', const Duration(days: 13)),
      added('Older', const Duration(days: 15)),
      added('Begun', const Duration(days: 2), read: 1),
    ];
    await pumpLibrary(t, library: all);
    expect(find.text('New'), findsOneWidget);
    expect(find.bySemanticsLabel('Fresh, new, 3 issues'), findsOneWidget);
    await t.pumpWidget(const SizedBox());

    // The first scan, two days ago: nothing stands out.
    final same = [
      for (var i = 0; i < 4; i++) added('S$i', Duration(days: 2, minutes: i)),
    ];
    await pumpLibrary(t, library: same);
    expect(find.text('New'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the hidden grid takes no focus; ⌘F closes the series first',
      (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    final search = c.read(librarySearchFocusProvider);
    c.read(desktopSeriesProvider.notifier).open('s1');
    await t.pump();
    await t.pump();
    expect(find.byType(DesktopSeriesDetail), findsOneWidget);
    search.requestFocus();
    await t.pump();
    expect(search.hasFocus, isFalse);
    // What ⌘F does (MacMenus: go(Series) closes it, focus after the frame).
    c.read(desktopSeriesProvider.notifier).close();
    await t.pump();
    search.requestFocus();
    await t.pump();
    expect(find.byType(DesktopSeriesDetail), findsNothing);
    expect(search.hasFocus, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Return opens the focused series, a right-click its menu',
      (t) async {
    await pumpLibrary(t);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    await t.tap(find.byType(SeriesOnShelf), buttons: kSecondaryButton);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Mark as Read'), findsOneWidget);
    expect(find.text('Mark as Unread'), findsNothing); // nothing read yet
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(c.read(desktopSeriesProvider), isNull);
    // Something outside the grid had focus before, as a sidebar row does.
    final outside = FocusNode(debugLabel: 'sidebar row');
    final attachment = outside.attach(t.element(find.byType(LibraryScreen)));
    attachment.reparent();
    outside.requestFocus();
    await t.pump();
    Focus.of(t.element(find.descendant(
            of: find.byType(SeriesOnShelf), matching: find.byType(GestureDetector))
        .first)).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(c.read(desktopSeriesProvider), 's1');
    // The hidden grid lets go of focus, so Esc reaches the series page.
    await t.pump();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(c.read(desktopSeriesProvider), isNull);
    attachment.detach();
    outside.dispose();
    await t.pumpWidget(const SizedBox());
  });

  test('a series label says how far along it is', () {
    Series s(int issues, int read) => Series.fromJson({
          'id': 'x', 'name': 'x', 'cover_url': '',
          'issue_count': issues, 'read_count': read,
        });
    expect(seriesShelfLine(s(1, 0)), '1 issue');
    expect(seriesShelfLine(s(15, 0)), '15 issues');
    expect(seriesShelfLine(s(14, 5)), '5 of 14 read');
    expect(seriesShelfLine(s(6, 6)), 'Read');
  });

  group('each view starts at its top', () {
    double offset(WidgetTester t) => t
        .state<ScrollableState>(find
            .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable))
            .first)
        .position
        .pixels;

    late WidgetRef ref;
    Future<ProviderContainer> pump(WidgetTester t) async {
      await pumpLibrary(t, count: 80, extra: [
        smartFilterListProvider.overrideWith((ref) async => const []),
      ]);
      final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
      c.listen(macHistoryProvider, (_, _) {}); // the sidebar's arrows
      ref = t.element(find.byType(LibraryScreen)) as WidgetRef;
      showSeries(ref);
      await t.pump();
      await t.pump();
      await t.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await t.pumpAndSettle();
      expect(offset(t), greaterThan(500));
      return c;
    }

    testWidgets('another view, then back and forward', (t) async {
      final c = await pump(t);
      final left = offset(t);
      showSeries(ref, status: 'unread');
      await t.pump();
      expect(offset(t), 0);
      await t.pump();
      expect(offset(t), 0);
      final history = c.read(macHistoryProvider.notifier);
      history.back();
      await t.pump();
      await t.pump();
      expect(offset(t), left);
      history.forward();
      await t.pump();
      await t.pump();
      expect(offset(t), 0);
      // Chosen in the sidebar it is a new visit, not the way back.
      history.back();
      await t.pump();
      await t.pump();
      showSeries(ref, collection: 3);
      await t.pump();
      await t.pump();
      showSeries(ref);
      await t.pump();
      await t.pump();
      expect(offset(t), 0);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('also on screen, when both views list the same series',
        (t) async {
      final c = await pump(t);
      // Where the covers are, not where the list says it is.
      expect(find.text('Saga').hitTestable(), findsNothing);
      showSeries(ref, status: 'unread');
      await t.pumpAndSettle();
      expect(find.text('Saga').hitTestable(), findsOneWidget);
      c.read(macHistoryProvider.notifier).back();
      await t.pumpAndSettle();
      expect(find.text('Saga').hitTestable(), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('leaving a series, or another page, keeps the place', (t) async {
      final c = await pump(t);
      final left = offset(t);
      c.read(desktopSeriesProvider.notifier).open('s1');
      await t.pump();
      await t.pump();
      c.read(desktopSeriesProvider.notifier).close();
      await t.pump();
      await t.pump();
      expect(offset(t), left);
      final nav = c.read(navigationProvider.notifier);
      nav.go(NavDestination.server);
      await t.pump();
      nav.go(NavDestination.library);
      await t.pump();
      await t.pump();
      expect(offset(t), left);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('by keyboard: the arrows move between covers, down the shelves',
      (t) async {
    await pumpLibrary(t, count: 80);
    final c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    Focus.of(t.element(find.text('Saga'))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(Focus.of(t.element(find.text('Series 2'))).hasPrimaryFocus, isTrue);
    for (var i = 0; i < 6; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    final opened = int.parse(c.read(desktopSeriesProvider)!.substring(1));
    expect(opened, greaterThan(20));
    await t.pumpWidget(const SizedBox());
  });
}
