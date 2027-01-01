import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/layout_breakpoint.dart';
import '../config/list_colors.dart';
import '../config/shop_colors.dart';
import '../models/collection.dart';
import '../models/smart_filter.dart';
import '../providers/accent_provider.dart';
import '../providers/collection_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/hidden_series_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_history_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../providers/smart_filter_provider.dart';
import '../services/mac_server.dart';
import 'connect_device.dart';
import 'cut_text.dart';
import 'lcs_mark.dart';
import 'lend_collection.dart';
import 'mac_actions.dart';
import 'mac_hidden.dart';
import 'mac_smart_list_editor.dart';
import 'mark_with_undo.dart';
import 'series_drag.dart';
import 'series_menu.dart';
import 'series_shelves.dart' show seriesViewTitle;
import 'shop_dialog.dart';
import 'shop_parts.dart';

bool _needsFixing(MacServerStatus s) =>
    s.problem != null ||
    s.folders.any((f) => !f.online) ||
    (!s.isUp && s.detail.isNotEmpty);

/// What VoiceOver says of the Server row beside its name.
String _serverWords(MacServerStatus s) =>
    [s.state, if (_needsFixing(s)) 'needs attention'].join(', ');

/// The Server row's mark: green while serving, amber when something needs
/// fixing, grey when stopped. [_ServerMark] gives each a shape too.
Color macServerColor(MacServerStatus s) {
  return _needsFixing(s)
      ? AppTheme.amber
      : s.isUp
          ? AppTheme.green
          : ShopColors.onSideDim;
}

const _sidebarPref = 'mac_sidebar';

/// Whether the whole sidebar shows, or only the slim [DesktopRail].
class SidebarVisibleNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_sidebarPref) ?? true;

  void toggle() {
    state = !state;
    ref.read(sharedPrefsProvider).setBool(_sidebarPref, state);
  }
}

final sidebarVisibleProvider =
    NotifierProvider<SidebarVisibleNotifier, bool>(SidebarVisibleNotifier.new);

/// With words of the normal size.
const desktopSidebarWidth = 196.0;

double _sidebarWidth(BuildContext context) =>
    grown(context, desktopSidebarWidth);

/// How wide the ink at the window's left is, sidebar or rail, once it has
/// stopped moving ([macInkWidth]).
double macSidebarWidth(BuildContext context, WidgetRef ref) =>
    LayoutBreakpoint.isDesktop(context) && ref.watch(sidebarVisibleProvider)
        ? _sidebarWidth(context)
        : DesktopRail.width;

/// How wide the ink is right now: between the two while one turns into the
/// other. Null when it isn't on screen.
final macInkWidth = ValueNotifier<double?>(null);

/// The ink at the Mac window's left: the sidebar, or the slim rail when it is
/// hidden or the window is narrow. One slides and fades into the other.
class DesktopSide extends ConsumerStatefulWidget {
  const DesktopSide({super.key});

  static const slide = Duration(milliseconds: 220);

  @override
  ConsumerState<DesktopSide> createState() => _DesktopSideState();
}

