import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../models/series.dart';
import '../providers/series_selection.dart';

import '../app.dart' show navigatorKey;
import '../config/flavor.dart';
import '../providers/connectivity_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/mac_history_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_series_page.dart';
import '../providers/mac_server_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/source_provider.dart';
import '../providers/scan_status_provider.dart';
import '../services/mac_server.dart';
import '../services/reader_intents.dart';
import 'connect_device.dart';
import 'connectivity_overlay.dart' show atRootRoute;
import 'desktop_series_detail.dart' show openSeriesIssue, resumeIssueOf;
import 'desktop_sidebar.dart';
import 'mac_actions.dart';
import 'mac_hidden.dart';
import 'mac_details_editor.dart';
import 'mac_smart_list_editor.dart';
import 'mac_help.dart';
import 'mark_with_undo.dart';
import 'match_picker.dart';
import 'quick_open.dart';
import 'swipe_back.dart';

/// The Series menu: what can be done to the series that is open. Null dims an
/// item.
typedef SeriesActions = ({
  VoidCallback? read,
  VoidCallback? markRead,
  VoidCallback? markUnread,
  VoidCallback? match,
  VoidCallback? details,
  VoidCallback? finder,

  /// "Change Match…" for one that has a match.
  String matchLabel,
});

const SeriesActions _noSeries = (
  read: null,
  markRead: null,
  markUnread: null,
  match: null,
  details: null,
  finder: null,
  matchLabel: 'Find a Match…',
);

/// What the Mac menus do; [macMenus] only lays them out.
class MacMenuActions {
  final VoidCallback about, checkForUpdates, settings, privacy, licenses, scanCode;
  final VoidCallback addFolder, closeWindow, toggleSidebar;
  final VoidCallback help, shortcuts, report, getSpinRack;
  final void Function(NavDestination) go;

  /// Opens a view of Series: what it lists is the reading status.
  final void Function(String status) view;

  /// Null dims them: collections and smart lists live on the server.
  final VoidCallback? newCollection, newSmartList;

  /// Null dims it: the server is off.
  final VoidCallback? hiddenSeries;

  /// Null dims it: nowhere to go.
  final VoidCallback? back, forward;

  /// Null dims them: the server isn't running or scans already, and only the
  /// pages themselves can be searched or left for another.
  final VoidCallback? scan, find, quickOpen;

  final SeriesActions series;

  /// A panel, Settings or a comic is in front: ⌘W closes that.
  final bool covered;

  /// Go items for these are left out.
  final Set<NavDestination> hidden;

  const MacMenuActions({
    required this.about,
    required this.checkForUpdates,
    required this.settings,
    required this.privacy,
    required this.licenses,
    required this.scanCode,
    required this.addFolder,
    required this.closeWindow,
    required this.toggleSidebar,
    required this.help,
    required this.shortcuts,
    required this.report,
    required this.getSpinRack,
    required this.go,
    required this.view,
    this.newCollection,
    this.newSmartList,
    this.hiddenSeries,
    this.back,
    this.forward,
    this.scan,
    this.find,
    this.quickOpen,
    this.series = _noSeries,
    this.covered = false,
    this.hidden = const {},
  });
}

/// ⌘1–⌘3 stay free for the reader's layouts.
const _goItems = [
  (dest: NavDestination.server, label: 'Server', key: LogicalKeyboardKey.digit1),
  (dest: NavDestination.review, label: 'Inbox', key: LogicalKeyboardKey.digit2),
  (dest: NavDestination.library, label: 'Series', key: LogicalKeyboardKey.digit3),
];

/// The views of Series.
const _goViews = [
  (status: 'in_progress', label: 'In Progress', key: LogicalKeyboardKey.digit4),
  (status: 'unread', label: 'Unread', key: LogicalKeyboardKey.digit5),
  (status: 'completed', label: 'Read', key: LogicalKeyboardKey.digit6),
];

