// The Mac's shelves: several series at once, typing to jump, a smart list from
// the filters, and what it says when something fails.
import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/reading_queue.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/queue_provider.dart';
import 'package:comic_reader_app/providers/series_selection.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/mac_filter_panel.dart';
import 'package:comic_reader_app/widgets/mac_menus.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../widgets/desktop_series_detail_test.dart' as d;
import 'mac_first_run_fakes.dart';

class _Net extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class _Mac extends MacServerNotifier {
  _Mac(this.first);
  final String first;
  @override
  MacServerStatus? build() => macStatus(state: first);
  void become(String s) => state = macStatus(state: s);
}

class _Starts extends FakeMacServer {
  _Starts(this.onStart) : super(macStatus());
  final VoidCallback onStart;
  @override
  Future<MacServerStatus> start() async {
    onStart();
    return current;
  }
}

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  bool off = false;
  @override
  Future<List<SmartFilter>> fetchSmartFilters() async => const [];
  @override
  Future<List<Series>> fetchSmartFilterSeries(int id) async =>
      off ? throw Exception('SocketException 61') : [_series('Akira')];
}

class _Collections extends CollectionsNotifier {
  _Collections(this.lists);
  final List<Collection> lists;
  final calls = <String>[];
  bool fail = false;

  void _did(String what) {
    if (fail) throw Exception('off');
    calls.add(what);
  }

  @override
  Future<List<Collection>> build() async => lists;
  @override
  Future<int> create(
      {required String name,
      String icon = '',
      String color = '',
      List<String> seriesIds = const []}) async {
    _did('new $name ${seriesIds.join(',')}');
    return 70;
  }

  @override
  Future<void> addAll(int collectionId, List<String> seriesIds) async =>
      _did('add $collectionId ${seriesIds.join(',')}');
  @override
  Future<void> removeAll(int collectionId, List<String> seriesIds) async =>
      _did('remove $collectionId ${seriesIds.join(',')}');
  @override
  Future<Map<String, dynamic>?> delete(int id) async {
    _did('delete $id');
    return null;
  }
}

class _Queues extends QueueActions {
  _Queues(MirrorDatabase db) : super(db: db, outbox: null, syncEngine: null);
  final calls = <String>[];
  @override
  Future<ReadingQueue> create(String name,
      {List<String> seriesIds = const []}) async {
    calls.add('new $name ${seriesIds.join(',')}');
    return ReadingQueue(
        id: 'new',
        name: name,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026));
  }

  @override
  Future<void> delete(ReadingQueue q) async => calls.add('delete ${q.id}');
  @override
  Future<void> addAll(ReadingQueue q, List<String> ids) async =>
      calls.add('add ${q.id} ${ids.join(',')}');
  @override
  Future<void> removeAll(ReadingQueue q, List<String> ids) async =>
      calls.add('remove ${q.id} ${ids.join(',')}');
  @override
  Future<void> reorder(ReadingQueue q, List<String> ids) async =>
      calls.add('order ${q.id} ${ids.join(',')}');
}

class _Lists extends SmartFilterNotifier {
  final saved = <SmartFilter>[];
  @override
  Future<int> create(SmartFilter filter) async {
    saved.add(filter);
    return 44;
  }
}

Series _series(String name) =>
    Series.fromJson({'id': name, 'name': name, 'cover_url': '', 'issue_count': 3});

Collection _collection(int id, String name, [List<String> ids = const []]) =>
    Collection(
        id: id,
        name: name,
        seriesIds: ids,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026));