class _DesktopSideState extends ConsumerState<DesktopSide>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(vsync: this, duration: DesktopSide.slide)
    ..addListener(_tick);
  late final _eased = CurvedAnimation(
      parent: _open, curve: Curves.easeInOutCubic);
  bool? _wide;

  double get _width =>
      DesktopRail.width +
      (_sidebarWidth(context) - DesktopRail.width) * _eased.value;

  void _tick() {
    setState(() {});
    macInkWidth.value = _width;
  }

  void _show(bool wide) {
    if (_wide == wide) return;
    final first = _wide == null;
    _wide = wide;
    if (first || MediaQuery.disableAnimationsOf(context)) {
      // Not while building: the title bar listens.
      _open.removeListener(_tick);
      _open.value = wide ? 1 : 0;
      _open.addListener(_tick);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) macInkWidth.value = _width;
      });
    } else {
      wide ? _open.forward() : _open.reverse();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another text size makes the sidebar wider: the title bar follows.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _wide != null) macInkWidth.value = _width;
    });
  }

  @override
  void dispose() {
    _open.dispose();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => macInkWidth.value = null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide =
        ref.watch(sidebarVisibleProvider) && LayoutBreakpoint.isDesktop(context);
    _show(wide);
    final still = _open.value == 0 || _open.value == 1;
    Widget layer(Widget child, double width, bool on, double opacity) =>
        Positioned(
          key: ValueKey(child.runtimeType),
          left: 0,
          top: 0,
          bottom: 0,
          width: width,
          child: ExcludeFocus(
            excluding: !on,
            child: ExcludeSemantics(
              excluding: !on,
              child: IgnorePointer(
                ignoring: !on,
                child: Opacity(
                  opacity: opacity,
                  child:
                      Material(type: MaterialType.transparency, child: child),
                ),
              ),
            ),
          ),
        );
    // The first half fades one out, the second the other in: labels and icons
    // never show through each other.
    final t = _eased.value;
    return SizedBox(
      width: _width,
      child: Material(
        color: ShopColors.watch(ref, context).side,
        child: ClipRect(
          child: Stack(children: [
            if (!still || !wide)
              layer(const DesktopRail(), DesktopRail.width, !wide,
                  (1 - 2 * t).clamp(0, 1)),
            if (!still || wide)
              layer(const DesktopSidebar(), _sidebarWidth(context), wide,
                  (2 * t - 1).clamp(0, 1)),
          ]),
        ),
      ),
    );
  }
}

/// What the sidebar's foot and the rail's both hold. These are in the menu bar
/// too, where a Mac expects them, but nothing in the window says so.
List<({IconData icon, String label, VoidCallback open})> _foot(
        BuildContext context, WidgetRef ref) =>
    [
      (
        icon: Icons.qr_code_2_rounded,
        // Short: "Connect iPad or iPhone" is cut off at the sidebar's width.
        label: 'iPad and iPhone',
        open: () => showScanCode(context)
      ),
      (
        icon: Icons.settings_outlined,
        label: 'Settings',
        open: () => openMacSettings(context)
      ),
      (
        icon: Icons.info_outline_rounded,
        label: 'About $appName',
        open: () => openMacAbout(context)
      ),
      (
        icon: Icons.power_settings_new_rounded,
        label: 'Quit $appName…',
        open: () => ref.read(macServerClientProvider).quit()
      ),
    ];

/// The back and forward arrows.
class _Arrows extends ConsumerWidget {
  const _Arrows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(macHistoryProvider);
    final go = ref.read(macHistoryProvider.notifier);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _SideIcon(
        icon: Icons.arrow_back_ios_new_rounded,
        label: 'Back',
        shortcut: '⌘[',
        size: 14,
        onTap: history.back.isEmpty ? null : go.back,
      ),
      _SideIcon(
        icon: Icons.arrow_forward_ios_rounded,
        label: 'Forward',
        shortcut: '⌘]',
        size: 14,
        onTap: history.forward.isEmpty ? null : go.forward,
      ),
    ]);
  }
}

class _Toggle extends ConsumerWidget {
  const _Toggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _SideIcon(
        icon: Icons.view_sidebar_outlined,
        label: ref.watch(sidebarVisibleProvider)
            ? 'Hide Sidebar'
            : 'Show Sidebar',
        shortcut: '⌃⌘S',
        size: 17,
        flip: true,
        onTap: ref.read(sidebarVisibleProvider.notifier).toggle,
      );
}