/// The Mac menu bar: LCS (the app menu), File, Edit, View, Go, Series, Window,
/// Help.
List<PlatformMenuItem> macMenus(MacMenuActions a) {
  List<PlatformMenuItem> provided(List<PlatformProvidedMenuItemType> types) => [
        for (final t in types)
          if (PlatformProvidedMenuItem.hasMenu(t)) PlatformProvidedMenuItem(type: t),
      ];
  List<PlatformMenuItem> group(List<PlatformMenuItem> members) =>
      members.isEmpty ? const [] : [PlatformMenuItemGroup(members: members)];

  return [
    PlatformMenu(label: appName, menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: 'About $appName', onSelected: a.about),
        PlatformMenuItem(
            label: 'Check for Updates…', onSelected: a.checkForUpdates),
        PlatformMenuItem(label: 'Privacy…', onSelected: a.privacy),
        PlatformMenuItem(label: 'Licenses…', onSelected: a.licenses),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: 'Show Scan Code…', onSelected: a.scanCode),
        PlatformMenuItem(
          label: 'Settings…',
          shortcut: const SingleActivator(LogicalKeyboardKey.comma, meta: true),
          onSelected: a.settings,
        ),
      ]),
      ...group(provided([PlatformProvidedMenuItemType.servicesSubmenu])),
      ...group(provided([
        PlatformProvidedMenuItemType.hide,
        PlatformProvidedMenuItemType.hideOtherApplications,
        PlatformProvidedMenuItemType.showAllApplications,
      ])),
      ...group(provided([PlatformProvidedMenuItemType.quit])),
    ]),
    PlatformMenu(label: 'File', menus: [
      PlatformMenuItem(
        label: 'Add Folder…',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyO, meta: true, shift: true),
        onSelected: a.addFolder,
      ),
      PlatformMenuItem(label: 'New Collection…', onSelected: a.newCollection),
      PlatformMenuItem(label: 'New Smart List…', onSelected: a.newSmartList),
      PlatformMenuItem(
        label: 'Scan for New Comics',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyR, meta: true),
        onSelected: a.scan,
      ),
      PlatformMenuItem(
        label: a.covered ? 'Close' : 'Close Window',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyW, meta: true),
        onSelected: a.closeWindow,
      ),
    ]),
    // The menu bar replaces the default one, Edit menu included; these send
    // the text-editing intents to whatever has focus.
    PlatformMenu(label: 'Edit', menus: [
      const PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: 'Undo',
          shortcut: SingleActivator(LogicalKeyboardKey.keyZ, meta: true),
          onSelectedIntent: UndoTextIntent(SelectionChangedCause.keyboard),
        ),
        PlatformMenuItem(
          label: 'Redo',
          shortcut:
              SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true),
          onSelectedIntent: RedoTextIntent(SelectionChangedCause.keyboard),
        ),
      ]),
      const PlatformMenuItem(
        label: 'Cut',
        shortcut: SingleActivator(LogicalKeyboardKey.keyX, meta: true),
        onSelectedIntent: CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
      ),
      const PlatformMenuItem(
        label: 'Copy',
        shortcut: SingleActivator(LogicalKeyboardKey.keyC, meta: true),
        onSelectedIntent: CopySelectionTextIntent.copy,
      ),
      const PlatformMenuItem(
        label: 'Paste',
        shortcut: SingleActivator(LogicalKeyboardKey.keyV, meta: true),
        onSelectedIntent: PasteTextIntent(SelectionChangedCause.keyboard),
      ),
      const PlatformMenuItem(
        label: 'Select All',
        shortcut: SingleActivator(LogicalKeyboardKey.keyA, meta: true),
        onSelectedIntent: SelectAllTextIntent(SelectionChangedCause.keyboard),
      ),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: 'Find',
          shortcut: const SingleActivator(LogicalKeyboardKey.keyF, meta: true),
          onSelected: a.find,
        ),
      ]),
    ]),
    PlatformMenu(label: 'View', menus: [
      PlatformMenuItem(
        label: 'Toggle Sidebar',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyS, meta: true, control: true),
        onSelected: a.toggleSidebar,
      ),
      PlatformMenuItem(label: 'Hidden Series…', onSelected: a.hiddenSeries),
      // Sent to whatever has focus: only the reader handles them.
      PlatformMenuItemGroup(members: [
        for (final r in readerMenuItems)
          PlatformMenuItem(
              label: r.label, shortcut: r.key, onSelectedIntent: r.intent),
      ]),
      ...group(provided([PlatformProvidedMenuItemType.toggleFullScreen])),
    ]),
    PlatformMenu(label: 'Go', menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: 'Back',
          shortcut: const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true),
          onSelected: a.back,
        ),
        PlatformMenuItem(
          label: 'Forward',
          shortcut: const SingleActivator(LogicalKeyboardKey.bracketRight, meta: true),
          onSelected: a.forward,
        ),
        PlatformMenuItem(
          label: 'Quick Open…',
          shortcut: const SingleActivator(LogicalKeyboardKey.keyK, meta: true),
          onSelected: a.quickOpen,
        ),
      ]),
      for (final g in _goItems)
        if (!a.hidden.contains(g.dest))
          PlatformMenuItem(
            label: g.label,
            shortcut: SingleActivator(g.key, meta: true, alt: true),
            onSelected: () => a.go(g.dest),
          ),
      PlatformMenuItemGroup(members: [
        for (final v in _goViews)
          PlatformMenuItem(
            label: v.label,
            shortcut: SingleActivator(v.key, meta: true, alt: true),
            onSelected: () => a.view(v.status),
          ),
      ]),
    ]),
    PlatformMenu(label: 'Series', menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: 'Read', onSelected: a.series.read),
        PlatformMenuItem(label: 'Mark as Read', onSelected: a.series.markRead),
        PlatformMenuItem(
            label: 'Mark as Unread', onSelected: a.series.markUnread),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
            label: a.series.matchLabel, onSelected: a.series.match),
        PlatformMenuItem(label: 'Edit Details…', onSelected: a.series.details),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: 'Show in Finder', onSelected: a.series.finder),
      ]),
    ]),
    PlatformMenu(label: 'Window', menus: [
      ...provided([
        PlatformProvidedMenuItemType.minimizeWindow,
        PlatformProvidedMenuItemType.zoomWindow,
      ]),
      ...group(provided([PlatformProvidedMenuItemType.arrangeWindowsInFront])),
    ]),
    // macOS adds its search field to a menu with this name.
    PlatformMenu(label: 'Help', menus: [
      PlatformMenuItem(
        label: '$appName Help',
        shortcut: const SingleActivator(LogicalKeyboardKey.slash, meta: true, shift: true),
        onSelected: a.help,
      ),
      PlatformMenuItem(label: 'Keyboard Shortcuts…', onSelected: a.shortcuts),
      PlatformMenuItem(label: 'Report a Problem…', onSelected: a.report),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: 'Get SpinRack…', onSelected: a.getSpinRack),
      ]),
    ]),
  ];
}

