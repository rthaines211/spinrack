import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/layout_breakpoint.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/facet_value.dart';
import 'package:comic_reader_app/models/reading_queue.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/facet_provider.dart';
import 'package:comic_reader_app/providers/grid_density_provider.dart';
import 'package:comic_reader_app/providers/library_mode_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/widgets/library_index_rail.dart';
import 'package:comic_reader_app/widgets/library_search_bar.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/look_library.dart';
import 'package:comic_reader_app/widgets/look_series.dart';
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

class _Queues extends Fake implements QueueActions {
  final added = <String>[];
  @override
  Future<void> addSeries(ReadingQueue q, String seriesId) async =>
      added.add('${q.id}:$seriesId');
}

Series _s(int i, {int issues = 6, int read = 0, bool started = false}) =>
    Series(
      id: 's$i',
      name: 'Series ${i.toString().padLeft(4, '0')} with a longer name',
      folderPath: '',
      issueCount: issues,
      readCount: read,
      started: started,
      coverUrl: '',
      createdAt: DateTime(2024),
      updatedAt: DateTime(2024),
    );

late ProviderContainer _c;
LibraryFilterNotifier get _filter => _c.read(libraryFilterProvider.notifier);

Future<void> _pump(
  WidgetTester t, {
  List<Series>? series,
  Size size = const Size(600, 1000),
  double text = 1,
  bool online = true,
  Scheme scheme = Scheme.whitePaper,
  Map<String, int> onDevice = const {},
  QueueActions? queues,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(() => _Net(online)),
      isCustomSourceProvider.overrideWithValue(false),
      onDeviceProvider
          .overrideWithValue((comicIds: <String>{}, perSeries: onDevice)),
      libraryProvider.overrideWith(
          (ref) => Stream.value(series ?? [for (var i = 0; i < 40; i++) _s(i)])),
      openFacetProvider.overrideWith((ref, f) async => [
            FacetValue(value: 'Harvey $f', count: 12),
            FacetValue(value: 'Avon $f', count: 3),
          ]),
      queuesProvider.overrideWith((ref) => Stream.value([
            ReadingQueue(
                id: 'q',
                name: 'October',
                createdAt: DateTime(2024),
                updatedAt: DateTime(2024)),
          ])),
      queueActionsProvider.overrideWithValue(queues ?? _Queues()),
      seriesDetailProvider.overrideWith((ref, id) => Stream.value(
          SeriesDetail(
              id: id,
              name: 'Opened $id',
              folderPath: '',
              issueCount: 1,
              readCount: 0,
              coverUrl: '',
              issues: const [
                SeriesIssue(
                    id: 'i', name: 'i.cbz', coverUrl: '', status: 'unread')
              ]))),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(scheme),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: const LibraryScreen(),
    ),
  ));
  _c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _tap(WidgetTester t, String label) async {
  await t.tap(find.bySemanticsLabel(label).first);
  await _settle(t);
}