/// The Mac window's sidebar, ink in both themes: the arrows, the server (with
/// its state), the Inbox, Series and its views, collections and smart lists,
/// and a foot that never scrolls.
class DesktopSidebar extends ConsumerWidget {
  const DesktopSidebar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final current = ref.watch(navigationProvider);
    final online = ref.watch(connectivityProvider);
    // The lists are the ones last known while the server is off.
    final listsLive = online && ref.watch(macServerUpProvider);
    final hidden = {
      ...ref.watch(hiddenDestinationsProvider),
      if (!online) ...onlineOnlyDestinations,
    };
    final features = ref.watch(libraryFeaturesProvider);
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    final collections = features
        ? ref.watch(collectionsProvider).value ?? const <Collection>[]
        : const <Collection>[];
    final smartLists = features
        ? ref.watch(smartFilterListProvider).value ?? const <SmartFilter>[]
        : const <SmartFilter>[];
    final all = ref.watch(allSeriesProvider);
    final known = {for (final s in all) s.id};

    // Which view of Series is on, so exactly one row is selected.
    final inSeries = current == NavDestination.library;
    final smart = ref.watch(librarySmartFilterProvider);
    final collection = ref.watch(activeCollectionProvider);
    final status = ref.watch(libraryFilterProvider.select((f) => f.status));
    final plain = inSeries && smart == 'all' && collection == null;

    void tap(VoidCallback go) {
      HapticFeedback.selectionClick();
      go();
    }

    String seriesCount(int n) => n == 1 ? '1 series' : '$n series';
    Widget view(IconData icon, String label, String value, int count) => _Row(
          icon: icon,
          label: label,
          says: seriesCount(count),
          selected: plain && status == value,
          count: count,
          onTap: () => tap(() => showSeries(ref, status: value)),
        );