// Only from the root screens: switching the stack under a pushed route
// (the reader, Settings) would steal that route's keyboard focus.
bool _atRoot() => navigatorKey.currentState?.canPop() != true;

/// Whether the shelves of Series are in front.
bool _onShelves(BuildContext context, WidgetRef ref) =>
    _atRoot() &&
    LayoutBreakpoint.isDesktop(context) &&
    ref.read(navigationProvider) == NavDestination.library &&
    ref.read(desktopSeriesProvider) == null;

/// Runs [open] on whatever is in front.
void _inFront(void Function(BuildContext) open) {
  final context = navigatorKey.currentContext;
  if (context != null) open(context);
}

/// Opens the editor for a new smart list.
void _newSmartList() {
  final context = navigatorKey.currentContext;
  if (context != null && _atRoot()) editSmartList(context);
}

/// What the Series menu does to the series that is open, with nothing over it.
SeriesActions _seriesActions(WidgetRef ref, {required bool serverUp}) {
  final id = ref.watch(desktopSeriesProvider);
  if (id == null ||
      !atRootRoute.value ||
      !LayoutBreakpoint.isDesktop(ref.context) ||
      ref.watch(navigationProvider) != NavDestination.library) {
    return _noSeries;
  }
  // Only what dims an item: the rest is read when one is chosen.
  final about = ref.watch(seriesDetailProvider(id).select((d) => switch (d.value) {
        final d? => (
            any: d.issues.isNotEmpty,
            read: d.issues.every((i) => i.status == 'completed'),
            unread: d.issues.every((i) => i.status == 'unread'),
            status: d.enrichmentStatus,
            folder: d.folderPath,
          ),
        null => null,
      }));
  if (about == null) return _noSeries;
  VoidCallback on(void Function(BuildContext, SeriesDetail) act) => () {
        final d = ref.read(seriesDetailProvider(id)).value;
        if (d != null && _atRoot()) _inFront((context) => act(context, d));
      };
  void mark(BuildContext context, SeriesDetail d, bool read) => markWithUndo(
      ProviderScope.containerOf(context, listen: false),
      ScaffoldMessenger.maybeOf(context),
      d.issues,
      read: read,
      name: d.name);
  return (
    read: about.any
        ? on((context, d) => openSeriesIssue(context, d, resumeIssueOf(d)!))
        : null,
    markRead: about.any && !about.read ? on((c, d) => mark(c, d, true)) : null,
    markUnread:
        about.any && !about.unread ? on((c, d) => mark(c, d, false)) : null,
    match: serverUp
        ? on((context, d) => showMatchPanel(context,
            seriesId: d.id, name: d.name, issueCount: d.issueCount))
        : null,
    details: serverUp ? on(showSeriesEditor) : null,
    finder: about.folder.isNotEmpty &&
            ref.watch(activeSourceProvider
                .select((s) => s.baseUrl.startsWith('http://127.0.0.1:')))
        ? on((_, d) =>
            ref.read(macServerClientProvider).revealInFinder(d.folderPath))
        : null,
    matchLabel: matchLabel(about.status),
  );
}

