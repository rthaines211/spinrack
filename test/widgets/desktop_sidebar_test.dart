import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/widgets/scan_banner.dart';
import 'package:comic_reader_app/widgets/app_shell.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/layout_breakpoint.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/hidden_series.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/desktop_sidebar.dart';
import 'package:comic_reader_app/widgets/mac_actions.dart';
import 'package:comic_reader_app/providers/mac_history_provider.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/mac_smart_list_editor.dart';
import 'package:comic_reader_app/widgets/series_drag.dart';

class _FakeMac extends MacServerNotifier {
  @override
  MacServerStatus? build() => const MacServerStatus(
        state: 'running',
        detail: '',
        port: 8081,
        password: '',
        urls: [],
        folders: [],
        scanned: 0,
        total: 0,
        launchAtLogin: false,
        suggestedPort: null,
        matchingData: '/cv.db',
      );

  void become(Map<String, Object?> now) =>
      state = MacServerStatus.fromMap(now);

  void turnMatchingOff() =>
      state = MacServerStatus.fromMap({'state': 'running'});
}

class _Nav extends NavigationNotifier {
  final NavDestination initial;
  _Nav(this.initial);
  @override
  NavDestination build() => initial;
}

Series _series(String id) => Series.fromJson({
      'id': id,
      'name': 'S$id',
      'cover_url': '',
    });

final _now = DateTime(2026);

/// The real AppShell with the sidebar's data faked.
Widget _host(SharedPreferences prefs,
    {bool custom = true,
    bool online = true,
    NavDestination nav = NavDestination.server}) {
  return ProviderScope(
    overrides: [
      connectivityProvider.overrideWith(() => _Online(online)),
      sharedPrefsProvider.overrideWithValue(prefs),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
      isCustomSourceProvider.overrideWithValue(custom),
      macServerProvider.overrideWith(_FakeMac.new),
      macServerClientProvider.overrideWith((ref) => _Quits()),
      libraryProvider.overrideWith(
          (ref) => Stream.value([_series('1'), _series('2'), _series('3')])),
      allSeriesProvider.overrideWithValue([
        for (final (i, read) in [0, 0, 1, 2, 3].indexed)
          Series.fromJson({
            'id': '$i', 'name': 'S$i', 'cover_url': '',
            'issue_count': 3, 'read_count': read,
          }),
      ]),
      reviewCountProvider.overrideWithValue(12),
      navigationProvider.overrideWith(() => _Nav(nav)),
      collectionsProvider.overrideWith(() => _Collections()),
      smartFilterNotifierProvider.overrideWith(_NoDelete.new),
      if (_api case final api?) apiClientProvider.overrideWithValue(api),
      smartFilterListProvider.overrideWith((ref) async => _smart ?? [
            SmartFilter(
              id: 4,
              name: 'Unread Marvel',
              icon: 'x',
              color: '#FF0000',
              conditions: const [],
              position: 0,
              createdAt: _now,
              updatedAt: _now,
            )
          ]),
    ],
    child: MaterialApp(
      builder: (_, child) => MacWindowClass(child: child!), // as in app.dart
      home: const AppShell(),
    ),
  );
}

class _NoDelete extends SmartFilterNotifier {
  @override
  Future<int> create(SmartFilter filter) async {
    _smart = [
      SmartFilter.fromJson({...filter.toJson(), 'id': 31}),
    ];
    ref.invalidate(smartFilterListProvider);
    return 31;
  }

  @override
  Future<Map<String, dynamic>?> delete(int id) async =>
      throw Exception('off');
}

class _Online extends ConnectivityNotifier {
  final bool online;
  _Online(this.online);
  @override
  bool build() => online;
}

/// Records calls instead of reaching Swift.
class _Quits extends MacServer {
  final calls = <String>[];
  @override
  Future<void> quit() async => calls.add('quit');
  @override
  Future<void> checkForUpdates() async => calls.add('updates');
  @override
  Future<void> copyDiagnostics({int? series, int? issues}) async => calls.add('diagnostics');
  @override
  Future<void> openUrl(String url) async => calls.add(url);
  @override
  Future<bool> hasComicVineKey() async => false;
  @override
  Future<MacReadingServer> readingServer() async => const MacReadingServer();
}

class _Collections extends CollectionsNotifier {
  final calls = <String>[];