    // Ink, not Container: the colour goes on the Material, so the rows'
    // InkWell hover and focus highlights show above it.
    return Ink(
      width: _sidebarWidth(context),
      color: c.side,
      child: Column(children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(10, 2, 10, 0),
          child: Row(children: [_Arrows(), Spacer(), _Toggle()]),
        ),
        Expanded(
          child: ListView(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        children: [
          Semantics(
            label: macAppFullName,
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 0, 18),
              child: Row(children: [
                const LcsMark(size: 38),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(appName,
                          style: const TextStyle(
                              fontFamily: 'Sora',
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                              height: 1.1,
                              color: ShopColors.onSide)),
                      const SizedBox(height: 2),
                      const Text('Local Comic Server',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.5, color: ShopColors.onSideDim)),
                    ],
                  ),
                ),
              ]),
            ),
          ),
          if (!hidden.contains(NavDestination.server))
            _Row(
              icon: Icons.dns_outlined,
              label: 'Server',
              selected: current == NavDestination.server,
              status: ref.watch(macServerProvider),
              onTap: () => tap(() => ref
                  .read(navigationProvider.notifier)
                  .go(NavDestination.server)),
            ),
          if (!hidden.contains(NavDestination.review))
            _Row(
              icon: Icons.inbox_outlined,
              label: 'Inbox',
              selected: current == NavDestination.review,
              count: ref.watch(reviewCountProvider),
              says: switch (ref.watch(reviewCountProvider)) {
                0 => 'nothing waiting',
                final n => '${seriesCount(n)} waiting',
              },
              onTap: () => tap(() => ref
                  .read(navigationProvider.notifier)
                  .go(NavDestination.review)),
            ),
          view(Icons.auto_stories_outlined, 'Series', 'all', all.length),
          view(Icons.new_releases_outlined, 'New Issues', 'new_issues',
              ref.watch(newIssueSeriesProvider).value?.length ?? 0),
          view(Icons.contrast_rounded, 'In Progress', 'in_progress',
              all.where((s) => s.isInProgress).length),
          view(Icons.circle_outlined, 'Unread', 'unread',
              all.where((s) => s.isUnread).length),
          view(Icons.check_circle_outline_rounded, 'Read', 'completed',
              all.where((s) => s.isCompleted).length),
          if (ref.watch(putAwaySeriesProvider).value case final gone?
              when gone.isNotEmpty)
            _Row(
              icon: Icons.visibility_off_outlined,
              label: 'Hidden',
              selected: false,
              count: gone.length,
              onTap: () => tap(() => openMacHidden(context)),
            ),
          if (features) ...[
            _GroupHeader('Collections',
                add: 'New Collection…',
                onAdd: online ? () => newCollection(context) : null),
            for (final k in collections)
              DragTarget<SeriesDrag>(
                // Only the server can change one.
                onWillAcceptWithDetails: (_) => listsLive,
                onAcceptWithDetails: (drop) =>
                    addToCollection(context, k, drop.data.series()),
                builder: (_, over, _) => _Row(
                  dot: parseListColor(k.color) ?? accent,
                  label: k.name,
                  selected: inSeries && smart == 'all' && collection == k.id,
                  // As the shelves show it: a series can be gone from here.
                  count: k.seriesIds.where(known.contains).length,
                  says: 'collection, '
                      '${seriesCount(k.seriesIds.where(known.contains).length)}',
                  lit: over.isNotEmpty,
                  onTap: () => tap(() => showSeries(ref, collection: k.id)),
                  dimmed: !listsLive,
                  onMenu: listsLive
                      ? (at) => _collectionMenu(context, ref, k, at)
                      : null,
                ),
              ),
          ],
          if (features) ...[
            _GroupHeader('Smart Lists',
                add: 'New Smart List…',
                onAdd: online ? () => editSmartList(context) : null),
            for (final f in smartLists)
              _Row(
                dot: parseListColor(f.color) ?? accent,
                label: f.name,
                says: 'smart list',
                selected: inSeries && smart == 'smart:${f.id}',
                onTap: () => tap(() => showSeries(ref, smartList: f.id)),
                dimmed: !listsLive,
                onMenu: listsLive
                    ? (at) => _smartListMenu(context, ref, f, at)
                    : null,
              ),
            if (listsLive && ref.watch(smartFilterListProvider).hasValue)
              _Ideas(smartLists),
          ],
        ],
      ),
        ),
        Container(height: 1, color: _rule),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Column(children: [
            for (final f in _foot(context, ref))
              _Row(
                  icon: f.icon,
                  label: f.label,
                  selected: false,
                  onTap: () => tap(f.open)),
          ]),
        ),
      ]),
    );
  }

  Future<void> _collectionMenu(
      BuildContext context, WidgetRef ref, Collection list, Offset at) async {
    final choice = await showShopMenu(context, at, const [
      ShopMenuItem('edit', 'Edit…'),
      ShopMenuItem('lend', 'Lend for a Week…'),
      ShopMenuItem('delete', 'Delete…'),
    ]);
    if (!context.mounted) return;
    if (choice == 'lend') return showLend(context, list);
    final collections = ref.read(collectionsProvider.notifier);
    if (choice == 'edit') {
      await askCollection(context,
          title: 'Edit Collection',
          action: 'Save',
          name: list.name,
          color: list.color,
          failed: "Couldn't save it. Try again.",
          save: (name, color) => collections.edit(
              id: list.id, name: name, icon: list.icon, color: color));
    }
    if (choice != 'delete' || !context.mounted) return;
    final yes = await confirmShop(
      context,
      title: 'Delete “${list.name}”?',
      body: 'Its series stay in your library.',
      action: 'Delete',
      danger: true,
    );
    if (!yes || !context.mounted) return;
    final gone = await _delete(
        context, list.name, () => collections.delete(list.id),
        restore: collections.restore);
    if (!gone || !context.mounted) return;
    if (ref.read(activeCollectionProvider) == list.id) {
      ref.read(activeCollectionProvider.notifier).select(null);
    }
  }

  Future<void> _smartListMenu(
      BuildContext context, WidgetRef ref, SmartFilter list, Offset at) async {
    final choice = await showShopMenu(context, at, const [
      ShopMenuItem('edit', 'Edit…'),
      ShopMenuItem('delete', 'Delete…'),
    ]);
    if (!context.mounted) return;
    if (choice == 'edit') await editSmartList(context, list);
    if (choice != 'delete' || !context.mounted) return;
    final yes = await confirmShop(
      context,
      title: 'Delete “${list.name}”?',
      body: 'Its series stay in your library.',
      action: 'Delete',
      danger: true,
    );
    if (!yes || !context.mounted) return;
    final lists = ref.read(smartFilterNotifierProvider.notifier);
    final gone = await _delete(
        context, list.name, () => lists.delete(list.id),
        restore: lists.restore);
    if (!gone || !context.mounted) return;
    if (ref.read(librarySmartFilterProvider) == 'smart:${list.id}') {
      ref.read(librarySmartFilterProvider.notifier).clear();
    }
  }

  /// Deletes a list and says so, with an Undo that puts it back as it was.
  /// False when it didn't work, which it says too.
  static Future<bool> _delete(BuildContext context, String name,
      Future<Map<String, dynamic>?> Function() delete,
      {required Future<void> Function(Map<String, dynamic>) restore}) async {
    final messenger = ScaffoldMessenger.of(context);
    final Map<String, dynamic>? deleted;
    try {
      deleted = await delete();
    } catch (_) {
      sayDone(messenger, "Couldn't delete it. Try again.");
      return false;
    }
    sayDone(messenger, 'Deleted “$name”.',
        undo: deleted == null
            ? null
            : () async {
                try {
                  await restore(deleted!);
                } catch (e) {
                  debugPrint('undo delete: $e');
                  sayDone(messenger, "Couldn't undo that. Try again.");
                }
              });
    return true;
  }
}