void main() {
  setUp(() => newLook = true);
  tearDown(() => newLook = false);

  testWidgets('shows covers with how far you are, not the old header',
      (t) async {
    await _pump(t, series: [
      _s(1, read: 6),
      _s(2, read: 2),
      _s(3, started: true),
      _s(4),
      _s(5, issues: 1),
    ]);
    expect(find.byType(LookLibraryHeader), findsOneWidget);
    expect(find.byType(LibrarySearchBar), findsNothing);
    expect(find.byType(LookSeriesTile), findsNWidgets(5));
    for (final line in ['Read', '2 of 6 read', 'Reading', '6 issues', '1 issue']) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    // The bar shows only where a series is under way.
    expect(find.byType(LookProgressFoot), findsNWidgets(2));
  });

  testWidgets('covers carry the metadata, except the smallest', (t) async {
    Series known(int i, Map<String, dynamic> json) => Series.fromJson(
        {'id': 's$i', 'name': 'Series $i', 'issue_count': 3, ...json});
    await _pump(t, size: const Size(600, 1300), series: [
      known(1, {
        'publisher': 'Lantern Press',
        'start_year': 2024,
        'genres': ['Mystery', 'Sea'],
        'creators': [
          {'name': 'Ines Calder', 'role': 'writer'},
          {'name': 'Tomas Reyk', 'role': 'penciler, inker'},
          {'name': 'Ada Quill', 'role': 'letterer'},
        ],
      }),
      // Only what its files say.
      known(2, {'writer': 'Ines Calder [12]'}),
      known(3, const {}),
    ]);
    for (final line in [
      '2024, Lantern Press', 'Art by Tomas Reyk', 'Mystery, Sea', //
    ]) {
      expect(find.text(line), findsOneWidget);
    }
    expect(find.text('By Ines Calder'), findsNWidgets(2));
    expect(find.textContaining('Ada Quill'), findsNothing);
    // One height, whatever is known.
    expect({
      for (final e in find.byType(LookSeriesTile).evaluate()) e.size!.height
    }, hasLength(1));
    _c.read(gridDensityProvider.notifier).select(4);
    await _settle(t);
    expect(find.text('2024, Lantern Press'), findsNothing);
    // Grouped by publisher, the heading says who.
    _c.read(gridDensityProvider.notifier).select(3);
    _c.read(libraryModeProvider.notifier).select(LibraryMode.publisher);
    await _settle(t);
    expect(find.text('2024'), findsOneWidget);
  });

  testWidgets('Import is in the header with a server too', (t) async {
    await _pump(t);
    expect(find.byTooltip('Import comics'), findsOneWidget);
    await _pump(t, size: const Size(1194, 834));
    expect(find.text('Import'), findsOneWidget);
    // Beside an open series there is only room for the icon.
    await t.tap(find.byType(LookSeriesTile).first);
    await _settle(t);
    expect(find.text('Import'), findsNothing);
    expect(find.byTooltip('Import comics'), findsOneWidget);
  });

  testWidgets('the old look is untouched when look D is off', (t) async {
    newLook = false;
    await _pump(t);
    expect(find.byType(LookLibraryHeader), findsNothing);
    expect(find.byType(LibrarySearchBar), findsOneWidget);
  });

  testWidgets('covers in a row are the same height whatever their names',
      (t) async {
    await _pump(t, series: [
      _s(1),
      Series(
          id: 'x',
          name: 'X',
          folderPath: '',
          issueCount: 2,
          readCount: 0,
          coverUrl: '',
          createdAt: DateTime(2024),
          updatedAt: DateTime(2024)),
    ]);
    _c.read(libraryModeProvider.notifier).select(LibraryMode.flat);
    await _settle(t);
    final heights = {
      for (final e in find.byType(LookCover).evaluate()) e.size!.height
    };
    expect(heights, hasLength(1));
  });

  testWidgets('the views filter, on any source', (t) async {
    final semantics = t.ensureSemantics();
    await _pump(t);
    for (final (label, status) in [
      ('In progress', 'in_progress'),
      ('Unread', 'unread'),
      ('On ${LayoutBreakpoint.deviceNoun}', 'on_device'),
      ('All', 'all'),
    ]) {
      await _tap(t, label);
      expect(_c.read(libraryFilterProvider).status, status);
    }
    semantics.dispose();
  });

  testWidgets('search opens in the header, and Cancel clears it', (t) async {
    final semantics = t.ensureSemantics();
    await _pump(t);
    await _tap(t, 'Search');
    expect(find.text('Library'), findsNothing);
    await t.enterText(find.byType(TextField), 'moth');
    await t.pump(const Duration(milliseconds: 500));
    expect(_c.read(libraryFilterProvider).query, 'moth');
    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(_c.read(libraryFilterProvider).query, '');
    expect(find.text('Library'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a filter is picked in the sheet and taken off from its chip',
      (t) async {
    final semantics = t.ensureSemantics();
    await _pump(t);
    await _tap(t, 'Filter');
    await t.tap(find.text('Harvey publisher'));
    await _settle(t);
    expect(_c.read(libraryFilterProvider).publisher, 'Harvey publisher');
    await t.tap(find.text('Writer'));
    await _settle(t);
    await t.enterText(find.byType(TextField), 'avon');
    await _settle(t);
    expect(find.text('Harvey writer'), findsNothing);
    await t.tap(find.text('Avon writer'));
    await _settle(t);
    await _tap(t, 'Show 40 series');
    expect(find.byType(LookFilterSheet), findsNothing);
    expect(find.bySemanticsLabel('Filter, 2 on'), findsOneWidget);

    await _tap(t, 'Remove filter Harvey publisher');
    expect(_c.read(libraryFilterProvider).publisher, isNull);
    expect(_c.read(libraryFilterProvider).writer, 'Avon writer');
    await _tap(t, 'Clear');
    expect(_c.read(libraryFilterProvider).activeFilterCount, 0);
    semantics.dispose();
  });

  testWidgets('view and sort: another sort is a grid, A–Z sorts by name again',
      (t) async {
    final semantics = t.ensureSemantics();
    await _pump(t, size: const Size(600, 1300));
    await _tap(t, 'View and sort');
    await t.tap(find.text('Recently added'));
    await _settle(t);
    expect(_c.read(libraryFilterProvider).sort, 'recent');
    expect(find.text('Newest first'), findsOneWidget);
    final segments = find.byType(LookSegments<LibraryMode>);
    expect(t.widget<LookSegments<LibraryMode>>(segments).value,
        LibraryMode.flat);
    await t.tap(find.text('Recently added'));
    await _settle(t);
    expect(_c.read(libraryFilterProvider).order, 'asc');
    expect(find.text('Oldest first'), findsOneWidget);

    await t.tap(find.text('A–Z'));
    await _settle(t);
    expect(_c.read(libraryFilterProvider).sort, 'name');
    expect(_c.read(libraryFilterProvider).order, 'asc');

    await t.tap(find.text('Large'));
    await _settle(t);
    expect(_c.read(gridDensityProvider), 2);
    semantics.dispose();
  });

  testWidgets('a hold opens the menu, and a queue takes the series', (t) async {
    final queues = _Queues();
    await _pump(t, queues: queues);
    await t.longPress(find.byType(LookSeriesTile).first);
    await _settle(t);
    expect(find.byType(LookSeriesMenu), findsOneWidget);
    expect(find.text('Mark as unread'), findsNothing, reason: 'unread already');
    // Server-only rows stay off other sources.
    expect(find.text('Add to a collection'), findsNothing);
    await t.tap(find.text('Add to a queue'));
    await _settle(t);
    await t.tap(find.text('October'));
    await _settle(t);
    expect(queues.added, ['q:s0']);
  });

  testWidgets('offline, a series with nothing here is dimmed', (t) async {
    await _pump(t,
        online: false, series: [_s(1), _s(2)], onDevice: const {'s2': 3});
    expect(find.text('3 on ${LayoutBreakpoint.deviceNoun}'), findsOneWidget);
    _filter.setStatus('all');
    await _settle(t);
    final dim = find.byWidgetPredicate((w) => w is Opacity && w.opacity == .4);
    expect(find.descendant(of: find.byType(LookSeriesTile), matching: dim),
        findsOneWidget);
  });

  testWidgets('nothing matches: says so, and clears', (t) async {
    await _pump(t, series: const []);
    expect(find.text('No comics yet'), findsOneWidget);
    expect(find.byType(LibraryIndexRail), findsNothing);
    _filter
      ..setPublisher('Harvey')
      ..setQuery('zzz');
    await _settle(t);
    expect(find.text('Nothing matches'), findsOneWidget);
    await t.tap(find.text('Clear search and filters'));
    await _settle(t);
    expect(_c.read(libraryFilterProvider).activeFilterCount, 0);
    expect(_c.read(libraryFilterProvider).query, '');
  });

  testWidgets('iPad: a tap opens the series beside the grid', (t) async {
    await _pump(t, size: const Size(1194, 834));
    await t.tap(find.byType(LookSeriesTile).first);
    await _settle(t);
    expect(find.byType(LookSeriesPage), findsOneWidget);
    expect(find.text('Opened s0'), findsOneWidget);
    expect(find.byType(LookSeriesTile), findsWidgets);
    await t.tap(find.byIcon(Icons.close_rounded));
    await _settle(t);
    expect(find.byType(LookSeriesPage), findsNothing);
  });

  // Ahem's letters are square, far wider than the app's: what fits here fits.
  for (final (size, text) in const [
    (Size(600, 900), 1.0),
    (Size(600, 900), 3.1),
    (Size(844, 390), 1.0),
    (Size(1194, 834), 2.2),
    (Size(834, 1194), 1.0),
  ]) {
    testWidgets('fits $size at text size $text, and scrolls 1,200 series',
        (t) async {
      await _pump(t,
          size: size,
          text: text,
          scheme: Scheme.nightPage,
          series: [for (var i = 0; i < 1200; i++) _s(i, read: i % 7)]);
      expect(t.takeException(), isNull);
      // Lazy: only what's near the screen is built.
      expect(find.byType(LookSeriesTile).evaluate().length, lessThan(120));
      final list = find.byType(CustomScrollView).first;
      for (var i = 0; i < 4; i++) {
        await t.fling(list, const Offset(0, -900), 6000);
        await _settle(t);
      }
      expect(t.takeException(), isNull);
      expect(find.byType(LookSeriesTile), findsWidgets);
    });
  }

  test('a row is a whole cover and the words under it', () {
    const grid = LookGridDelegate(
        columns: 3, gap: 12, rowGap: 14, words: 50);
    const tile = (324.0 - 24) / 3;
    expect(grid.rowExtent(324), tile * lookCoverShape + 50 + 14);
    const fitted = LookGridDelegate(minWidth: 78, gap: 12, words: 40);
    expect(fitted.columnsFor(353), 4);
    expect(fitted.columnsFor(60), 1);
  });
}