const _names = [
  'Akira', 'Bacchus', 'Batman', 'Bone', 'The Boys', 'Chew', 'Descender', //
  'Étoile', 'Fables', 'Hellboy', 'Invincible', 'Nana', 'Saga', 'Y',
];

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  late _Collections collections;
  late _Queues queues;
  late _Lists lists;
  late _Mac server;
  late _Api api;
  late ProviderContainer c;

  Future<void> pump(WidgetTester t,
      {List<String> names = _names,
      List<Collection> inCollections = const [],
      List<ReadingQueue> inQueues = const [],
      String state = 'running',
      Map<String, int> years = const {},
      bool off = false}) async {
    t.view.physicalSize = const Size(1000, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    collections = _Collections(inCollections);
    lists = _Lists();
    server = _Mac(state);
    api = _Api()..off = off;
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    queues = _Queues(db);
    final overrides = await d.detailOverrides(d.series(d.threeIssues),
        lists: false,
        extra: [
      connectivityProvider.overrideWith(_Net.new),
      isCustomSourceProvider.overrideWithValue(true),
      apiClientProvider.overrideWithValue(api),
      macServerProvider.overrideWith(() => server),
      macServerClientProvider
          .overrideWith((ref) => _Starts(() => server.become('running'))),
      syncEngineProvider.overrideWithValue(null),
      mirrorDbProvider.overrideWithValue(db),
      mirrorLibraryProvider.overrideWith((ref) => Stream.value([
            for (final n in names)
              MirrorSeries(
                  series: Series.fromJson({
                'id': n,
                'name': n,
                'cover_url': '',
                'publisher': n == 'Batman' ? 'DC' : 'Image',
                'year': years[n],
              })),
          ])),
      libraryProvider
          .overrideWith((ref) => Stream.value([for (final n in names) _series(n)])),
      queueActionsProvider.overrideWithValue(queues),
      smartFilterNotifierProvider.overrideWith(() => lists),
    ]);
    await t.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...overrides,
        collectionsProvider.overrideWith(() => collections),
        queuesProvider.overrideWith((ref) => Stream.value(inQueues)),
      ].cast(),
      child: MaterialApp(
        navigatorKey: navigatorKey,
        builder: (_, child) => MacMenus(useMenuBar: false, child: child!),
        home: const LibraryScreen(),
      ),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    c.listen(collectionsProvider, (_, _) {});
    c.read(navigationProvider.notifier).go(NavDestination.library);
    await t.pump();
    await t.pump();
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
  }

  Finder cover(String name) => find.byKey(ValueKey('series-$name'));

  Future<void> click(WidgetTester t, String name,
      [LogicalKeyboardKey? held]) async {
    if (held != null) await t.sendKeyDownEvent(held);
    await t.tap(cover(name));
    if (held != null) await t.sendKeyUpEvent(held);
    await t.pump();
    await t.pump();
  }

  Future<void> choose(WidgetTester t, String label) async {
    await t.tap(find.text(label).last);
    await settle(t);
  }

  Set<String> picked() => c.read(seriesSelectionProvider);
  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  const cmd = LogicalKeyboardKey.metaLeft, shift = LogicalKeyboardKey.shiftLeft;

  group('selecting', () {
    testWidgets('⌘-click, ⇧-click, ⌘A and Esc; a plain click still opens',
        (t) async {
      await pump(t);
      await click(t, 'Batman', cmd);
      expect(picked(), {'Batman'});
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.text('Filter…'), findsNothing);
      await click(t, 'Chew', shift);
      expect(picked(), {'Batman', 'Bone', 'The Boys', 'Chew'});
      // The range is stretched from where it started, not added to.
      await click(t, 'Akira', shift);
      expect(picked(), {'Akira', 'Bacchus', 'Batman'});
      await click(t, 'Akira', cmd);
      expect(picked(), {'Bacchus', 'Batman'});
      expect(c.read(desktopSeriesProvider), isNull);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(picked(), isEmpty);
      expect(find.text('Filter…'), findsOneWidget);

      Actions.maybeInvoke(FocusManager.instance.primaryFocus!.context!,
          const SelectAllTextIntent(SelectionChangedCause.keyboard));
      await t.pump();
      expect(picked(), _names.toSet());
      await t.tap(find.text('Deselect'));
      await t.pump();
      expect(picked(), isEmpty);

      await click(t, 'Batman');
      expect(c.read(desktopSeriesProvider), 'Batman');
      await close(t);
    });

    testWidgets('⇧ with the arrows, and a click beside the covers', (t) async {
      await pump(t);
      await click(t, 'Batman', cmd);
      await t.sendKeyDownEvent(shift);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(picked(), {'Batman', 'Bone', 'The Boys'});
      expect(focused(), 'cover The Boys');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pump();
      expect(picked(), {'Batman', 'Bone'});
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      await t.sendKeyUpEvent(shift);
      expect(picked().length, greaterThan(5));
      await t.tapAt(const Offset(500, 740));
      await t.pump();
      expect(picked(), isEmpty);
      expect(focused(), 'shelves');
      await close(t);
    });

    testWidgets('another view starts with nothing selected', (t) async {
      await pump(t);
      await click(t, 'Batman', cmd);
      showSeries(t.element(find.byType(LibraryScreen)) as WidgetRef,
          status: 'unread');
      await t.pump();
      await t.pump();
      expect(picked(), isEmpty);
      await close(t);
    });

    testWidgets('a search keeps what is selected, and shows only what fits',
        (t) async {
      await pump(t);
      await click(t, 'Batman', cmd);
      await click(t, 'Bone', cmd);
      c.read(libraryFilterProvider.notifier).setQuery('chew');
      await t.pump();
      await t.pump();
      expect(picked(), {'Batman', 'Bone'});
      // One that has left the library isn't counted.
      c.read(seriesSelectionProvider.notifier).toggle('gone');
      await t.pump();
      expect(find.text('2 selected'), findsOneWidget);
      await close(t);
    });

    testWidgets('ten series go into a collection in one step, and back out',
        (t) async {
      await pump(t, inCollections: [
        _collection(1, 'Favorites', ['Akira']),
      ]);
      await click(t, 'Akira', cmd);
      await click(t, 'Hellboy', shift);
      expect(find.text('10 selected'), findsOneWidget);
      await t.tap(find.text('Actions…'));
      await settle(t);
      await choose(t, 'Collections');
      await choose(t, 'Favorites');
      expect(collections.calls, ['add 1 ${_names.sublist(1, 10).join(',')}']);
      expect(find.text('Added 9 more series to Favorites.'), findsOneWidget);
      await choose(t, 'Undo');
      expect(collections.calls.last,
          'remove 1 ${_names.sublist(1, 10).join(',')}');
      await close(t);
    });

    testWidgets('a right-click on a selected cover is about all of them',
        (t) async {
      await pump(t, inQueues: [
        ReadingQueue(
            id: 'q',
            name: 'Next',
            position: 0,
            seriesIds: const ['Y', 'Batman', 'Saga', 'Bone'],
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026)),
      ]);
      await click(t, 'Batman', cmd);
      await click(t, 'Bone', cmd);
      await t.tap(cover('Bone'), buttons: kSecondaryButton);
      await settle(t);
      expect(find.text('Edit Details…'), findsNothing);
      await choose(t, 'Queues');
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(3)); // two covers
      await choose(t, 'Next');
      expect(find.text('Removed 2 series from Next.'), findsOneWidget);
      await choose(t, 'Undo');
      expect(queues.calls,
          ['remove q Batman,Bone', 'order q Y,Batman,Saga,Bone']);
      await close(t);
    });

    testWidgets('the menu selects too, and VoiceOver hears it', (t) async {
      final semantics = t.ensureSemantics();
      await pump(t);
      await t.tap(cover('Bone'), buttons: kSecondaryButton);
      await settle(t);
      await choose(t, 'Select');
      expect(picked(), {'Bone'});
      expect(find.bySemanticsLabel('Bone, 3 issues, selected'), findsOneWidget);
      semantics.dispose();
      await close(t);
    });
  });

  group('collections and queues in a menu', () {
    testWidgets('thirty of them: the first menu stays short', (t) async {
      await pump(t, inCollections: [
        for (var i = 1; i <= 30; i++)
          _collection(i, 'List $i', i == 2 ? ['Bone'] : const []),
      ]);
      await t.tap(cover('Bone'), buttons: kSecondaryButton);
      await settle(t);
      expect(find.text('List 1'), findsNothing);
      expect(find.byType(PopupMenuItem<Future<void> Function()>).evaluate().length,
          lessThan(9));
      await choose(t, 'Collections');
      expect(find.text('List 1').hitTestable(), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await choose(t, 'List 2');
      expect(collections.calls, ['remove 2 Bone']);
      expect(find.text('Removed Bone from List 2.'), findsOneWidget);
      await close(t);
    });

    testWidgets('a failure is said in plain words', (t) async {
      await pump(t, inCollections: [_collection(1, 'Favorites')]);
      collections.fail = true;
      await t.tap(cover('Bone'), buttons: kSecondaryButton);
      await settle(t);
      await choose(t, 'Collections');
      await choose(t, 'Favorites');
      expect(find.text("Couldn't add Bone to Favorites. Try again."),
          findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      await close(t);
    });

    testWidgets('a new queue takes the series, and Undo drops it', (t) async {
      await pump(t);
      await t.tap(cover('Bone'), buttons: kSecondaryButton);
      await settle(t);
      await choose(t, 'New Queue…');
      await t.enterText(find.byType(TextField).last, 'Next');
      await choose(t, 'Create');
      expect(queues.calls, ['new Next Bone']);
      expect(find.text('Added Bone to Next.'), findsOneWidget);
      await choose(t, 'Undo');
      expect(queues.calls.last, 'delete new');
      await close(t);
    });

    testWidgets('with queues there, New Queue… comes after them', (t) async {
      await pump(t, inQueues: [
        ReadingQueue(
            id: 'q',
            name: 'Later',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026)),
      ]);
      await t.tap(cover('Bone'), buttons: kSecondaryButton);
      await settle(t);
      expect(find.text('New Queue…'), findsNothing);
      await choose(t, 'Queues');
      expect(t.getTopLeft(find.text('New Queue…')).dy,
          greaterThan(t.getTopLeft(find.text('Later')).dy));
      await close(t);
    });

    testWidgets('a new collection takes the series, and Undo drops it',
        (t) async {
      await pump(t);
      await t.tap(cover('Bone'), buttons: kSecondaryButton);
      await settle(t);
      await choose(t, 'New Collection…');
      await t.enterText(find.byType(TextField).last, 'Best');
      await choose(t, 'Create');
      expect(collections.calls, ['new Best Bone']);
      expect(find.text('Added Bone to Best.'), findsOneWidget);
      await choose(t, 'Undo');
      expect(collections.calls.last, 'delete 70');
      await close(t);
    });
  });

  group('typing', () {
    Future<void> type(WidgetTester t, String text) async {
      for (final ch in text.split('')) {
        await t.sendKeyEvent(
            ch == ' '
                ? LogicalKeyboardKey.space
                : LogicalKeyboardKey(ch.codeUnitAt(0)),
            character: ch);
        await t.pump();
      }
      await t.pump();
    }

    testWidgets('goes to the first series that starts so', (t) async {
      await pump(t);
      await type(t, 'ba');
      expect(focused(), 'cover Bacchus');
      await type(t, 't');
      expect(focused(), 'cover Batman');
      await t.pump(const Duration(seconds: 1));
      await type(t, 'boy');
      expect(focused(), 'cover The Boys');
      await t.pump(const Duration(seconds: 1));
      await type(t, 'the b');
      expect(focused(), 'cover The Boys');
      await t.pump(const Duration(seconds: 1));
      await type(t, 'e');
      expect(focused(), 'cover Étoile');
      await t.pump(const Duration(seconds: 1));
      await type(t, 'zz');
      expect(focused(), 'cover Étoile');
      await close(t);
    });

    testWidgets('scrolls to a cover far down', (t) async {
      await pump(t, names: [
        for (var i = 100; i < 700; i++) 'Comic $i',
        'Zenith',
      ]);
      expect(cover('Zenith'), findsNothing);
      await type(t, 'z');
      await t.pump();
      expect(focused(), 'cover Zenith');
      expect(cover('Zenith').hitTestable(), findsOneWidget);
      await close(t);
    });

    testWidgets('in the search field is only a search', (t) async {
      await pump(t);
      await t.tap(find.byType(TextField));
      await t.pump();
      final search = focused();
      await type(t, 'ba');
      expect(focused(), search);
      await close(t);
    });
  });

  testWidgets('Save as Smart List… opens the editor filled in', (t) async {
    await pump(t);
    c.read(libraryFilterProvider.notifier)
      ..setStatus('unread')
      ..setPublisher('DC')
      ..setYearRange(1990, 1999);
    await t.pump();
    await t.tap(find.text('Save as Smart List…'));
    await settle(t);
    await choose(t, 'Save');
    final made = lists.saved.single;
    expect(made.name, 'Unread, DC, 1990–1999');
    expect([for (final r in made.conditions) '${r.field} ${r.op} ${r.value}'], [
      'status eq unread',
      'publisher eq DC',
      'year gte 1990',
      'year lte 1999',
    ]);
    expect(c.read(librarySmartFilterProvider), 'smart:44');
    expect(c.read(libraryFilterProvider).activeFilterCount, 0);
    await close(t);
  });

  testWidgets('several names of a kind: a chip each, one rule', (t) async {
    await pump(t);
    final filters = c.read(libraryFilterProvider.notifier)
      ..toggleValue('publisher', 'DC')
      ..toggleValue('publisher', 'Image')
      ..setYearRange(1986, 1986);
    await t.pump();
    expect(find.text('Filter (3)…'), findsOneWidget);
    expect(find.text('Publisher: DC'), findsOneWidget);
    expect(find.text('Publisher: Image'), findsOneWidget);
    expect(find.text('Year: 1986'), findsOneWidget);
    await t.tap(find.text('Save as Smart List…'));
    await settle(t);
    await choose(t, 'Save');
    expect([
      for (final r in lists.saved.single.conditions)
        '${r.field} ${r.op} ${r.value}'
    ], ['publisher any_of DC | Image', 'year eq 1986']);

    filters
      ..toggleValue('publisher', 'DC')
      ..toggleValue('publisher', 'Image');
    await t.pump();
    await t.tap(find.text('Publisher: DC'));
    await t.pump();
    expect(c.read(libraryFilterProvider).publishers, ['Image']);
    await close(t);
  });

  testWidgets('Filter… speaks of artists, and years go by the decade',
      (t) async {
    await pump(t, years: {'Batman': 1986, 'Bone': 1991, 'Saga': 2012, 'Akira': 1982});
    await t.tap(find.text('Filter…'));
    await settle(t);
    expect(find.text('Artist'), findsOneWidget);
    expect(find.text('Penciller'), findsNothing);
    final semantics = t.ensureSemantics();
    ({int? from, int? to}) years() {
      final f = c.read(libraryFilterProvider);
      return (from: f.yearMin, to: f.yearMax);
    }

    await choose(t, 'Year');
    expect(find.bySemanticsLabel('1980s, 2 series'), findsOneWidget);
    expect(find.text('1986'), findsNothing);
    await choose(t, '1980s');
    expect(years(), (from: 1980, to: 1989));
    expect(c.read(libraryFilterProvider).chipCount, 1);
    expect(find.text('1980–1989'), findsOneWidget);
    // What there is to switch to stays, with its counts.
    expect(find.bySemanticsLabel('1990s, 1 series'), findsOneWidget);
    // The decade shows its years; one of them, and back.
    await choose(t, '1986');
    expect(years(), (from: 1986, to: 1986));
    await t.tap(find.bySemanticsLabel('1986, 1 series, selected'));
    await settle(t);
    expect(years(), (from: 1980, to: 1989));

    // Typed, also the wrong way around.
    final fields = find.descendant(
        of: find.byType(MacFilterPanel), matching: find.byType(TextField));
    expect(t.widget<TextField>(fields.first).controller!.text, '1980');
    await t.enterText(fields.first, '2012');
    await t.enterText(fields.last, '1990');
    await settle(t);
    expect(years(), (from: 1990, to: 2012));
    await t.enterText(fields.last, '');
    await settle(t);
    expect(years(), (from: 2012, to: null));
    await choose(t, 'Clear All');
    expect(years(), (from: null, to: null));
    expect(t.widget<TextField>(fields.first).controller!.text, '');
    semantics.dispose();
    await close(t);
  });

  testWidgets('a ticked name that fits nothing else stays to untick',
      (t) async {
    await pump(t, years: {'Batman': 1986});
    c.read(libraryFilterProvider.notifier)
      ..setPublisher('DC')
      ..setYearRange(2020, 2020);
    await t.pump();
    await t.tap(find.text('Filter (2)…'));
    await settle(t);
    final semantics = t.ensureSemantics();
    await choose(t, 'Publisher');
    expect(find.bySemanticsLabel('DC, 0 series, selected'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('DC, 0 series, selected'));
    await settle(t);
    expect(c.read(libraryFilterProvider).publishers, isEmpty);
    semantics.dispose();
    await close(t);
  });

  testWidgets('a smart list with the server off: Start Server brings it up',
      (t) async {
    await pump(t, state: 'stopped', off: true);
    c.read(librarySmartFilterProvider.notifier).select(1);
    await settle(t);
    expect(find.text('The server is off'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    api.off = false;
    await choose(t, 'Start Server');
    expect(find.text('The server is off'), findsNothing);
    expect(cover('Akira'), findsOneWidget);
    await close(t);
  });

  testWidgets('a smart list that fails says so without the error', (t) async {
    await pump(t, off: true);
    c.read(librarySmartFilterProvider.notifier).select(1);
    await settle(t);
    expect(find.text("Couldn't open this list"), findsOneWidget);
    expect(find.textContaining('Socket'), findsNothing);
    api.off = false;
    await choose(t, 'Try Again');
    expect(cover('Akira'), findsOneWidget);
    await close(t);
  });

  testWidgets('Filter…: Tab reaches the rows, Return presses, VoiceOver hears',
      (t) async {
    final semantics = t.ensureSemantics();
    await pump(t);
    await t.tap(find.text('Filter…'));
    await settle(t);
    expect(find.bySemanticsLabel('Publisher, closed'), findsOneWidget);

    /// Tabs on until the row that holds [text] has focus.
    Future<void> tabTo(String text) async {
      for (var i = 0; i < 30; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        final at = FocusManager.instance.primaryFocus?.context;
        if (at == null) continue;
        final here = find.descendant(
            of: find.byElementPredicate((e) => e == at), matching: find.text(text));
        if (here.evaluate().length == 1 &&
            find.descendant(
                    of: find.byElementPredicate((e) => e == at),
                    matching: find.byType(MacFilterPanel))
                .evaluate()
                .isEmpty) {
          return;
        }
      }
      fail('Tab never reached "$text"');
    }

    await tabTo('Publisher');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(find.bySemanticsLabel('Publisher, open'), findsOneWidget);
    expect(find.bySemanticsLabel('DC, 1 series'), findsOneWidget);
    await tabTo('DC');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t);
    expect(c.read(libraryFilterProvider).publisher, 'DC');
    expect(find.bySemanticsLabel('DC, 1 series, selected'), findsOneWidget);
    semantics.dispose();
    await close(t);
  });
}