const _ideasPref = 'mac_list_ideas';

/// Smart lists to start with: one click makes one.
final smartListIdeas = [
  for (final (name, color, conditions) in const [
    (
      'Short and Unread',
      '#81C784',
      [
        FilterCondition(field: 'status', op: 'eq', value: 'unread'),
        FilterCondition(field: 'issue_count', op: 'lte', value: '6'),
      ]
    ),
    (
      'New This Month',
      '#64B5F6',
      [FilterCondition(field: 'date_added', op: 'within_days', value: '30')]
    ),
    (
      'Long Series',
      '#FFB74D',
      [FilterCondition(field: 'issue_count', op: 'gte', value: '20')]
    ),
  ])
    SmartFilter(
      id: 0,
      name: name,
      icon: 'filter_list',
      color: color,
      conditions: conditions,
      position: 0,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
];

/// The [smartListIdeas] that aren't lists yet, while there is no list of
/// someone's own. A right-click puts them away for good.
class _Ideas extends ConsumerStatefulWidget {
  final List<SmartFilter> lists;
  const _Ideas(this.lists);

  @override
  ConsumerState<_Ideas> createState() => _IdeasState();
}

class _IdeasState extends ConsumerState<_Ideas> {
  bool _busy = false;

  Future<void> _make(SmartFilter idea) async {
    if (_busy) return;
    _busy = true;
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final id = await ref.read(smartFilterNotifierProvider.notifier).create(idea);
      if (mounted) showSeries(ref, smartList: id);
    } catch (e) {
      debugPrint('idea: $e');
      sayDone(messenger, "Couldn't make “${idea.name}”. Try again.");
    } finally {
      _busy = false;
    }
  }

  Future<void> _menu(Offset at) async {
    final choice = await showShopMenu(
        context, at, const [ShopMenuItem('hide', 'Hide These Ideas')]);
    if (choice == null || !mounted) return;
    await ref.read(sharedPrefsProvider).setBool(_ideasPref, false);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final there = {for (final l in widget.lists) l.name};
    final names = {for (final i in smartListIdeas) i.name};
    if (!names.containsAll(there) ||
        there.length == names.length ||
        ref.watch(sharedPrefsProvider).getBool(_ideasPref) == false) {
      return const SizedBox.shrink();
    }
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(10, 2, 10, 4),
            child: Text('Click one to add it:',
                style: TextStyle(fontSize: 12, color: ShopColors.onSideDim)),
          ),
          for (final idea in smartListIdeas)
            if (!there.contains(idea.name))
              _Row(
                icon: Icons.add_circle_outline_rounded,
                label: idea.name,
                selected: false,
                onTap: () => _make(idea),
                onMenu: _menu,
              ),
        ]);
  }
}

