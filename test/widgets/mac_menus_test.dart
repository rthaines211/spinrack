import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/reader_menu_provider.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/reader_intents.dart';
import 'package:comic_reader_app/widgets/get_spinrack.dart';
import 'package:comic_reader_app/widgets/mac_actions.dart';
import 'package:comic_reader_app/widgets/mac_help.dart';
import 'package:comic_reader_app/widgets/mac_menus.dart';
import 'package:comic_reader_app/widgets/privacy_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/mac_first_run_fakes.dart';

class _Mac extends FakeMacServer {
  _Mac() : super(macStatus());
  final did = <String>[];
  int cancelled = 0;
  @override
  Future<void> copyDiagnostics({int? series, int? issues, List<String> window = const []}) async => did.add('diagnostics');
  @override
  Future<void> openUrl(String url) async => did.add(url);
  @override
  Future<void> cancelFilePanel() async => cancelled++;
}

class _NoStatus extends MacServerNotifier {
  @override
  MacServerStatus? build() => null;
}

List<NavDestination> _went = [];
int _settings = 0;
List<String> _opened = [];

const ReaderMenu _comic = (
  layout: 'double',
  guided: false,
  canGuide: true,
  canGoOn: true,
  canGoBack: true,
  hasNextIssue: true,
  onPage: true,
  bookmarked: false,
  rtl: false,
);

MacMenuActions _actions(
        {Set<NavDestination> hidden = const {}, ReaderMenu? reader}) =>
    MacMenuActions(
      reader: reader,
      about: () => _opened.add('about'),
      checkForUpdates: () => _opened.add('updates'),
      settings: () => _settings++,
      privacy: () => _opened.add('privacy'),
      licenses: () => _opened.add('licenses'),
      scanCode: () => _opened.add('code'),
      addFolder: () {},
      closeWindow: () {},
      toggleSidebar: () {},
      help: () => _opened.add('help'),
      shortcuts: () => _opened.add('shortcuts'),
      report: () => _opened.add('report'),
      getSpinRack: () => _opened.add('spinrack'),
      go: _went.add,
      view: _opened.add,
      hidden: hidden,
    );

/// Every item in [items], submenus and groups flattened.
Iterable<PlatformMenuItem> _all(List<PlatformMenuItem> items) sync* {
  for (final i in items) {
    yield i;
    if (i is PlatformMenu) yield* _all(i.menus);
    if (i is PlatformMenuItemGroup) yield* _all(i.members);
  }
}

PlatformMenuItem _item(String label,
        [Set<NavDestination> hidden = const {}, ReaderMenu? reader]) =>
    _all(macMenus(_actions(hidden: hidden, reader: reader))).firstWhere((i) => i.label == label);

