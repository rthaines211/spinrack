// Look D's Reading lists and Bookmarks pages, on a real library.
import 'dart:async';
import 'dart:typed_data';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/bookmark.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/reading_list_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/widgets/look_bookmarks.dart';
import 'package:comic_reader_app/widgets/look_reading_lists.dart';
import 'package:comic_reader_app/widgets/look_series.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import '../privacy/privacy_fakes.dart';
import '../reader/harness.dart' show initReaderTestEnv;

final _pixel = MemoryImage(Uint8List.fromList(img.encodePng(
    img.Image(width: 1, height: 1)..setPixelRgb(0, 0, 90, 90, 90))));

class _Net extends ConnectivityNotifier {
  _Net(this.on);
  final bool on;
  @override
  bool build() => on;
}

/// Notes what was opened instead of opening it.
class _Opened extends NavigatorObserver {
  final routes = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previous) =>
      routes.add(route);
}

late MirrorDatabase _db;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await _settle(t);
}

Future<void> _pump(WidgetTester t, Widget page,
    {Size size = const Size(600, 900),
    double text = 1,
    bool online = true,
    Map<String, Object> prefs = const {},
    _Opened? opened}) async {
  newLook = true;
  addTearDown(() => newLook = false);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({
    ...sourcePrefs(const [lcs]),
    ...prefs
  });
  final saved = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [
      sharedPrefsProvider.overrideWithValue(saved),
      mirrorDbProvider.overrideWithValue(_db),
      apiClientProvider.overrideWithValue(FakeServer()),
      syncQueueProvider.overrideWithValue(null),
      connectivityProvider.overrideWith(() => _Net(online)),
      docsDirProvider.overrideWith((ref) => Completer<String>().future),
      coverImageProvider.overrideWith((ref, url) => _pixel),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
      issueCoverPathsProvider.overrideWith((_) => Stream.value(const {})),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      navigatorObservers: [?opened],
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: page,
    ),
  ));
  await _settle(t);
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 11));
}

Future<List<String>> _in(WidgetTester t, String list) async =>
    (await t.runAsync(() => _db.readingListComicIds(list)))!;

