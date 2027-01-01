import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/mac_window.dart';
import '../models/series.dart';
import '../providers/series_selection.dart';

import '../app.dart' show navigatorKey;
import '../config/flavor.dart';
import '../providers/connectivity_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/reader_menu_provider.dart';
import '../providers/mac_history_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_series_page.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mac_sizes.dart';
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
import 'mac_changes.dart';
import 'mac_comic_list.dart';
import 'mac_hidden.dart';
import 'mac_places.dart';
import 'mac_queues.dart';
import 'mac_missing.dart';
import 'mac_details_editor.dart';
import 'mac_smart_list_editor.dart';
import 'mac_help.dart';
import 'mark_with_undo.dart';
import 'match_picker.dart';
import 'open_comic.dart';
import 'quick_open.dart';
import 'series_shelves.dart' show seriesSort, seriesSorts, sortSeriesBy;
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

/// What the View menu changes about the page in front, and what is on now.
class MacLook {
  /// How the shelves can be sorted; [sort] are the ones that are on. Null
  /// [sortBy] dims them: the shelves aren't in front.
  final List<(String key, String label, bool divided)> sorts;
  final Set<String> sort;
  final void Function(String key)? sortBy;

  /// Covers or files, in the series that is open; null without one.
  final bool files;
  final void Function(bool files)? showFiles;

  /// Series as a list instead of covers.
  final bool list;
  final void Function(bool list)? setList;

  final CoverSize covers;
  final void Function(CoverSize)? setCovers;
  final TextSize text;
  final void Function(TextSize)? setText;

  const MacLook({
    this.sorts = const [],
    this.sort = const {},
    this.sortBy,
    this.files = false,
    this.showFiles,
    this.list = false,
    this.setList,
    this.covers = CoverSize.medium,
    this.setCovers,
    this.text = TextSize.normal,
    this.setText,
  });
}

/// What the Mac menus do; [macMenus] only lays them out.
class MacMenuActions {
  final VoidCallback about, checkForUpdates, settings, privacy, licenses, scanCode;
  final VoidCallback addFolder, closeWindow;
  final VoidCallback help, shortcuts, report, getSpinRack;
  /// Null dims them, as [go] and [view]: only over the pages themselves.
  final VoidCallback? toggleSidebar;
  final void Function(NavDestination)? go;

  /// Opens a view of Series: what it lists is the reading status.
  final void Function(String status)? view;

  /// Null dims them: collections and smart lists live on the server.
  final VoidCallback? newCollection, newSmartList;

  /// Null dims it: the server is off.
  final VoidCallback? hiddenSeries, missingDetails, changes, saveTable;

  /// Null dims them: the server is off.
  final VoidCallback? saveHistory, bringPlaces, comicList;

  /// Null dims it: nowhere to go.
  final VoidCallback? back, forward;

  /// Null dims them: the server isn't running or scans already, and only the
  /// pages themselves can be searched or left for another.
  final VoidCallback? scan, find, quickOpen;

  final SeriesActions series;
  final MacLook look;

  /// Null dims it, as the rest of the pages' own.
  final VoidCallback? queues;

  /// The comic in front; null dims all that is about one.
  final ReaderMenu? reader;

  /// What of the Edit menu can act on what has the keyboard.
  final Set<EditItem> edit;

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
    this.toggleSidebar,
    required this.help,
    required this.shortcuts,
    required this.report,
    required this.getSpinRack,
    this.go,
    this.view,
    this.newCollection,
    this.newSmartList,
    this.hiddenSeries,
    this.missingDetails,
    this.changes,
    this.saveTable,
    this.saveHistory,
    this.bringPlaces,
    this.comicList,
    this.back,
    this.forward,
    this.scan,
    this.find,
    this.quickOpen,
    this.series = _noSeries,
    this.look = const MacLook(),
    this.queues,
    this.reader,
    this.edit = const {},
    this.covered = false,
    this.hidden = const {},
  });
}

enum EditItem { undo, redo, cut, copy, paste, selectAll }

const _editIntents = <EditItem, Intent>{
  EditItem.undo: UndoTextIntent(SelectionChangedCause.keyboard),
  EditItem.redo: RedoTextIntent(SelectionChangedCause.keyboard),
  EditItem.cut: CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
  EditItem.copy: CopySelectionTextIntent.copy,
  EditItem.paste: PasteTextIntent(SelectionChangedCause.keyboard),
  EditItem.selectAll: SelectAllTextIntent(SelectionChangedCause.keyboard),
};