void main() {
  setUp(() {
    _went = [];
    _settings = 0;
    _opened = [];
  });

  test('menus have the expected titles', () {
    isMac = true;
    addTearDown(() => isMac = false);
    expect(macMenus(_actions()).map((m) => m.label),
        ['LCS', 'File', 'Edit', 'View', 'Go', 'Series', 'Comic', 'Window', 'Help']);
  });

  test('every item of the Help menu opens something', () {
    isMac = true;
    addTearDown(() => isMac = false);
    for (final l in [
      'LCS Help',
      'Keyboard Shortcuts…',
      'Report a Problem…',
      'Get SpinRack…',
    ]) {
      _all([macMenus(_actions()).last]).firstWhere((i) => i.label == l).onSelected!();
    }
    expect(_opened, ['help', 'shortcuts', 'report', 'spinrack']);
  });

  test("the shortcuts panel says the menu bar's own keys", () {
    String keys(String item) {
      final s = _item(item).shortcut! as SingleActivator;
      final signs = {
        LogicalKeyboardKey.bracketLeft: '[',
        LogicalKeyboardKey.bracketRight: ']',
        LogicalKeyboardKey.comma: ',',
      };
      return [
        if (s.control) '⌃',
        if (s.alt) '⌥',
        if (s.shift) '⇧',
        if (s.meta) '⌘',
        signs[s.trigger] ?? s.trigger.keyLabel,
      ].join();
    }

    final said = [
      for (final (_, keys) in macShortcutGroups)
        for (final (key, _) in keys) ...key.split(RegExp(' +'))
    ];
    for (final item in [
      'Back', 'Forward', 'Server', 'Series', 'Toggle Sidebar', 'Add Folder…',
      'Settings…', 'Close Window', 'Quick Open…', 'Scan for New Comics', 'Find',
      'Single Page', 'Two Pages', 'Continuous',
      'Go to Page…', 'Zoom In', 'Zoom Out', 'Actual Size', 'Guided View',
      'All Pages…', 'Bookmark',
    ]) {
      expect(said, contains(keys(item)), reason: item);
    }
    expect(spokenKeys('⌘[  ⌘]'), 'Command Left Bracket, Command Right Bracket');
    expect(spokenKeys('⌃Return'), 'Control Return');
  });

  test('settings is cmd-comma', () {
    final s = _item('Settings…');
    expect(s.shortcut, const SingleActivator(LogicalKeyboardKey.comma, meta: true));
    s.onSelected!();
    expect(_settings, 1);
  });

  test('About, Updates, Privacy, Licenses and the scan code are in the app menu',
      () {
    isMac = true;
    addTearDown(() => isMac = false);
    final app = _all([macMenus(_actions()).first]);
    for (final l in [
      'About LCS',
      'Check for Updates…',
      'Privacy…',
      'Licenses…',
      'Show Scan Code…',
    ]) {
      app.firstWhere((i) => i.label == l).onSelected!();
    }
    expect(_opened, ['about', 'updates', 'privacy', 'licenses', 'code']);
  });

  test('without Inbox, Series keeps its shortcut', () {
    final s = _item('Series', {NavDestination.review}).shortcut!
        as SingleActivator;
    expect((s.trigger, s.meta, s.alt), (LogicalKeyboardKey.digit3, true, true));
  });

  test('go items call go', () {
    _item('Series').onSelected!();
    expect(_went, [NavDestination.library]);
    final s = _item('Server').shortcut! as SingleActivator;
    expect((s.trigger, s.meta, s.alt, s.control, s.shift),
        (LogicalKeyboardKey.digit1, true, true, false, false));
    final go = macMenus(_actions()).firstWhere((m) => m.label == 'Go');
    expect(
        _all([go]).skip(1).where((i) => i is! PlatformMenuItemGroup).map((i) => i.label),
        [
          'Back', 'Forward', 'Quick Open…', 'Server', 'Inbox', 'Series', //
          'In Progress', 'Unread', 'Read', 'New Issues'
        ]);
    _item('Read').onSelected!();
    expect(_opened, contains('completed'));
  });

  test('go items for hidden destinations are left out', () {
    final labels = _all(macMenus(_actions(
            hidden: {NavDestination.review})))
        .map((i) => i.label);
    expect(labels, isNot(contains('Inbox')));
    expect(labels, contains('Series'));
  });

  test('add folder is shift-cmd-O', () {
    expect(_item('Add Folder…').shortcut,
        const SingleActivator(LogicalKeyboardKey.keyO, meta: true, shift: true));
  });

  test('New Collection… and New Smart List… are dimmed without a server', () {
    expect(_item('New Collection…').onSelected, isNull);
    expect(_item('New Smart List…').onSelected, isNull);
  });

  test('back and forward are cmd-brackets, dimmed with nowhere to go', () {
    expect(_item('Back').shortcut,
        const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true));
    expect(_item('Forward').shortcut,
        const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true));
    expect(_item('Back').onSelected, isNull);
  });

  test('close window is cmd-W', () {
    expect(_item('Close Window').shortcut,
        const SingleActivator(LogicalKeyboardKey.keyW, meta: true));
  });

  test('toggle sidebar is ctrl-cmd-S', () {
    expect(_item('Toggle Sidebar').shortcut,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true, control: true));
  });

  Iterable<PlatformMenuItem> menu(String name, ReaderMenu? reader) => _all([
        macMenus(_actions(reader: reader)).firstWhere((m) => m.label == name)
      ]).skip(1).where((i) => i is! PlatformMenuItemGroup);
  bool lit(PlatformMenuItem i) => i.onSelected != null || i.onSelectedIntent != null;

  test('View and Comic have the reader items as intents', () {
    PlatformMenuItem item(String l) => _item(l, const {}, _comic);
    final layout = item('Two Pages');
    expect(layout.shortcut,
        const SingleActivator(LogicalKeyboardKey.digit2, meta: true));
    expect((layout.onSelectedIntent! as ReaderLayoutIntent).layout, 'double');
    expect((item('Single Page').onSelectedIntent! as ReaderLayoutIntent).layout,
        'single');
    expect((item('Continuous').onSelectedIntent! as ReaderLayoutIntent).layout,
        'scroll');
    final go = item('Go to Page…');
    expect(go.shortcut, const SingleActivator(LogicalKeyboardKey.keyG, meta: true));
    expect(go.onSelectedIntent, isA<GoToPageIntent>());
    expect(item('Guided View').shortcut,
        const SingleActivator(LogicalKeyboardKey.digit4, meta: true));
    expect(menu('View', _comic).where(lit).map((i) => i.label), [
      'Toggle Sidebar', 'Single Page', 'Two Pages', 'Continuous', //
      'Guided View', 'Zoom In', 'Zoom Out', 'Actual Size',
    ]);
    expect(menu('Comic', _comic).where(lit).map((i) => i.label), [
      'Next Page', 'Previous Page', 'Next Issue', 'Go to Page…', 'All Pages…', //
      'Bookmark', 'Rotate Page', 'Close Comic',
    ]);
  });

  test('without a comic, all that is about one is dimmed', () {
    expect(menu('View', null).where(lit).map((i) => i.label), ['Toggle Sidebar']);
    expect(menu('Comic', null).where(lit), isEmpty);
    expect(menuTicks(null), isEmpty);
  });

  test('the menus follow the comic', () {
    // The end page of a right-to-left comic, the last of its series.
    const end = (
      layout: 'single',
      guided: true,
      canGuide: true,
      canGoOn: false,
      canGoBack: true,
      hasNextIssue: false,
      onPage: false,
      bookmarked: true,
      rtl: true,
    );
    expect(menu('Comic', end).where(lit).map((i) => i.label),
        ['Previous Page', 'Go to Page…', 'All Pages…', 'Close Comic']);
    final labels = [for (final i in menu('Comic', end)) i.label];
    expect(labels, contains('Remove Bookmark'));
    LogicalKeyboardKey key(String l, ReaderMenu r) =>
        (_item(l, const {}, r).shortcut! as SingleActivator).trigger;
    expect(key('Next Page', end), LogicalKeyboardKey.arrowLeft);
    expect(key('Next Issue', end), LogicalKeyboardKey.arrowLeft);
    expect(key('Next Page', _comic), LogicalKeyboardKey.arrowRight);
    expect(menuTicks(end), ['Single Page', 'Guided View']);
    expect(menuTicks(_comic), ['Two Pages']);
  });

  group('desktop', () {
    setUp(() => isMac = true);
    tearDown(() => isMac = false);

    testWidgets('cmd-F focuses library search', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          isCustomSourceProvider.overrideWithValue(true),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          builder: (context, child) =>
              MacMenus(useMenuBar: false, child: child!),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextField(focusNode: ref.watch(librarySearchFocusProvider)),
            ),
          ),
        ),
      ));
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pump();
      final c = ProviderScope.containerOf(t.element(find.byType(TextField)));
      expect(c.read(navigationProvider), NavDestination.library);
      expect(c.read(librarySearchFocusProvider).hasFocus, isTrue);
    });

    testWidgets('the app menu opens Settings once, Privacy and Licenses',
        (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      late MacMenuActions actions;
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          macServerProvider.overrideWith(_NoStatus.new),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => Consumer(builder: (_, ref, _) {
            actions = macMenuActions(ref);
            return child!;
          }),
          home: const Scaffold(),
        ),
      ));
      actions.settings();
      await t.pumpAndSettle();
      actions.settings();
      await t.pumpAndSettle();
      expect(find.byType(MacSettingsScreen, skipOffstage: false), findsOneWidget);
      actions.closeWindow(); // ⌘W closes Settings, not the window behind it
      await t.pumpAndSettle();
      expect(find.byType(MacSettingsScreen), findsNothing);
      actions.privacy();
      await t.pumpAndSettle();
      actions.privacy(); // again: still one
      await t.pumpAndSettle();
      expect(find.text(macPrivacyPolicyText), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      // In the middle of the window.
      expect(t.getCenter(find.byType(Dialog)).dy, closeTo(300, 1));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text(macPrivacyPolicyText), findsNothing);
      actions.licenses();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Licenses'), findsOneWidget);
      expect(find.byType(LicensePage), findsNothing);
    });

    testWidgets('Settings closes a file panel that is still open', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final mac = _Mac();
      late MacMenuActions actions;
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          macServerClientProvider.overrideWithValue(mac),
          macServerProvider.overrideWith(_NoStatus.new),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => Consumer(builder: (_, ref, _) {
            actions = macMenuActions(ref);
            return child!;
          }),
          home: const Scaffold(),
        ),
      ));
      actions.settings();
      await t.pumpAndSettle();
      expect(mac.cancelled, 1);
      expect(find.byType(MacSettingsScreen), findsOneWidget);
    });

    testWidgets('the menu bar panel opens places in the window', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      const channel = MethodChannel('app.spinrack/server');
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          macServerProvider.overrideWith(_NoStatus.new),
          isCustomSourceProvider.overrideWithValue(true),
          hiddenDestinationsProvider.overrideWithValue(const {}),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) =>
              MacMenus(useMenuBar: false, child: child!),
          home: const Scaffold(body: Text('home')),
        ),
      ));
      final c = ProviderScope.containerOf(t.element(find.text('home')));
      Future<void> ask(Map<String, String> args) async {
        await t.binding.defaultBinaryMessenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall('open', args)),
            (_) {});
        await t.pumpAndSettle();
      }

      await ask({'place': 'settings'});
      expect(find.byType(MacSettingsScreen), findsOneWidget);
      // Over Settings, or a comic: the page asked for comes to the front.
      await ask({'place': 'inbox'});
      expect(find.byType(MacSettingsScreen), findsNothing);
      expect(c.read(navigationProvider), NavDestination.review);
      await ask({'place': 'series', 'id': 's1'});
      expect(c.read(navigationProvider), NavDestination.library);
      expect(c.read(desktopSeriesProvider), 's1');
    });

    testWidgets('the Help menu opens its panels', (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final mac = _Mac();
      late MacMenuActions actions;
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          macServerClientProvider.overrideWithValue(mac),
          macServerProvider.overrideWith(_NoStatus.new),
          macScanProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) => Consumer(builder: (_, ref, _) {
            actions = macMenuActions(ref);
            return child!;
          }),
          home: const Scaffold(),
        ),
      ));
      Future<void> close() async {
        await t.tap(find.text('Close'));
        await t.pumpAndSettle();
      }

      actions.help();
      await t.pumpAndSettle();
      actions.help(); // again: still one
      await t.pumpAndSettle();
      expect(find.text('LCS Help'), findsOneWidget);
      await t.tap(find.text('More on GitHub'));
      expect(mac.did, [macReadmeUrl]);
      await t.tap(find.text('Show Code…'));
      await t.pumpAndSettle();
      expect(find.text('Connect your iPad or iPhone'), findsOneWidget);
      navigatorKey.currentState!.pop();
      await t.pumpAndSettle();
      await close();

      actions.shortcuts();
      await t.pumpAndSettle();
      expect(find.text('⌃Return'), findsNWidgets(2)); // Series, a comic
      await close();

      mac.did.clear();
      actions.report();
      await t.pumpAndSettle();
      expect(mac.did, isEmpty); // nothing before it's asked
      expect(find.textContaining('Reports on GitHub are public'), findsOneWidget);
      await t.tap(find.text('Copy and Open GitHub'));
      await t.pumpAndSettle();
      expect(mac.did, ['diagnostics', macProblemUrl]);
      expect(find.textContaining('are on the clipboard'), findsOneWidget);
      await t.tap(find.text('No GitHub account?'));
      expect(mac.did.last, macSupportUrl);
      await close();

      actions.getSpinRack();
      await t.pumpAndSettle();
      expect(find.byType(GetSpinRack), findsOneWidget);
      await t.tap(find.text('I Have It'));
      await t.pumpAndSettle();
      expect(find.byType(GetSpinRack), findsNothing);
      expect(find.text('Connect your iPad or iPhone'), findsOneWidget);
    });

    testWidgets('cmd-F does nothing over a pushed route', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(ProviderScope(
        overrides: [
          isCustomSourceProvider.overrideWithValue(true),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) =>
              MacMenus(useMenuBar: false, child: child!),
          home: const Scaffold(),
        ),
      ));
      navigatorKey.currentState!.push(MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('reader'))));
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyF);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pump();
      final c = ProviderScope.containerOf(t.element(find.text('reader')));
      expect(c.read(navigationProvider), isNot(NavDestination.library));
    });
  });
}