class _Row extends ConsumerWidget {
  /// A row has an icon, or a collection's [dot].
  final IconData? icon;
  final Color? dot;
  final String label;
  final bool selected;

  /// Faint: from before the server was off.
  final bool dimmed;

  /// Something to drop on it is over it.
  final bool lit;

  /// Shown at the end unless it's 0.
  final int count;

  /// What VoiceOver says after [label], in the same breath: "12 series waiting".
  final String? says;

  /// The Server row's mark; null shows none.
  final MacServerStatus? status;
  final VoidCallback onTap;
  final void Function(Offset at)? onMenu;
  const _Row({
    this.icon,
    this.dot,
    required this.label,
    required this.selected,
    this.dimmed = false,
    this.lit = false,
    this.count = 0,
    this.says,
    this.status,
    required this.onTap,
    this.onMenu,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final ink = selected ? ShopColors.onSide : ShopColors.onSideDim;
    // InkWell, not GestureDetector: Tab/Space reach the row on the Mac.
    return ShopMenuTarget(
      name: label,
      onMenu: onMenu,
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: [
          label,
          if (status case final st?) _serverWords(st),
          ?says,
          if (dimmed) 'as last known',
        ].join(', '),
        excludeSemantics: true,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            hoverColor: Colors.white.withValues(alpha: 0.05),
            focusColor: c.sideAccent.withValues(alpha: 0.35),
            child: Ink(
              height: grown(context, 34),
              // The border takes its own room.
              padding: EdgeInsets.symmetric(horizontal: lit ? 8.5 : 10),
              decoration: BoxDecoration(
                color: lit
                    ? c.sideAccent.withValues(alpha: 0.3)
                    : selected
                        ? c.sideSelected
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: lit ? Border.all(color: c.sideAccent, width: 1.5) : null,
              ),
              child: Opacity(
                opacity: dimmed ? 0.5 : 1,
                child: Row(children: [
                SizedBox(
                  width: 17,
                  child: icon != null
                      ? Icon(icon, size: 17, color: selected ? c.sideAccent : ink)
                      : Center(child: _Dot(dot ?? c.sideAccent)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: CutText(label,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                          color: ink)),
                ),
                if (status case final st?) _ServerMark(st),
                if (count > 0)
                  Text('$count',
                      style: const TextStyle(
                          fontSize: 12, color: ShopColors.onSideDim)),
              ])),
            ),
          ),
        ),
      ),
    );
  }
}

/// How the server is, by shape as well as color: a full dot while it serves, a
/// warning triangle when something needs fixing, an empty ring when stopped.
class _ServerMark extends StatelessWidget {
  final MacServerStatus status;
  const _ServerMark(this.status);

  @override
  Widget build(BuildContext context) {
    final color = macServerColor(status);
    return _needsFixing(status)
        ? Icon(Icons.warning_rounded, size: 14, color: color)
        : status.isUp
            ? _Dot(color)
            : Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 1.8)),
              );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);

  @override
  Widget build(BuildContext context) => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      );
}

/// A group's name, and the + that adds to it.
class _GroupHeader extends StatelessWidget {
  final String label, add;