const _layoutLabels = {
  'single': 'Single Page',
  'double': 'Two Pages',
  'scroll': 'Continuous',
};

/// The items of the View menu that have a tick now. Flutter's menus have none:
/// `MainFlutterWindow.swift` puts them there as the menu bar opens. An item of
/// a menu in that menu has both names: "Sort By/Name".
List<String> menuTicks(ReaderMenu? reader, [MacLook look = const MacLook()]) => [
      if (look.sortBy != null)
        for (final (key, label, _) in look.sorts)
          if (look.sort.contains(key)) 'Sort By/$label',
      if (look.showFiles != null) look.files ? 'Files' : 'Covers',
      if (look.setList != null && look.list) 'Series as a List',
      if (look.setCovers != null) 'Cover Size/${look.covers.label}',
      if (look.setText != null) 'Text Size/${look.text.label}',
      if (reader != null) ...[
        _layoutLabels[reader.layout]!,
        if (reader.guided) 'Guided View',
      ],
    ];

/// ⌘1–⌘4 stay free for the reader.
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
  (status: 'new_issues', label: 'New Issues', key: LogicalKeyboardKey.digit7),
];

/// The Mac menu bar: LCS (the app menu), File, Edit, View, Go, Series, Comic,
/// Window, Help.
List<PlatformMenuItem> macMenus(MacMenuActions a) {
  List<PlatformMenuItem> provided(List<PlatformProvidedMenuItemType> types) => [
        for (final t in types)
          if (PlatformProvidedMenuItem.hasMenu(t)) PlatformProvidedMenuItem(type: t),
      ];
  List<PlatformMenuItem> group(List<PlatformMenuItem> members) =>
      members.isEmpty ? const [] : [PlatformMenuItemGroup(members: members)];
  final comic = a.reader;
  final rtl = comic?.rtl ?? false;
  // The end page has no zoom, and nothing to bookmark.
  final onPage = comic?.onPage ?? false;
  final look = a.look;
  // Groups of them, with a line between.
  List<PlatformMenuItem> sorts() {
    final out = <List<PlatformMenuItem>>[[]];
    for (final (key, label, divided) in look.sorts) {
      if (divided) out.add([]);
      out.last.add(PlatformMenuItem(
          label: label,
          onSelected: look.sortBy == null ? null : () => look.sortBy!(key)));
    }
    return [for (final g in out) ...group(g)];
  }

  Intent? edit(EditItem i) => a.edit.contains(i) ? _editIntents[i] : null;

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
          label: 'Save Library as a Table…', onSelected: a.saveTable),
      PlatformMenuItem(
          label: 'Save Reading History as a Table…', onSelected: a.saveHistory),
      PlatformMenuItem(
          label: 'Bring Places From Another App…', onSelected: a.bringPlaces),
      PlatformMenuItem(label: 'Open Reading List…', onSelected: a.comicList),
      PlatformMenuItem(
        label: a.covered ? 'Close' : 'Close Window',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyW, meta: true),
        onSelected: a.closeWindow,
      ),
    ]),
    // The menu bar replaces the default one, Edit menu included; these send
    // the text-editing intents to whatever has focus.
    PlatformMenu(label: 'Edit', menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: 'Undo',
          shortcut: const SingleActivator(LogicalKeyboardKey.keyZ, meta: true),
          onSelectedIntent: edit(EditItem.undo),
        ),
        PlatformMenuItem(
          label: 'Redo',
          shortcut:
              const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true),
          onSelectedIntent: edit(EditItem.redo),
        ),
      ]),
      PlatformMenuItem(
        label: 'Cut',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyX, meta: true),
        onSelectedIntent: edit(EditItem.cut),
      ),
      PlatformMenuItem(
        label: 'Copy',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyC, meta: true),
        onSelectedIntent: edit(EditItem.copy),
      ),
      PlatformMenuItem(
        label: 'Paste',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyV, meta: true),
        onSelectedIntent: edit(EditItem.paste),
      ),
      PlatformMenuItem(
        label: 'Select All',
        shortcut: const SingleActivator(LogicalKeyboardKey.keyA, meta: true),
        onSelectedIntent: edit(EditItem.selectAll),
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
      PlatformMenuItemGroup(members: [
        PlatformMenu(label: 'Sort By', menus: sorts()),
        for (final (label, files) in const [('Covers', false), ('Files', true)])
          PlatformMenuItem(
              label: label,
              onSelected: look.showFiles == null
                  ? null
                  : () => look.showFiles!(files)),
        PlatformMenuItem(
            label: 'Series as a List',
            onSelected:
                look.setList == null ? null : () => look.setList!(!look.list)),
        PlatformMenu(label: 'Cover Size', menus: [
          for (final s in CoverSize.values)
            PlatformMenuItem(
                label: s.label,
                onSelected:
                    look.setCovers == null ? null : () => look.setCovers!(s)),
        ]),
        PlatformMenu(label: 'Text Size', menus: [
          for (final s in TextSize.values)
            PlatformMenuItem(
                label: s.label,
                onSelected:
                    look.setText == null ? null : () => look.setText!(s)),
        ]),
      ]),
      PlatformMenuItem(label: 'Reading Queues…', onSelected: a.queues),
      PlatformMenuItem(label: 'Hidden Series…', onSelected: a.hiddenSeries),
      PlatformMenuItem(label: 'Missing Details…', onSelected: a.missingDetails),
      PlatformMenuItem(label: 'Recent Changes…', onSelected: a.changes),
      // Sent to whatever has focus: only the reader handles them.
      PlatformMenuItemGroup(members: [
        for (final r in readerMenuItems.where((r) => r.intent is ReaderLayoutIntent))
          PlatformMenuItem(
              label: r.label,
              shortcut: r.key,
              onSelectedIntent: comic == null ? null : r.intent),
      ]),
      PlatformMenuItem(
        label: 'Guided View',
        shortcut: guidedViewKey,
        onSelectedIntent:
            comic?.canGuide ?? false ? const GuidedViewIntent() : null,
      ),
      PlatformMenuItemGroup(members: [
        for (final r in readerMenuItems.where((r) => r.intent is ReaderZoomIntent))
          PlatformMenuItem(
              label: r.label,
              shortcut: r.key,
              onSelectedIntent: onPage ? r.intent : null),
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
            onSelected: a.go == null ? null : () => a.go!(g.dest),
          ),
      PlatformMenuItemGroup(members: [
        for (final v in _goViews)
          PlatformMenuItem(
            label: v.label,
            shortcut: SingleActivator(v.key, meta: true, alt: true),
            onSelected: a.view == null ? null : () => a.view!(v.status),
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
    PlatformMenu(label: 'Comic', menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: 'Next Page',
          shortcut: SingleActivator(
              rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight),
          onSelectedIntent:
              comic?.canGoOn ?? false ? const ReaderStepIntent(true) : null,
        ),
        PlatformMenuItem(
          label: 'Previous Page',
          shortcut: SingleActivator(
              rtl ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft),
          onSelectedIntent:
              comic?.canGoBack ?? false ? const ReaderStepIntent(false) : null,
        ),
        PlatformMenuItem(
          label: 'Next Issue',
          shortcut: nextIssueKey(rtl: rtl),
          onSelectedIntent:
              comic?.hasNextIssue ?? false ? const NextIssueIntent() : null,
        ),
      ]),
      PlatformMenuItemGroup(members: [
        for (final r in readerMenuItems.where((r) => r.intent is GoToPageIntent))
          PlatformMenuItem(
              label: r.label,
              shortcut: r.key,
              onSelectedIntent: comic == null ? null : r.intent),
        PlatformMenuItem(
          label: 'All Pages…',
          shortcut: allPagesKey,
          onSelectedIntent: comic == null ? null : const AllPagesIntent(),
        ),
        PlatformMenuItem(
          label: comic?.bookmarked ?? false ? 'Remove Bookmark' : 'Bookmark',
          shortcut: bookmarkKey,
          onSelectedIntent: onPage ? const BookmarkIntent() : null,
        ),
        PlatformMenuItem(
          label: 'Rotate Page',
          onSelectedIntent: onPage ? const RotatePageIntent() : null,
        ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: 'Close Comic',
          shortcut: const SingleActivator(LogicalKeyboardKey.escape),
          onSelectedIntent: comic == null ? null : const CloseComicIntent(),
        ),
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
  if (context == null) return;
  _showWindow(ProviderScope.containerOf(context, listen: false));
  open(context);
}

/// LCS can stay in the Dock with its window closed or put away. Its menus work
/// then too, so what they open needs the window back.
void _showWindow(ProviderContainer container) {
  if (macWindowSeen.value) return;
  unawaited(container.read(macServerClientProvider).showWindow());
}

/// Opens the editor for a new smart list.
void _newSmartList() {
  if (_atRoot()) _inFront(editSmartList);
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
  _showWindow(ProviderScope.containerOf(ref.context, listen: false));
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

/// Opens page [d], unless something is over the pages.
void _goTo(WidgetRef ref, NavDestination d) {
  if (!_atRoot()) return;
  // Every series, as in the sidebar: not the series, list or search left open.
  if (d == NavDestination.library) return showSeries(ref);
  ref.read(navigationProvider.notifier).go(d);
}

/// What View changes about the page in front.
MacLook _look(WidgetRef ref, {required bool pages}) {
  final series = ref.watch(navigationProvider) == NavDestination.library;
  final open = ref.watch(desktopSeriesProvider) != null;
  final here = pages && series && LayoutBreakpoint.isDesktop(ref.context);
  return MacLook(
    sorts: seriesSorts(ref),
    sort: seriesSort(ref),
    sortBy: here && !open ? (key) => sortSeriesBy(ref, key) : null,
    files: ref.watch(seriesFilesProvider),
    showFiles:
        here && open ? ref.read(seriesFilesProvider.notifier).show : null,
    list: ref.watch(seriesAsListProvider),
    setList: here && !open ? ref.read(seriesAsListProvider.notifier).set : null,
    covers: ref.watch(coverSizeProvider),
    setCovers: pages ? ref.read(coverSizeProvider.notifier).set : null,
    text: ref.watch(textSizeProvider),
    setText: ref.read(textSizeProvider.notifier).set,
  );
}

/// The menus' real actions.
MacMenuActions macMenuActions(WidgetRef ref, {Set<EditItem> edit = const {}}) {
  final organizes =
      ref.watch(libraryFeaturesProvider) && ref.watch(connectivityProvider);
  // A file panel left open over the window would sit on top of what opens.
  void inFront(void Function(BuildContext) open) {
    ref.read(macServerClientProvider).cancelFilePanel().ignore();
    _inFront(open);
  }

  final canGoBack =
      ref.watch(macHistoryProvider.select((h) => h.back.isNotEmpty));
  final canGoForward =
      ref.watch(macHistoryProvider.select((h) => h.forward.isNotEmpty));
  final pages = atRootRoute.value && ref.watch(macFirstRunProvider) != true;
  final canScan =
      ref.watch(macServerProvider.select((s) => s?.state == 'running')) &&
          ref.watch(scanStatusProvider.select((s) => s.phase)) !=
              ScanPhase.scanning;
  return MacMenuActions(
      checkForUpdates: () => ref.read(macServerClientProvider).checkForUpdates(),
      about: () => inFront(openMacAbout),
      settings: () => inFront(openMacSettings),
      privacy: () => inFront(openMacPrivacy),
      licenses: () => inFront(openMacLicenses),
      scanCode: () => inFront(showScanCode),
      addFolder: () => _inFront(addComicsFolder),
      newCollection: organizes && pages ? () => _atRoot() ? inFront(newCollection) : null : null,
      newSmartList: organizes && pages ? _newSmartList : null,
      hiddenSeries: organizes && pages ? () => inFront(openMacHidden) : null,
      missingDetails: organizes && pages ? () => inFront(openMacMissing) : null,
      changes: organizes && pages ? () => inFront(openMacChanges) : null,
      saveTable: organizes && pages ? () => _inFront(saveLibraryTable) : null,
      saveHistory: organizes && pages ? () => _inFront(saveHistoryTable) : null,
      bringPlaces: organizes && pages ? () => inFront(openMacPlaces) : null,
      comicList: organizes && pages ? () => inFront(openMacComicList) : null,
      back: pages && canGoBack
          ? () => _atRoot() ? ref.read(macHistoryProvider.notifier).back() : null
          : null,
      forward: pages && canGoForward
          ? () =>
              _atRoot() ? ref.read(macHistoryProvider.notifier).forward() : null
          : null,
      scan: canScan ? ref.read(scanStatusProvider.notifier).startScan : null,
      find: pages ? () => _find(ref) : null,
      quickOpen: pages
          ? () {
              if (_atRoot()) inFront((context) => openQuick(context, ref));
            }
          : null,
      series: _seriesActions(ref, serverUp: organizes),
      look: _look(ref, pages: pages),
      queues: pages ? () => inFront(openMacQueues) : null,
      reader: atRootRoute.value ? null : ref.read(readerMenuProvider).value,
      edit: edit,
      covered: !atRootRoute.value,
      // What is in front first: a panel, Settings, a comic. Typed changes in
      // Edit Details are asked about, as with Esc.
      closeWindow: () {
        final nav = navigatorKey.currentState;
        nav?.canPop() ?? false
            ? nav!.maybePop()
            : ref.read(macServerClientProvider).closeWindow();
      },
      help: () => inFront(openMacHelp),
      shortcuts: () => inFront(openMacShortcuts),
      report: () => inFront(openMacReport),
      getSpinRack: () => inFront(openGetSpinRack),
      toggleSidebar: pages
          ? () => ref.read(sidebarVisibleProvider.notifier).toggle()
          : null,
      go: pages ? (d) => _inFront((_) => _goTo(ref, d)) : null,
      view: !pages ? null : (status) {
        if (_atRoot()) _inFront((_) => showSeries(ref, status: status));
      },
      hidden: ref.watch(hiddenDestinationsProvider),
    );
}

/// Opens what the menu bar panel asked for, over whatever the window shows.
void openAsked(WidgetRef ref, MacMenuActions actions, MacPlaceAsked asked) {
  void go(NavDestination d) {
    // The reader and Settings are routes over the page asked for.
    navigatorKey.currentState?.popUntil((r) => r.isFirst);
    _goTo(ref, d);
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
    case 'comic':
      if (asked.id case final path?) unawaited(openComicFile(ref, path));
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

/// A text field lets whatever is around it answer ⌘A in its place, so this hands
/// it back: in the search field ⌘A is for the words in it.
class _ShelfSelectAll extends Action<SelectAllTextIntent> {
  _ShelfSelectAll(this.onShelves);
  final VoidCallback onShelves;

  @override
  Object? invoke(SelectAllTextIntent intent) {
    if (callingAction case final text?) return text.invoke(intent);
    onShelves();
    return null;
  }
}

class _MacMenusState extends ConsumerState<MacMenus> {
  late final StreamSubscription<MacPlaceAsked> _asked;
  late MacMenuActions _actions;
  late final ReaderMenuNotifier _reader = ref.read(readerMenuProvider);
  Set<EditItem> _edit = const {};
  List<String> _ticks = const [];

  /// ⌘A on the shelves. Here, not on them: right after a click in the sidebar
  /// nothing on the page has focus. A text field and a list of files have
  /// their own.
  late final _selectAll = _ShelfSelectAll(() {
    if (_onShelves(context, ref)) {
      ref.read(seriesSelectionProvider.notifier).all([
        for (final s in ref.read(shelfSeriesProvider) ?? const <Series>[]) s.id,
      ]);
    }
  });

  @override
  void initState() {
    super.initState();
    _asked = ref
        .read(macServerClientProvider)
        .asked
        .listen((a) => openAsked(ref, _actions, a));
    atRootRoute.addListener(_onRoute);
    _reader.addListener(_onReader);
    FocusManager.instance.addListener(_onFocus);
  }

  void _onReader() {
    setState(() {});
    _sendTicks();
  }

  void _sendTicks() {
    final ticks = menuTicks(_reader.value, _actions.look);
    if (!widget.useMenuBar || listEquals(ticks, _ticks)) return;
    _ticks = ticks;
    const MethodChannel('app.spinrack/window')
        .invokeMethod<void>('menuTicks', ticks)
        .ignore();
  }

  /// The keyboard went elsewhere: the Edit menu acts on what has it.
  void _onFocus() {
    if (!mounted) return;
    final edit = _editable();
    if (!setEquals(edit, _edit)) setState(() => _edit = edit);
  }

  Set<EditItem> _editable() {
    final at = FocusManager.instance.primaryFocus?.context;
    return {
      if (at != null && at.mounted)
        for (final MapEntry(key: item, value: intent) in _editIntents.entries)
          if (Actions.maybeFind<Intent>(at, intent: intent) case final found?
              when found != _selectAll)
            item,
    };
  }

  /// Something came in front or went: that dims and undims items.
  void _onRoute() => setState(() {});

  @override
  void dispose() {
    _asked.cancel();
    atRootRoute.removeListener(_onRoute);
    _reader.removeListener(_onReader);
    FocusManager.instance.removeListener(_onFocus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // After them: these say whether the shelves are in front.
    final actions = _actions = macMenuActions(ref, edit: {
      ..._edit,
      if (ref.watch(navigationProvider) == NavDestination.library &&
          ref.watch(desktopSeriesProvider) == null &&
          _onShelves(context, ref))
        EditItem.selectAll,
    });
    _sendTicks();

    final shortcuts = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            () => _find(ref),
      },
      child: Actions(
        actions: {SelectAllTextIntent: _selectAll},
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
