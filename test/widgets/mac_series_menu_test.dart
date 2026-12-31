// The Series menu, Quick Open, ⌘W and ⌘R of LCS's menu bar, two files with one
// number, and Mark All Before This.
import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scan_status_provider.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/connectivity_overlay.dart';
import 'package:comic_reader_app/widgets/issues_table.dart';
import 'package:comic_reader_app/widgets/mac_menus.dart';
import 'package:comic_reader_app/widgets/match_picker.dart';
import 'package:comic_reader_app/widgets/same_number.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens/mac_first_run_fakes.dart';
import 'desktop_series_detail_test.dart' as d;

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class _Lists extends CollectionsNotifier {
  @override
  Future<List<Collection>> build() async => [
        Collection.fromJson(const {
          'id': 7, 'name': 'Bedtime', 'color': '#336699', 'series_ids': ['s1'],
        }),
      ];
}

class _Scan extends ScanStatusNotifier {
  int started = 0;
  @override
  ScanStatusState build() => const ScanStatusState();
  @override
  Future<void> startScan() async {
    started++;
    state = const ScanStatusState(phase: ScanPhase.scanning);
  }
}

class _Server extends MacServerNotifier {
  @override
  MacServerStatus? build() => macStatus(
      state: 'running',
      folders: const [MacFolder(path: '/lib', online: true)]);
  void stop() => state = macStatus();
}

class _Lcs extends ApiClient {
  _Lcs() : super(baseUrl: 'http://127.0.0.1:18081', deviceId: 't');
  final marked = <String>[];
  @override
  Future<void> batchUpdateProgress(List<Map<String, dynamic>> items) async =>
      marked.addAll([for (final i in items) i['comic_id'] as String]);
}

MirrorSeries _in(String id, String name) => MirrorSeries(
    series: Series.fromJson({
      'id': id, 'name': name, 'cover_url': '', 'issue_count': 3, 'read_count': 0,
    }));

late MacMenuActions _a;

typedef _World = ({ProviderContainer c, FakeMacServer mac, _Lcs lcs});

Future<_World> _pump(WidgetTester t, {SeriesDetail? detail, Widget? home}) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() => atRootRoute.value = true);
  final mac = FakeMacServer(macStatus()), lcs = _Lcs();
  final db = MirrorDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final overrides = await d.detailOverrides(detail ?? d.series(d.threeIssues),
      lists: false,
      extra: [
        connectivityProvider.overrideWith(_Online.new),
        macServerProvider.overrideWith(_Server.new),
        macServerClientProvider.overrideWithValue(mac),
        scanStatusProvider.overrideWith(_Scan.new),
        collectionsProvider.overrideWith(_Lists.new),
        smartFilterListProvider.overrideWith(
            (ref) async => const <SmartFilter>[]),
        mirrorLibraryProvider.overrideWith((ref) =>
            Stream.value([_in('s1', 'Saga'), _in('s2', 'The Sagittarius')])),
        mirrorDbProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(lcs),
        syncQueueProvider.overrideWithValue(null),
        syncEngineProvider.overrideWithValue(null),
        hiddenDestinationsProvider.overrideWithValue(const {}),
      ]);
  await t.pumpWidget(ProviderScope(
    overrides: overrides.cast(),
    child: MaterialApp(
      navigatorKey: navigatorKey,
      navigatorObservers: [RootRouteObserver()],
      builder: (_, child) => MacMenus(
        useMenuBar: false,
        child: ValueListenableBuilder(
          valueListenable: atRootRoute,
          builder: (_, _, _) => Consumer(builder: (_, ref, _) {
            _a = macMenuActions(ref, edit: EditItem.values.toSet());
            return child!;
          }),
        ),
      ),
      home: Scaffold(body: home ?? const SizedBox()),
    ),
  ));
  await t.pumpAndSettle();
  return (
    c: ProviderScope.containerOf(t.element(find.byType(Scaffold))),
    mac: mac,
    lcs: lcs,
  );
}

Future<void> _open(WidgetTester t, _World w) async {
  w.c.read(navigationProvider.notifier).go(NavDestination.library);
  w.c.read(desktopSeriesProvider.notifier).open('s1');
  await t.pumpAndSettle();
}

List<VoidCallback?> _all(SeriesActions s) =>
    [s.read, s.markRead, s.markUnread, s.match, s.details, s.finder];