  /// Null dims the +: the server is off.
  final VoidCallback? onAdd;
  const _GroupHeader(this.label, {required this.add, required this.onAdd});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 0, 0),
        child: Row(children: [
          Expanded(
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: ShopColors.onSideDim)),
          ),
          _SideIcon(
              icon: Icons.add_rounded, label: add, size: 17, onTap: onAdd),
        ]),
      );
}

/// The hairline above the foot.
final _rule = Colors.white.withValues(alpha: 0.13);

/// An icon alone on the ink, its name in a tooltip. A null [onTap] dims it.
class _SideIcon extends ConsumerWidget {
  final IconData icon;
  final String label;

  /// Shown after the name in the tooltip.
  final String? shortcut;
  final double size;
  final Size box;
  final bool selected, flip;

  /// The Server icon's dot, and what it says.
  final MacServerStatus? status;

  /// Whether a number of things wait there.
  final int count;
  final VoidCallback? onTap;

  /// It has a menu, which holding it or a right-click opens too.
  final void Function(Offset at)? onMenu;

  /// What VoiceOver says after the name.
  final String? says;
  const _SideIcon({
    required this.icon,
    required this.label,
    required this.onTap,
    this.shortcut,
    this.size = 20,
    this.box = const Size(28, 28),
    this.selected = false,
    this.flip = false,
    this.status,
    this.count = 0,
    this.onMenu,
    this.says,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final ink = selected ? c.sideAccent : ShopColors.onSideDim;
    final mark = switch (status) {
      final s? => _ServerMark(s),
      null => count > 0 ? _Dot(c.sideAccent) : null,
    };
    final says = [
      label,
      if (status case final s?) _serverWords(s),
      ?this.says,
    ].join(', ');
    void menu() {
      final box = context.findRenderObject()! as RenderBox;
      onMenu!(box.localToGlobal(box.size.topRight(const Offset(6, 0))));
    }

    final icon = Tooltip(
      message: shortcut != null
          ? '$label ($shortcut)'
          : onMenu != null
              ? '$label (hold for its views)'
              : label,
      waitDuration: const Duration(milliseconds: 500),
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: onTap != null,
        selected: selected,
        label: says,
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMenu == null ? null : menu,
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.white.withValues(alpha: 0.05),
          focusColor: c.sideAccent.withValues(alpha: 0.35),
          child: Ink(
            width: box.width,
            height: box.height,
            decoration: BoxDecoration(
                color: selected ? c.sideSelected : null,
                borderRadius: BorderRadius.circular(8)),
            child: Stack(alignment: Alignment.center, children: [
              Transform.flip(
                flipX: flip,
                child: Icon(this.icon,
                    size: size,
                    color: onTap == null ? ink.withValues(alpha: 0.35) : ink),
              ),
              if (mark != null) Positioned(top: 4, right: 5, child: mark),
              if (onMenu != null)
                Positioned(
                  right: 1,
                  child: Icon(Icons.arrow_right_rounded, size: 14, color: ink),
                ),
            ]),
          ),
        ),
      ),
    );
    return onMenu == null
        ? icon
        : ShopMenuTarget(name: label, onMenu: (_) => menu(), child: icon);
  }
}

/// The views of Series, the collections and the smart lists, at [at]: what the
/// whole sidebar lists under Series.
Future<void> _viewsMenu(BuildContext context, WidgetRef ref, Offset at) async {
  final features = ref.read(libraryFeaturesProvider);
  final collections = features
      ? ref.read(collectionsProvider).value ?? const <Collection>[]
      : const <Collection>[];
  final smartLists = features
      ? ref.read(smartFilterListProvider).value ?? const <SmartFilter>[]
      : const <SmartFilter>[];
  final inSeries = ref.read(navigationProvider) == NavDestination.library;
  final smart = ref.read(librarySmartFilterProvider);
  final collection = ref.read(activeCollectionProvider);
  final status = ref.read(libraryFilterProvider).status;
  final plain = inSeries && smart == 'all' && collection == null;
  final go = await showShopMenu<VoidCallback>(context, at, [
    for (final (label, value) in const [
      ('All Series', 'all'),
      ('New Issues', 'new_issues'),
      ('In Progress', 'in_progress'),
      ('Unread', 'unread'),
      ('Read', 'completed'),
    ])
      ShopMenuItem(() => showSeries(ref, status: value), label,
          checked: plain && status == value),
    for (final (i, k) in collections.indexed)
      ShopMenuItem(() => showSeries(ref, collection: k.id), k.name,
          divided: i == 0,
          checked: inSeries && smart == 'all' && collection == k.id),
    for (final (i, f) in smartLists.indexed)
      ShopMenuItem(() => showSeries(ref, smartList: f.id), f.name,
          divided: i == 0, checked: inSeries && smart == 'smart:${f.id}'),
  ]);
  if (context.mounted) go?.call();
}