/// The reader [opened] last, built but not shown.
ReaderScreen _reader(WidgetTester t, _Opened opened) {
  final route = opened.routes.last as PageRoute<dynamic>;
  final context = t.element(find.byType(Navigator));
  Widget w = route.buildPage(
      context, kAlwaysCompleteAnimation, kAlwaysDismissedAnimation);
  while (w is! ReaderScreen) {
    w = switch (w) {
      ProxyWidget(:final child) => child,
      _ => (w as dynamic).child as Widget,
    };
  }
  return w;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initReaderTestEnv);
  setUp(() async {
    _db = MirrorDatabase(NativeDatabase.memory());
    await seedLibrary(_db);
    await _db.createReadingList('l', 'Crossover');
    await _db.editReadingList(
        'l', (_) => ['bone-2', 'saga-1', 'akira-2', 'monstress-2']);
    await _db.saveBookmarks('bone-1', [
      Bookmark(
          id: '',
          comicId: 'bone-1',
          pageNum: 4,
          note: 'The map',
          createdAt: DateTime.utc(2026, 2)),
    ]);
    await _db.saveBookmarks('saga-1', [
      Bookmark(
          id: '', comicId: 'saga-1', pageNum: 8, createdAt: DateTime.utc(2026)),
    ]);
  });
  tearDown(() => _db.close());

  group('reading lists', () {
    testWidgets('each says how many, how far and what is next', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const LookReadingListsPage());
      expect(find.bySemanticsLabel('Crossover, 4 comics, next is Saga #1'),
          findsOne);
      handle.dispose();
      await _close(t);
    });

    testWidgets('the first one starts from the empty page', (t) async {
      await t.runAsync(() => _db.deleteReadingList('l'));
      await _pump(t, const LookReadingListsPage());
      await _tap(t, find.text('New reading list'));
      await t.enterText(find.byType(TextField), 'For the kids');
      await _tap(t, find.text('Make it'));
      expect(find.text('Nothing in it yet'), findsOne);
      await _close(t);
    });

    testWidgets('a list, in its order, without what is locked', (t) async {
      await _pump(t, const LookReadingListPage(listId: 'l'), prefs: {
        seriesLocksKey('g'): const SeriesLocks(ids: {'saga'}).encode()
      });
      expect(find.textContaining('Saga'), findsNothing);
      expect(find.text('0 of 3 comics read'), findsOne);
      expect(find.text('Read Bone #2'), findsOne);
      final tops = [
        for (final name in ['Bone #2', 'Akira #2', 'Monstress #2'])
          t.getTopLeft(find.text(name)).dy,
      ];
      expect(tops, [...tops]..sort());
      await _close(t);
    });

    testWidgets('Edit takes a comic out, and Undo puts it back', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const LookReadingListPage(listId: 'l'));
      await _tap(t, find.text('Edit'));
      await _tap(t, find.bySemanticsLabel('Remove Akira #2'));
      expect(await _in(t, 'l'), ['bone-2', 'saga-1', 'monstress-2']);
      await _tap(t, find.text('Undo'));
      expect(await _in(t, 'l'), ['bone-2', 'saga-1', 'akira-2', 'monstress-2']);
      handle.dispose();
      await _close(t);
    });

    testWidgets('Add comics finds and ticks, but never what is hidden',
        (t) async {
      await _pump(t, const LookReadingListPage(listId: 'l'), prefs: {
        seriesLocksKey('g'): const SeriesLocks(ids: {'saga'}).encode(),
        privatePlacesKey('g'): '{"bone-1":3}',
      });
      await _tap(t, find.byTooltip('Add comics'));
      await t.enterText(find.byType(TextField), 'sag');
      await _settle(t);
      expect(find.text('Nothing found'), findsOne);
      await t.enterText(find.byType(TextField), 'bone 1');
      await _settle(t);
      expect(find.text('Nothing found'), findsOne);
      await t.enterText(find.byType(TextField), 'akira 1');
      await _settle(t);
      await _tap(t, find.text('Akira #1'));
      expect((await _in(t, 'l')).last, 'akira-1');
      expect(await _in(t, 'l'), contains('saga-1'));
      await _tap(t, find.text('Akira #1').last);
      expect(await _in(t, 'l'), isNot(contains('akira-1')));
      await _close(t);
    });

    testWidgets('a comic opens with the list behind it', (t) async {
      final opened = _Opened();
      await _pump(t, const LookReadingListPage(listId: 'l'), opened: opened);
      await t.tap(find.text('Keep reading Saga #1'));
      final r = _reader(t, opened);
      expect((r.comicId, r.seriesId, r.initialPage, r.currentIssueIndex),
          ('saga-1', 'saga', 5, 1));
      expect(r.listName, 'Crossover');
      expect(r.seriesIssues!.map((i) => i.seriesId),
          ['bone', 'saga', 'akira', 'monstress']);
      await _close(t);
    });

    testWidgets('a whole series goes in at once, and out again', (t) async {
      await _pump(
          t,
          const Scaffold(
              body: LookListSheet(comicIds: ['akira-1', 'akira-2'])));
      await _tap(t, find.text('Crossover'));
      expect((await _in(t, 'l')).where((id) => id.startsWith('akira')),
          hasLength(2));
      await _tap(t, find.text('Crossover'));
      expect((await _in(t, 'l')).where((id) => id.startsWith('akira')), isEmpty);
      await _close(t);
    });
  });

  group('bookmarks', () {
    testWidgets('every page marked, newest first, with its note', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const LookBookmarksPage());
      expect(find.bySemanticsLabel('Bone #1, Page 5, The map'), findsOne);
      expect(find.bySemanticsLabel('Saga #1, Page 9'), findsOne);
      expect(t.getTopLeft(find.text('Bone #1')).dx,
          lessThan(t.getTopLeft(find.text('Saga #1')).dx));
      handle.dispose();
      await _close(t);
    });

    testWidgets('one opens at its page and keeps the place', (t) async {
      final opened = _Opened();
      await _pump(t, const LookBookmarksPage(), opened: opened);
      await t.tap(find.text('Saga #1'));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)));
      final r = _reader(t, opened);
      expect((r.comicId, r.initialPage, r.jumpedFrom, r.listName),
          ('saga-1', 8, 5, null));
      expect(r.seriesIssues, hasLength(2));
      await _close(t);
    });

    testWidgets('a hold changes the note, and removes with an undo',
        (t) async {
      await _pump(t, const LookBookmarksPage());
      await t.longPress(find.text('Saga #1'));
      await _settle(t);
      await _tap(t, find.text('Add a note'));
      await t.enterText(find.byType(TextField), 'Great page');
      await _tap(t, find.text('Save'));
      expect(find.text('Great page'), findsOne);
      await t.longPress(find.text('Saga #1'));
      await _settle(t);
      await _tap(t, find.text('Remove the bookmark'));
      expect(find.text('Saga #1'), findsNothing);
      await _tap(t, find.text('Undo'));
      expect(find.text('Great page'), findsOne);
      await _close(t);
    });

    testWidgets('locked and private ones are not there', (t) async {
      await _pump(t, const LookBookmarksPage(), prefs: {
        seriesLocksKey('g'): const SeriesLocks(ids: {'saga'}).encode(),
        privatePlacesKey('g'): '{"bone-1":3}',
      });
      expect(find.text('No pages marked yet'), findsOne);
      await _close(t);
    });
  });

  for (final (what, size) in [
    ('phone', const Size(390, 844)),
    ('iPad', const Size(1194, 834))
  ]) {
    testWidgets('large text fits on a $what', (t) async {
      for (final page in const [
        LookReadingListsPage(),
        LookReadingListPage(listId: 'l'),
        LookBookmarksPage(),
      ]) {
        await _pump(t, page, size: size, text: 2);
        expect(t.takeException(), isNull, reason: '$page');
        if (page is LookReadingListPage) {
          await _tap(t, find.text('Edit'));
          expect(t.takeException(), isNull, reason: '$page, Edit');
        }
        await _close(t);
      }
    });
  }

  testWidgets('offline, what is not on the device is dimmed and stays shut',
      (t) async {
    final opened = _Opened();
    await _pump(t, const LookBookmarksPage(), online: false, opened: opened);
    final n = opened.routes.length;
    await _tap(t, find.text('Saga #1'));
    expect(opened.routes, hasLength(n));
    expect(find.textContaining('Not on this'), findsWidgets);
    await _close(t);
  });

  test('the actions work on the list as it is saved', () async {
    final c = await lockContainer(db: _db);
    addTearDown(c.dispose);
    final id = await c.read(readingListActionsProvider).create('New');
    await c.read(readingListActionsProvider).place([id, 'l']);
    expect((await _db.watchReadingLists().first).map((l) => l.name),
        ['New', 'Crossover']);
  });
}