SeriesIssue _copy(String id, String number, String name, {String? format}) =>
    SeriesIssue(
        id: id, name: name, number: number, coverUrl: '', status: 'unread',
        totalPages: 20, format: format);

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  group('the Series menu', () {
    testWidgets('is dimmed with no series open, or something over it',
        (t) async {
      final w = await _pump(t);
      expect(_all(_a.series), everyElement(isNull));
      await _open(t, w);
      expect(_all(_a.series), everyElement(isNotNull));
      w.c.read(navigationProvider.notifier).go(NavDestination.server);
      await t.pumpAndSettle();
      expect(_all(_a.series), everyElement(isNull));
      await _open(t, w);
      _a.settings();
      await t.pumpAndSettle();
      expect(_all(_a.series), everyElement(isNull));
      expect((_a.find, _a.quickOpen), (null, null));
      expect(_a.covered, isTrue);
    });

    testWidgets('does each thing to the open series', (t) async {
      final w = await _pump(t);
      await _open(t, w);
      _a.series.finder!();
      expect(w.mac.calls, ['reveal /lib/Saga']);
      _a.series.match!();
      await t.pumpAndSettle();
      expect(find.text('Saga'), findsWidgets);
      navigatorKey.currentState!.pop();
      await t.pumpAndSettle();
      _a.series.details!();
      await t.pumpAndSettle();
      expect(find.text('Publisher'), findsOneWidget);
      _a.closeWindow();
      await t.pumpAndSettle();
      expect(find.text('Publisher'), findsNothing);
      _a.series.markRead!();
      for (var i = 0; i < 40 && w.lcs.marked.isEmpty; i++) {
        await t.runAsync(pumpEventQueue);
        await t.pump();
      }
      expect(w.lcs.marked, ['c1', 'c2', 'c3']);
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Undo'), findsOneWidget);
      await t.pump(const Duration(seconds: 11));
      _a.series.read!();
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).comicId, 'c2');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('a series that is all read has no Mark as Read', (t) async {
      final w = await _pump(t,
          detail: d.series([d.issue('1', status: 'completed')], read: 1));
      await _open(t, w);
      expect(_a.series.markRead, isNull);
      expect(_a.series.markUnread, isNotNull);
      expect(_a.series.matchLabel, matchLabel(null));
    });
  });

  testWidgets('⌘W closes what is in front, then the window', (t) async {
    final w = await _pump(t);
    navigatorKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('a comic'))));
    await t.pumpAndSettle();
    _a.settings();
    await t.pumpAndSettle();
    _a.closeWindow();
    await t.pumpAndSettle();
    expect(find.byType(MacSettingsScreen), findsNothing);
    expect(find.text('a comic'), findsOneWidget);
    _a.closeWindow();
    await t.pumpAndSettle();
    expect(find.text('a comic'), findsNothing);
    expect(w.mac.calls, isEmpty);
    _a.closeWindow();
    expect(w.mac.calls, ['close']);
  });

  testWidgets('⌘R scans once, and only while the server runs', (t) async {
    final w = await _pump(t);
    _a.scan!();
    await t.pump();
    expect((w.c.read(scanStatusProvider.notifier) as _Scan).started, 1);
    expect(_a.scan, isNull);
    w.c.read(scanStatusProvider.notifier).dismiss();
    await t.pump();
    expect(_a.scan, isNotNull);
    (w.c.read(macServerProvider.notifier) as _Server).stop();
    await t.pump();
    expect(_a.scan, isNull);
  });

  group('Quick Open', () {
    Future<_World> asked(WidgetTester t) async {
      final w = await _pump(t);
      _a.quickOpen!();
      _a.quickOpen!(); // twice is one panel
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      return w;
    }

    testWidgets('three letters and Return open the series', (t) async {
      final w = await asked(t);
      await t.enterText(find.byType(TextField), 'sag');
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(w.c.read(navigationProvider), NavDestination.library);
      expect(w.c.read(desktopSeriesProvider), 's1');
    });

    testWidgets('the arrows choose another', (t) async {
      final w = await asked(t);
      await t.enterText(find.byType(TextField), 'sag');
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(w.c.read(desktopSeriesProvider), 's2');
    });

    testWidgets('collections, pages and Settings too; Esc goes nowhere',
        (t) async {
      final w = await asked(t);
      await t.enterText(find.byType(TextField), 'bed');
      await t.pump();
      await t.tap(find.text('Bedtime'));
      await t.pumpAndSettle();
      expect(w.c.read(activeCollectionProvider), 7);
      _a.quickOpen!();
      await t.pumpAndSettle();
      await t.tap(find.text('Server'));
      await t.pumpAndSettle();
      expect(w.c.read(navigationProvider), NavDestination.server);
      _a.quickOpen!();
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(w.c.read(navigationProvider), NavDestination.server);
      _a.quickOpen!();
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'sett');
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.byType(MacSettingsScreen), findsOneWidget);
    });
  });

  testWidgets("Edit's Undo and Redo work in a text field", (t) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await _pump(t, home: TextField(controller: text));
    PlatformMenuItem item(String label) => macMenus(_a)
        .expand((m) => (m as PlatformMenu).menus)
        .expand((i) => i is PlatformMenuItemGroup ? i.members : [i])
        .firstWhere((i) => i.label == label);
    // What the menu bar does with an item's intent.
    Future<void> choose(String label) async {
      Actions.maybeInvoke(FocusManager.instance.primaryFocus!.context!,
          item(label).onSelectedIntent!);
      await t.pump(const Duration(milliseconds: 600));
    }

    await t.tap(find.byType(TextField));
    await t.pump(const Duration(milliseconds: 600));
    await t.enterText(find.byType(TextField), 'Saga');
    await t.pump(const Duration(milliseconds: 600));
    await t.enterText(find.byType(TextField), 'Saga two');
    await t.pump(const Duration(milliseconds: 600));
    await choose('Undo');
    expect(text.text, 'Saga');
    await choose('Redo');
    expect(text.text, 'Saga two');
    expect(item('Undo').shortcut,
        const SingleActivator(LogicalKeyboardKey.keyZ, meta: true));
    expect(item('Redo').shortcut,
        const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true));
    expect(item('Find').shortcut,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true));
  });

  group('two files with one number', () {
    test('are found; books, annuals and folders of books are not', () {
      List<int> counts(List<SeriesIssue> all) =>
          [for (final s in sameNumbers(d.series(all))) s.length];
      expect(counts([_copy('a', '1', 'A'), _copy('b', '01', 'B')]), [2]);
      expect(counts([_copy('a', '1', 'A'), _copy('b', '1.5', 'B')]), isEmpty);
      expect(counts([_copy('a', '', 'A'), _copy('b', '', 'B')]), isEmpty);
      for (final f in ['tpb', 'hc', 'Hard Cover TPB', 'omnibus', 'one-shot']) {
        expect(counts([_copy('a', '1', 'A'), _copy('b', '1', 'B', format: f)]),
            isEmpty, reason: f);
      }
      expect(counts([_copy('a', '1', 'A'), _copy('b', '1', 'B', format: 'single')]),
          [2]);
    });

    testWidgets('are named, shown in Finder, and hidden for good', (t) async {
      final mac = FakeMacServer(macStatus());
      final c = await d.pumpDetail(
          t,
          d.series([
            _copy('a', '3', 'Saga 003.cbz'),
            _copy('b', '3', 'Saga 003 copy.cbz'),
            _copy('c', '4', 'Saga 004.cbz'),
          ]),
          extra: [macServerClientProvider.overrideWithValue(mac)]);
      expect(find.text('Two files are #3: '), findsOneWidget);
      await t.tap(find.text('Saga 003 copy.cbz'));
      expect(mac.calls, ['reveal /lib/Saga/Saga 003 copy.cbz']);
      await t.tap(find.descendant(
          of: find.byType(SameNumberLine),
          matching: find.byTooltip('Hide this line')));
      await t.pump();
      expect(find.text('Two files are #3: '), findsNothing);
      expect(c.read(sharedPrefsProvider).getStringList('mac_same_number_ok'),
          hasLength(1));
    });

    testWidgets('several are listed in a panel', (t) async {
      await d.pumpDetail(
          t,
          d.series([
            for (final n in ['1', '2'])
              for (final x in ['x', 'y']) _copy('$n$x', n, 'Saga $n$x.cbz'),
          ]));
      expect(find.text('2 numbers have more than one file.'), findsOneWidget);
      await t.tap(find.text('Show Files…'));
      await t.pumpAndSettle();
      for (final f in ['Saga 1x.cbz', 'Saga 1y.cbz', 'Saga 2x.cbz', 'Saga 2y.cbz']) {
        expect(find.text(f), findsOneWidget);
      }
    });
  });

  testWidgets('Mark All Before This as Read: the unread ones before it',
      (t) async {
    final issues = [
      d.issue('1', status: 'completed'),
      d.issue('2', status: 'in_progress', page: 4),
      d.issue('3'),
      d.issue('4'),
      d.issue('5'),
    ];
    final s = d.series(issues);
    expect([for (final i in unreadBefore(s, issues[3])) i.id], ['c2', 'c3']);
    expect(unreadBefore(s, issues[1]), isEmpty);

    final marked = <String>[];
    Future<void> menu(int i) async {
      await _pump(t,
          detail: s,
          home: Center(
            child: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showIssuesMenu(
                    context, ref, const Offset(300, 200), [issues[i]],
                    clicked: issues[i],
                    seriesId: 's1',
                    folderPath: '/lib/Saga',
                    detail: s,
                    mark: (_, some, {required read}) async =>
                        marked.addAll([for (final x in some) '${x.id} $read'])),
                child: const Text('menu'),
              ),
            ),
          ));
      await t.tap(find.text('menu'));
      await t.pumpAndSettle();
    }

    await menu(3);
    await t.tap(find.text('Mark All Before This as Read'));
    await t.pumpAndSettle();
    expect(marked, ['c2 true', 'c3 true']);
    await menu(0);
    expect(find.text('Mark All Before This as Read'), findsNothing);
    expect(find.text('Mark as Read'), findsOneWidget);
  });
}