  @override
  Future<int> create(
      {required String name,
      String icon = '',
      String color = '',
      List<String> seriesIds = const []}) async {
    calls.add('create $name $color');
    return 8;
  }

  @override
  Future<void> edit(
          {required int id,
          required String name,
          required String icon,
          required String color}) async =>
      calls.add('edit $id $name $color');
  @override
  Future<Map<String, dynamic>?> delete(int id) async {
    calls.add('delete $id');
    return {'id': id};
  }

  @override
  Future<void> restore(Map<String, dynamic> deleted) async =>
      calls.add('restore ${deleted['id']}');

  @override
  Future<void> addAll(int collectionId, List<String> seriesIds) async =>
      calls.add('add $collectionId ${seriesIds.join(',')}');

  @override
  Future<List<Collection>> build() async => [
        Collection(
            id: 7,
            name: 'Favourites',
            seriesIds: const ['0', '1', '2', 'gone'],
            createdAt: _now, updatedAt: _now)
      ];
}

/// Runs [body], then unmounts the shell and drains its timers inside the
/// test body: the real screens schedule connection-check and shimmer timers,
/// and the pending-timer check runs before tearDown.
void shellTest(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (t) async {
      await body(t);
      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await t.pump();
      await t.pump(const Duration(seconds: 31));
    });

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<void> pump(WidgetTester t,
      {bool custom = true,
      bool online = true,
      NavDestination nav = NavDestination.server}) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
        appName: 'LCS',
        packageName: 'x',
        version: '9.8.7',
        buildNumber: '65',
        buildSignature: '');
    final prefs = await SharedPreferences.getInstance();
    await AppLogger.init(logDirFactory: () async => null);
    final tmp = (await t.runAsync(
        () => Directory.systemTemp.createTemp('sidebar_test_')))!;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'readAll' ? <String, String>{} : null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'), null);
      messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          null);
    });
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await t.pumpWidget(_host(prefs, custom: custom, nav: nav, online: online));
    await t.pump();
    await t.pump();
  }

  shellTest('shows sidebar rows', (t) async {
    await pump(t);
    for (final s in [
      'Server',
      'Inbox',
      'Series',
      'Favourites',
      'Unread Marvel',
      '12',
    ]) {
      expect(
          find.descendant(
              of: find.byType(DesktopSidebar), matching: find.text(s)),
          findsOneWidget,
          reason: s);
    }
    for (final s in ['Home', 'Arcs', 'Creators', 'Queues', 'This Mac']) {
      expect(find.text(s), findsNothing, reason: s);
    }
  });

  shellTest('komga source hides LCS rows', (t) async {
    await pump(t, custom: false);
    for (final s in ['Inbox']) {
      expect(find.text(s), findsNothing, reason: s);
    }
    expect(find.text('Series'), findsOneWidget);
  });

  shellTest('tapping a collection opens Series filtered', (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    c.read(librarySmartFilterProvider.notifier).select(4);
    await t.tap(find.text('Favourites'));
    await t.pump();
    expect(c.read(navigationProvider), NavDestination.library);
    expect(c.read(activeCollectionProvider), 7);
    expect(c.read(librarySmartFilterProvider), 'all');
  });

  shellTest('the Server row names its state and is selected at start', (t) async {
    final h = t.ensureSemantics();
    await pump(t);
    expect(
        find.descendant(
            of: find.byType(DesktopSidebar),
            matching: find.bySemanticsLabel('Server, running')),
        findsOneWidget);
    h.dispose();
  });

  Finder row(String label) => find.descendant(
      of: find.byType(DesktopSidebar), matching: find.text(label));

  shellTest('the reading views count their series and filter Series', (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    // 5 series: 2 in progress, 2 unread.
    for (final s in ['5', '2']) {
      expect(row(s), s == '2' ? findsNWidgets(2) : findsOneWidget, reason: s);
    }
    await t.tap(row('In Progress'));
    await t.pump();
    expect(c.read(navigationProvider), NavDestination.library);
    expect(c.read(libraryFilterProvider).status, 'in_progress');
    await t.tap(row('Unread'));
    await t.pump();
    expect(c.read(libraryFilterProvider).status, 'unread');
    await t.tap(row('Series'));
    await t.pump();
    expect(c.read(libraryFilterProvider).status, 'all');
  });

  shellTest('every view opens whole, without a search or filters left on',
      (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    for (final label in [
      'Series', 'In Progress', 'Unread', 'Favourites', 'Unread Marvel',
    ]) {
      c.read(libraryFilterProvider.notifier)
        ..setSort('year')
        ..setQuery('zzz')
        ..setPublisher('DC');
      await t.pump();
      await t.tap(row(label));
      await t.pump();
      final f = c.read(libraryFilterProvider);
      expect((f.narrows, f.sort), (false, 'year'), reason: label);
    }
  });

  shellTest('exactly one row is selected, collections and lists too', (t) async {
    final h = t.ensureSemantics();
    await pump(t);
    for (final label in [
      'Series', 'In Progress', 'Unread', 'Favourites', 'Unread Marvel',
      'Inbox', 'Server',
    ]) {
      await t.tap(row(label));
      await t.pump();
      final selected = find.descendant(
          of: find.byType(DesktopSidebar),
          matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.selected == true));
      expect(selected, findsOneWidget, reason: label);
      expect(find.descendant(of: selected, matching: find.text(label)),
          findsOneWidget);
    }
    h.dispose();
  });

  shellTest('Series in the sidebar returns from an open series', (t) async {
    await pump(t, nav: NavDestination.library);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    c.read(desktopSeriesProvider.notifier).open('1');
    await t.pump();
    await t.tap(row('Series').first);
    await t.pump();
    expect(c.read(desktopSeriesProvider), isNull);
  });

  shellTest('a scan shows on every page but Server, which says it itself',
      (t) async {
    await pump(t, nav: NavDestination.server);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    // One: a second would sync twice when it's done.
    expect(find.byType(ScanBanner, skipOffstage: false), findsOneWidget);
    expect(find.byType(ScanBanner), findsNothing);
    for (final page in [NavDestination.review, NavDestination.library]) {
      c.read(navigationProvider.notifier).go(page);
      await t.pump();
      expect(find.byType(ScanBanner), findsOneWidget, reason: page.name);
    }
  });

  shellTest("a row's menu by Control-click, by keyboard and by VoiceOver",
      (t) async {
    final semantics = t.ensureSemantics();
    await pump(t);
    Future<void> closeMenu() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Edit…'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Edit…'), findsNothing);
    }

    final c = ProviderScope.containerOf(t.element(find.byType(AppShell)));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.tap(row('Unread Marvel'));
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await closeMenu();
    expect(c.read(navigationProvider), NavDestination.server);

    Focus.of(t.element(row('Unread Marvel'))).requestFocus();
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.f10);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await closeMenu();

    t.semantics.tap(find.semantics.byLabel('Menu for Unread Marvel'));
    await closeMenu();
    semantics.dispose();
  });

  shellTest('a smart list can be edited or deleted, and deleting asks first',
      (t) async {
    await pump(t);
    await t.tap(row('Unread Marvel'), buttons: kSecondaryButton);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Edit…'), findsOneWidget);
    await t.tap(find.text('Delete…'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Delete “Unread Marvel”?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(row('Unread Marvel'), findsOneWidget);
  });

  shellTest('a smart list that could not be deleted stays, and it says so',
      (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    c.read(librarySmartFilterProvider.notifier).select(4);
    Future<void> settle() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }

    await t.tap(row('Unread Marvel'), buttons: kSecondaryButton);
    await settle();
    await t.tap(find.text('Delete…'));
    await settle();
    await t.tap(find.text('Delete'));
    await settle();
    await settle();
    expect(find.text("Couldn't delete it. Try again."), findsOneWidget);
    expect(row('Unread Marvel'), findsOneWidget);
    expect(c.read(librarySmartFilterProvider), 'smart:4');
  });

  /// Lets the sidebar finish turning into the rail, or back.
  Future<void> slide(WidgetTester t) async {
    await t.pump();
    await t.pump(DesktopSide.slide);
    await t.pump();
  }

  shellTest('resizing keeps destination', (t) async {
    await pump(t, nav: NavDestination.library);
    expect(find.byType(DesktopSidebar), findsOneWidget);
    t.view.physicalSize = const Size(800, 800);
    await slide(t);
    expect(find.byType(DesktopRail), findsOneWidget);
    expect(find.byType(DesktopSidebar), findsNothing);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopRail)));
    expect(c.read(navigationProvider), NavDestination.library);
    t.view.physicalSize = const Size(1280, 800);
    await slide(t);
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(c.read(navigationProvider), NavDestination.library);
  });

  shellTest('dragging the window wider builds none of its pages again',
      (t) async {
    await pump(t, nav: NavDestination.library);
    final built = <String>[];
    debugOnRebuildDirtyWidget =
        (e, _) => built.add(e.widget.runtimeType.toString());
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    for (var w = 1281.0; w <= 1290; w++) {
      t.view.physicalSize = Size(w, 800);
      await t.pump();
    }
    debugOnRebuildDirtyWidget = null;
    for (final page in [
      'AppShell', 'DesktopSidebar', 'DesktopSide', 'LibraryScreen',
      'MacServerScreen', 'SeriesToolbar', 'SeriesOnShelf', 'ShelfItem',
    ]) {
      expect(built, isNot(contains(page)));
    }
  });

  shellTest('the sidebar slides, and the page fills in beside it', (t) async {
    await pump(t, nav: NavDestination.library);
    double page() => t.getTopLeft(find.byType(IndexedStack).first).dx;
    expect(page(), desktopSidebarWidth);
    await t.tap(find.byTooltip('Hide Sidebar (⌃⌘S)'));
    await t.pump();
    var last = page();
    expect(last, desktopSidebarWidth);
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 40));
      expect(page(), allOf(lessThan(last), greaterThan(DesktopRail.width)));
      expect(macInkWidth.value, page()); // the title bar goes along
      last = page();
    }
    await slide(t);
    expect(page(), DesktopRail.width);
  });

  shellTest('toggle hides the sidebar and keeps the destination', (t) async {
    await pump(t, nav: NavDestination.library);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    expect(c.read(sidebarVisibleProvider), isTrue);
    c.read(sidebarVisibleProvider.notifier).toggle();
    await slide(t);
    expect(find.byType(DesktopSidebar), findsNothing);
    expect(find.byType(DesktopRail), findsOneWidget);
    expect(c.read(navigationProvider), NavDestination.library);
    // It stays hidden the next time LCS opens.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('mac_sidebar'), isFalse);
    await t.tap(find.byTooltip('Show Sidebar (⌃⌘S)'));
    await slide(t);
    expect(find.byType(DesktopSidebar), findsOneWidget);
  });

  shellTest('the rail goes everywhere the sidebar does', (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    await t.tap(find.byTooltip('Hide Sidebar (⌃⌘S)'));
    await slide(t);
    for (final (label, dest) in [
      ('Series', NavDestination.library),
      ('Inbox', NavDestination.review),
      ('Server', NavDestination.server),
    ]) {
      await t.tap(find.byTooltip(
          label == 'Series' ? 'Series (hold for its views)' : label));
      await t.pump();
      expect(c.read(navigationProvider), dest);
    }
    for (final label in ['iPad and iPhone', 'Settings', 'About LCS', 'Quit LCS…']) {
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
  });

  shellTest('every row is one phrase, with its count in words', (t) async {
    final h = t.ensureSemantics();
    await pump(t);
    final side = find.byType(DesktopSidebar);
    for (final says in [
      'Inbox, 12 series waiting',
      'Series, 5 series',
      'Unread, 2 series',
      'Read, 1 series',
      'Favourites, collection, 3 series',
      'Unread Marvel, smart list',
    ]) {
      expect(find.descendant(of: side, matching: find.bySemanticsLabel(says)),
          findsOneWidget,
          reason: says);
    }
    h.dispose();
  });

  shellTest('the server mark has a shape of its own for each state', (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    final mac = c.read(macServerProvider.notifier) as _FakeMac;
    final triangle = find.descendant(
        of: find.byType(DesktopSidebar),
        matching: find.byIcon(Icons.warning_rounded));
    final ring = find.descendant(
        of: find.byType(DesktopSidebar),
        matching: find.byWidgetPredicate((w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle &&
            (w.decoration as BoxDecoration).border != null));
    expect((triangle.evaluate().length, ring.evaluate().length), (0, 0));
    mac.become({'state': 'stopped'});
    await t.pump();
    expect((triangle.evaluate().length, ring.evaluate().length), (0, 1));
    mac.become({'state': 'stopped', 'problem': 'crash'});
    await t.pump();
    expect((triangle.evaluate().length, ring.evaluate().length), (1, 0));
  });

  shellTest('the rail: Series has a menu of its views, collections and lists',
      (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    c.read(sidebarVisibleProvider.notifier).toggle();
    await slide(t);
    final series = find.byTooltip('Series (hold for its views)');
    // Held, from another page.
    await t.longPress(series);
    await t.pumpAndSettle();
    for (final name in [
      'All Series', 'In Progress', 'Unread', 'Read', //
      'Favourites', 'Unread Marvel',
    ]) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    await t.tap(find.text('Unread'));
    await t.pumpAndSettle();
    expect(c.read(navigationProvider), NavDestination.library);
    expect(c.read(libraryFilterProvider).status, 'unread');
    // Clicked while Series shows.
    await t.tap(series);
    await t.pumpAndSettle();
    await t.tap(find.text('Favourites').last);
    await t.pumpAndSettle();
    expect(c.read(activeCollectionProvider), 7);
    await t.tap(series);
    await t.pumpAndSettle();
    await t.tap(find.text('Unread Marvel').last);
    await t.pumpAndSettle();
    expect(c.read(librarySmartFilterProvider), 'smart:4');
  });

  shellTest('a narrow window has the rail, with no way to widen it', (t) async {
    await pump(t);
    t.view.physicalSize = const Size(800, 640);
    await slide(t);
    expect(find.byType(DesktopRail), findsOneWidget);
    expect(find.byTooltip('Show Sidebar (⌃⌘S)'), findsNothing);
    expect(find.byTooltip('Hide Sidebar (⌃⌘S)'), findsNothing);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  shellTest('screens keep their state across a resize with the sidebar hidden',
      (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    c.read(sidebarVisibleProvider.notifier).toggle();
    await slide(t);
    final before = t.element(find.byType(IndexedStack).first);
    final screenBefore = t.state(find.byType(LibraryScreen, skipOffstage: false));
    t.view.physicalSize = const Size(800, 800);
    await slide(t);
    expect(find.byType(DesktopRail), findsOneWidget);
    expect(t.element(find.byType(IndexedStack).first), same(before));
    expect(t.state(find.byType(LibraryScreen, skipOffstage: false)),
        same(screenBefore));
    t.view.physicalSize = const Size(1280, 800);
    await slide(t);
    expect(t.element(find.byType(IndexedStack).first), same(before));
  });

  shellTest('offline hides the online-only rows', (t) async {
    await pump(t, online: false);
    for (final s in ['Inbox']) {
      expect(find.text(s), findsNothing, reason: s);
    }
    expect(find.text('Series'), findsOneWidget);
  });

  shellTest('turning matching off while Inbox is open lands on Server', (t) async {
    await pump(t, nav: NavDestination.review);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    (c.read(macServerProvider.notifier) as _FakeMac).turnMatchingOff();
    await t.pump();
    await t.pump();
    expect(c.read(navigationProvider), NavDestination.server);
    expect(find.text('Inbox'), findsNothing);
    expect(find.text('Series'), findsOneWidget);
  });

  shellTest('no Downloads or Stats rows', (t) async {
    await pump(t);
    for (final s in ['Downloads', 'Stats']) {
      expect(find.text(s), findsNothing, reason: s);
    }
  });

  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  shellTest('the foot opens the scan code, Settings and About, and quits',
      (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    final mac = c.read(macServerClientProvider) as _Quits;
    await t.tap(row('iPad and iPhone'));
    await settle(t);
    expect(find.descendant(
        of: find.byType(Dialog), matching: find.byType(ConnectDevice)),
        findsOneWidget);
    await t.tap(find.text('Close'));
    await settle(t);
    await t.tap(row('Settings'));
    await settle(t);
    expect(find.byType(MacSettingsScreen), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t);
    expect(find.byType(MacSettingsScreen), findsNothing);
    await t.tap(row('About LCS'));
    await settle(t);
    await settle(t);
    expect(find.text('Version 9.8.7 (65)'), findsOneWidget);
    expect(find.textContaining('where your folders are'), findsOneWidget);
    await t.tap(find.text('Check for Updates…'));
    await t.tap(find.text('Report a Problem by Email…'));
    await settle(t);
    expect(find.textContaining('write to $macProblemEmail'), findsOneWidget);
    await t.tap(find.text('Report on GitHub…'));
    await settle(t);
    expect(find.textContaining('the report on GitHub'), findsOneWidget);
    await t.tap(find.text('Close'));
    await settle(t);
    await t.tap(row('Quit LCS…'));
    expect(mac.calls, [
      'updates',
      'diagnostics',
      macProblemMail('9.8.7'),
      'diagnostics',
      'https://github.com/rthaines211/spinrack/issues/new',
      'quit',
    ]);
  });

  shellTest('the foot stays in view at the smallest window', (t) async {
    await pump(t);
    t.view.physicalSize = const Size(960, 612);
    await t.pump();
    expect(t.getRect(row('Quit LCS…')).bottom, lessThan(612));
    expect(t.takeException(), isNull);
  });

  shellTest('the arrows go back to an open series and forward again', (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    expect(c.read(macHistoryProvider).back, isEmpty);
    // As a cover in Just in does it.
    c.read(navigationProvider.notifier).go(NavDestination.library);
    c.read(desktopSeriesProvider.notifier).open('1');
    await t.pump();
    await t.tap(row('Unread'));
    await t.pump();
    await t.tap(find.byTooltip('Back (⌘[)'));
    await t.pump();
    expect(c.read(desktopSeriesProvider), '1');
    expect(c.read(libraryFilterProvider).status, 'all');
    await t.tap(find.byTooltip('Back (⌘[)'));
    await t.pump();
    expect(c.read(navigationProvider), NavDestination.server);
    await t.tap(find.byTooltip('Back (⌘[)')); // nowhere to go
    await t.pump();
    expect(c.read(navigationProvider), NavDestination.server);
    await t.tap(find.byTooltip('Forward (⌘])'));
    await t.tap(find.byTooltip('Forward (⌘])'));
    await t.pump();
    expect(c.read(desktopSeriesProvider), isNull);
    expect(c.read(libraryFilterProvider).status, 'unread');
  });

  shellTest('the + makes a collection or a smart list', (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    await t.tap(find.byTooltip('New Collection…'));
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'Horror');
    await t.tap(find.text('Create'));
    await settle(t);
    final made = c.read(collectionsProvider.notifier) as _Collections;
    // The first color no other collection has.
    expect(made.calls, ['create Horror #E57373']);
    await t.tap(find.byTooltip('New Smart List…'));
    await settle(t);
    expect(find.byType(MacSmartListEditor), findsOneWidget);
  });

  shellTest('a collection can be edited or deleted; deleting asks, and has an Undo',
      (t) async {
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    final made = c.read(collectionsProvider.notifier) as _Collections;
    await t.tap(row('Favourites')); // on screen while it goes
    await t.pump();
    Future<void> menu(String item) async {
      await t.tap(row('Favourites'), buttons: kSecondaryButton);
      await settle(t);
      await t.tap(find.text(item));
      await settle(t);
    }

    await menu('Edit…');
    await t.enterText(find.byType(TextField).last, 'Best');
    await t.tap(find.byTooltip('Blue'));
    await t.tap(find.text('Save'));
    await settle(t);
    await menu('Delete…');
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(made.calls, ['edit 7 Best #64B5F6']);
    await menu('Delete…');
    await t.tap(find.text('Delete'));
    await settle(t);
    expect(made.calls, ['edit 7 Best #64B5F6', 'delete 7']);
    expect(c.read(activeCollectionProvider), isNull);
    expect(find.text('Deleted “Favourites”.'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(made.calls.last, 'restore 7');
  });

  /// A row with its dot and its number.
  Finder whole(String label) => find.ancestor(
      of: row(label), matching: find.byType(DragTarget<SeriesDrag>));

  shellTest('a collection says how many of its series are here', (t) async {
    await pump(t);
    await settle(t);
    expect(
        find.descendant(of: whole('Favourites'), matching: find.text('3')),
        findsOneWidget);
  });

  shellTest('a cover dropped on a collection goes in', (t) async {
    await pump(t, nav: NavDestination.library);
    await settle(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    final made = c.read(collectionsProvider.notifier) as _Collections;
    final cover = find.byKey(const ValueKey('series-3'));
    Color? fill() => (t
            .widget<Ink>(find.descendant(
                of: whole('Favourites'), matching: find.byType(Ink)))
            .decoration! as BoxDecoration)
        .color;

    // A click that slips a little still opens it.
    final slip = await t.startGesture(t.getCenter(cover),
        kind: PointerDeviceKind.mouse);
    await slip.moveBy(const Offset(3, 2));
    await slip.up();
    await t.pump();
    expect(c.read(desktopSeriesProvider), '3');
    c.read(desktopSeriesProvider.notifier).close();
    await settle(t);

    final plain = fill();
    final drag = await t.startGesture(t.getCenter(cover),
        kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(20, 0));
    await t.pump();
    await drag.moveTo(t.getCenter(row('Favourites')));
    await t.pump();
    expect(fill(), isNot(plain));
    await drag.up();
    await settle(t);
    expect(fill(), plain);
    expect(made.calls, ['add 7 3']);
    expect(find.text('Added S3 to Favourites.'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    // One it has already.
    final again = await t.startGesture(
        t.getCenter(find.byKey(const ValueKey('series-1'))),
        kind: PointerDeviceKind.mouse);
    await again.moveBy(const Offset(20, 0));
    await again.moveTo(t.getCenter(row('Favourites')));
    await t.pump();
    await again.up();
    await settle(t);
    expect(made.calls, ['add 7 3']);
    expect(find.text('S1 is in Favourites already.'), findsOneWidget);
  });

  shellTest('offline, nothing can be added', (t) async {
    await pump(t, online: false);
    await t.tap(find.byTooltip('New Collection…'));
    await settle(t);
    expect(find.text('Create'), findsNothing);
  });

  shellTest('three smart lists to start with, one click each', (t) async {
    _smart = [];
    addTearDown(() => _smart = null);
    await pump(t);
    final c = ProviderScope.containerOf(t.element(find.byType(DesktopSidebar)));
    for (final s in ['Short and Unread', 'New This Month', 'Long Series']) {
      expect(row(s), findsOneWidget, reason: s);
    }
    await t.tap(row('Short and Unread'));
    await t.pump();
    await t.pump();
    final made = _smart!.single;
    expect([for (final r in made.conditions) '${r.field} ${r.op} ${r.value}'],
        ['status eq unread', 'issue_count lte 6']);
    expect(c.read(librarySmartFilterProvider), 'smart:${made.id}');
    // It is a list now; the other two are still offered.
    expect(row('Short and Unread'), findsOneWidget);
    expect(row('Long Series'), findsOneWidget);
    expect(row('Click one to add it:'), findsOneWidget);

    await t.tap(row('Long Series'), buttons: kSecondaryButton);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Hide These Ideas'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(row('Long Series'), findsNothing);
    expect(row('Short and Unread'), findsOneWidget);
  });

  shellTest('no ideas beside a list of your own', (t) async {
    await pump(t);
    expect(row('Unread Marvel'), findsOneWidget);
    expect(row('Long Series'), findsNothing);
  });

  shellTest('hidden series have a row, and a way back', (t) async {
    _api = _HidingApi();
    addTearDown(() => _api = null);
    await pump(t);
    await t.pump();
    expect(row('Hidden'), findsOneWidget);
    await t.tap(row('Hidden'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Hidden Series'), findsOneWidget);
    expect(find.text('Image, 2012, 54 issues'), findsOneWidget);
    await t.tap(find.text('Show Again').first);
    await t.pump();
    await t.pump();
    expect(_api!.hidden.map((s) => s.id), ['b']);
    expect(find.text('Ads'), findsNothing);
    _api!.off = true;
    await t.tap(find.text('Show Again'));
    await t.pump();
    await t.pump();
    expect(find.text("That didn't work. Try again."), findsOneWidget);
    _api!.off = false;
    await t.tap(find.text('Show Again'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('Nothing is hidden.'), findsOneWidget);
    expect(row('Hidden'), findsNothing);
    await t.tap(find.text('Close'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  });
}

/// The smart lists instead of "Unread Marvel".
List<SmartFilter>? _smart;
_HidingApi? _api;

class _HidingApi extends ApiClient {
  _HidingApi() : super(baseUrl: 'http://t', deviceId: 'd');
  bool off = false;
  List<HiddenSeriesEntry> hidden = const [
    HiddenSeriesEntry(id: 'a', name: 'Ads', issueCount: 1),
    HiddenSeriesEntry(
        id: 'b', name: 'Saga', publisher: 'Image', year: 2012, issueCount: 54),
  ];
  @override
  Future<List<HiddenSeriesEntry>> fetchHiddenSeries() async => hidden;
  @override
  Future<void> setSeriesHidden(List<String> ids, bool hide) async {
    if (off) throw Exception('off');
    hidden = [for (final s in hidden) if (!ids.contains(s.id)) s];
  }
}