/// Puts the cursor in the open series' search, or else opens Series and puts it
/// in its search.
void _find(WidgetRef ref) {
  if (!_atRoot()) return;
  if (ref.read(navigationProvider) == NavDestination.library &&
      ref.read(desktopSeriesProvider) != null &&
      LayoutBreakpoint.isDesktop(ref.context)) {
    ref.read(seriesFindFocusProvider).requestFocus();
    return;
  }
  // Series itself, not the series left open in it.
  ref.read(desktopSeriesProvider.notifier).close();
  ref.read(navigationProvider.notifier).go(NavDestination.library);
  WidgetsBinding.instance.addPostFrameCallback(
      (_) => ref.read(librarySearchFocusProvider).requestFocus());
  // Already on Series, go() rebuilds nothing: make sure a frame comes.
  WidgetsBinding.instance.ensureVisualUpdate();
}

/// The menus' real actions.
MacMenuActions macMenuActions(WidgetRef ref) {
  final organizes =
      ref.watch(libraryFeaturesProvider) && ref.watch(connectivityProvider);
  final pages = atRootRoute.value && ref.watch(macFirstRunProvider) != true;
  final canScan =
      ref.watch(macServerProvider.select((s) => s?.state == 'running')) &&
          ref.watch(scanStatusProvider.select((s) => s.phase)) !=
              ScanPhase.scanning;
  return MacMenuActions(
      checkForUpdates: () => ref.read(macServerClientProvider).checkForUpdates(),
      about: () => _inFront(openMacAbout),
      settings: () => _inFront(openMacSettings),
      privacy: () => _inFront(openMacPrivacy),
      licenses: () => _inFront(openMacLicenses),
      scanCode: () => _inFront(showScanCode),
      addFolder: () => _inFront(addComicsFolder),
      newCollection: organizes ? () => _atRoot() ? _inFront(newCollection) : null : null,
      newSmartList: organizes ? _newSmartList : null,
      hiddenSeries: organizes ? () => _inFront(openMacHidden) : null,
      back: ref.watch(macHistoryProvider.select((h) => h.back.isNotEmpty))
          ? () => _atRoot() ? ref.read(macHistoryProvider.notifier).back() : null
          : null,
      forward: ref.watch(macHistoryProvider.select((h) => h.forward.isNotEmpty))
          ? () =>
              _atRoot() ? ref.read(macHistoryProvider.notifier).forward() : null
          : null,
      scan: canScan ? ref.read(scanStatusProvider.notifier).startScan : null,
      find: pages ? () => _find(ref) : null,
      quickOpen: pages
          ? () {
              if (_atRoot()) _inFront((context) => openQuick(context, ref));
            }
          : null,
      series: _seriesActions(ref, serverUp: organizes),
      covered: !atRootRoute.value,
      // What is in front first: a panel, Settings, a comic. Typed changes in
      // Edit Details are asked about, as with Esc.
      closeWindow: () {
        final nav = navigatorKey.currentState;
        nav?.canPop() ?? false
            ? nav!.maybePop()
            : ref.read(macServerClientProvider).closeWindow();
      },
      help: () => _inFront(openMacHelp),
      shortcuts: () => _inFront(openMacShortcuts),
      report: () => _inFront(openMacReport),
      getSpinRack: () => _inFront(openGetSpinRack),
      toggleSidebar: () => ref.read(sidebarVisibleProvider.notifier).toggle(),
      go: (d) {
        if (_atRoot()) {
          // Series itself, not the series left open in it.
          if (d == NavDestination.library) {
            ref.read(desktopSeriesProvider.notifier).close();
          }
          ref.read(navigationProvider.notifier).go(d);
        }
      },
      view: (status) {
        if (_atRoot()) showSeries(ref, status: status);
      },
      hidden: ref.watch(hiddenDestinationsProvider),
    );
}