/// The sidebar made small, when it's hidden or the window is narrow: the same
/// places and the same foot, as icons, so there is always a way around.
class DesktopRail extends ConsumerWidget {
  static const width = 76.0;
  const DesktopRail({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final current = ref.watch(navigationProvider);
    final online = ref.watch(connectivityProvider);
    final hidden = {
      ...ref.watch(hiddenDestinationsProvider),
      if (!online) ...onlineOnlyDestinations,
    };
    if (ref.watch(libraryFeaturesProvider)) {
      // Here in time for the menu: with the sidebar hidden since LCS opened,
      // nothing else has asked for them.
      ref
        ..watch(collectionsProvider)
        ..watch(smartFilterListProvider);
    }
    const box = Size(44, 38);
    Widget place(NavDestination dest, IconData icon, String label,
            VoidCallback go,
            {MacServerStatus? status,
            int count = 0,
            String? says,
            void Function(Offset at)? onMenu}) =>
        hidden.contains(dest)
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _SideIcon(
                  icon: icon,
                  label: label,
                  box: box,
                  selected: current == dest,
                  status: status,
                  count: count,
                  says: says,
                  onMenu: onMenu,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    go();
                  },
                ),
              );
    final nav = ref.read(navigationProvider.notifier);
    return Ink(
      width: width,
      color: c.side,
      child: Column(children: [
        const SizedBox(height: 2),
        const _Arrows(),
        // A narrow window has no room for the whole sidebar.
        if (LayoutBreakpoint.isDesktop(context)) const _Toggle(),
        const SizedBox(height: 10),
        const LcsMark(size: 34),
        const SizedBox(height: 16),
        place(NavDestination.server, Icons.dns_outlined, 'Server',
            () => nav.go(NavDestination.server),
            status: ref.watch(macServerProvider)),
        place(NavDestination.review, Icons.inbox_outlined, 'Inbox',
            () => nav.go(NavDestination.review),
            count: ref.watch(reviewCountProvider),
            says: switch (ref.watch(reviewCountProvider)) {
              0 => null,
              1 => '1 series waiting',
              final n => '$n series waiting',
            }),
        // A click goes to Series; there already, it opens the menu of views.
        Builder(
          builder: (icon) => place(NavDestination.library,
              Icons.auto_stories_outlined, 'Series', () {
            if (current == NavDestination.library &&
                ref.read(desktopSeriesProvider) == null) {
              final box = icon.findRenderObject()! as RenderBox;
              _viewsMenu(context, ref,
                  box.localToGlobal(box.size.topRight(const Offset(6, 0))));
            } else {
              showSeries(ref);
            }
          },
              says: current == NavDestination.library
                  ? 'showing ${seriesViewTitle(ref)}'
                  : null,
              onMenu: (at) => _viewsMenu(context, ref, at)),
        ),
        const Spacer(),
        for (final f in _foot(context, ref))
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: _SideIcon(
                icon: f.icon, label: f.label, box: box, onTap: f.open),
          ),
        const SizedBox(height: 8),
      ]),
    );
  }
}