/// Opens what the menu bar panel asked for, over whatever the window shows.
void openAsked(WidgetRef ref, MacMenuActions actions, MacPlaceAsked asked) {
  void go(NavDestination d) {
    // The reader and Settings are routes over the page asked for.
    navigatorKey.currentState?.popUntil((r) => r.isFirst);
    actions.go(d);
  }

  switch (asked.place) {
    case 'server':
      go(NavDestination.server);
    case 'settings':
      actions.settings();
    case 'about':
      actions.about();
    case 'inbox':
      // Hidden while matching is off.
      go(actions.hidden.contains(NavDestination.review)
          ? NavDestination.server
          : NavDestination.review);
    case 'series':
      go(NavDestination.library);
      if (asked.id case final id?) {
        ref.read(desktopSeriesProvider.notifier).open(id);
      }
    case 'scan':
      // The window follows it, and syncs once it's done.
      ref.read(scanStatusProvider.notifier).watchIfBusy();
  }
}

/// Puts [macMenus] in the menu bar and handles ⌘F (open Series, focus its
/// search) for whatever is on screen.
class MacMenus extends ConsumerStatefulWidget {
  final Widget child;

  /// Off under test, so no platform channel is touched.
  final bool useMenuBar;

  const MacMenus({super.key, required this.child, this.useMenuBar = true});

  @override
  ConsumerState<MacMenus> createState() => _MacMenusState();
}

class _MacMenusState extends ConsumerState<MacMenus> {
  late final StreamSubscription<MacPlaceAsked> _asked;
  late MacMenuActions _actions;

  @override
  void initState() {
    super.initState();
    _asked = ref
        .read(macServerClientProvider)
        .asked
        .listen((a) => openAsked(ref, _actions, a));
    atRootRoute.addListener(_onRoute);
  }

  /// Something came in front or went: that dims and undims items.
  void _onRoute() => setState(() {});

  @override
  void dispose() {
    _asked.cancel();
    atRootRoute.removeListener(_onRoute);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final actions = _actions = macMenuActions(ref);

    final shortcuts = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            () => _find(ref),
      },
      child: Actions(
        // Here, not on the shelves: right after a click in the sidebar nothing
        // on the page has focus. A text field and a list of files have their
        // own.
        actions: {
          SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
              onInvoke: (_) {
            if (_onShelves(context, ref)) {
              ref.read(seriesSelectionProvider.notifier).all([
                for (final s in ref.read(shelfSeriesProvider) ?? const <Series>[])
                  s.id,
              ]);
            }
            return null;
          }),
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is! KeyDownEvent ||
                event.logicalKey != LogicalKeyboardKey.escape ||
                !_onShelves(context, ref) ||
                ref.read(seriesSelectionProvider).isEmpty) {
              return KeyEventResult.ignored;
            }
            ref.read(seriesSelectionProvider.notifier).clear();
            return KeyEventResult.handled;
          },
          child: SwipeBack(
            onBack: () => _actions.back?.call(),
            onForward: () => _actions.forward?.call(),
            child: widget.child,
          ),
        ),
      ),
    );
    return widget.useMenuBar
        ? PlatformMenuBar(menus: macMenus(actions), child: shortcuts)
        : shortcuts;
  }
}
