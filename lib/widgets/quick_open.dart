import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/shop_colors.dart';
import '../providers/collection_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/smart_filter_provider.dart';
import '../screens/mac_settings_screen.dart' show SettingsSection;
import '../services/quick_open.dart';
import 'mac_actions.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

bool _open = false;

/// Quick Open (⌘K): type a few letters of a series, a collection, a smart list
/// or a page, and Return goes there. [ref] is one that outlives the panel.
Future<void> openQuick(BuildContext context, WidgetRef ref) async {
  if (_open) return;
  _open = true;
  final QuickPlace? to;
  try {
    to = await showShopPanel<QuickPlace>(context,
        width: 520, child: const _QuickOpen());
  } finally {
    _open = false;
  }
  if (to == null || !context.mounted) return;
  switch (to.kind) {
    case QuickKind.series:
      showSeries(ref);
      ref.read(desktopSeriesProvider.notifier).open(to.id);
    case QuickKind.collection:
      showSeries(ref, collection: int.parse(to.id));
    case QuickKind.smartList:
      showSeries(ref, smartList: int.parse(to.id));
    case QuickKind.page:
      switch (to.id) {
        case 'settings':
          openMacSettings(context);
        case final tab when tab.startsWith('settings/'):
          openMacSettings(context,
              section: SettingsSection.values.byName(tab.substring(9)));
        case 'server':
          ref.read(navigationProvider.notifier).go(NavDestination.server);
        case 'inbox':
          ref.read(navigationProvider.notifier).go(NavDestination.review);
        case final status:
          showSeries(ref, status: status);
      }
  }
}

class _QuickOpen extends ConsumerStatefulWidget {
  const _QuickOpen();

  @override
  ConsumerState<_QuickOpen> createState() => _QuickOpenState();
}

class _QuickOpenState extends ConsumerState<_QuickOpen> {
  final _words = TextEditingController();
  final _scroll = ScrollController();
  int _at = 0;

  @override
  void dispose() {
    _words.dispose();
    _scroll.dispose();
    super.dispose();
  }

  double get _rowHeight => grown(context, 46);

  List<QuickPlace> _all() => [
        for (final m in ref.watch(mirrorLibraryProvider).value ?? const [])
          QuickPlace(QuickKind.series, m.series.id, m.series.name,
              line: [
                if (m.series.startYear ?? m.series.year case final year?)
                  '$year',
                if ((m.series.publisher ?? '').isNotEmpty) m.series.publisher!,
              ].join(', '),
              lastRead: m.lastReadAt),
        for (final c in ref.watch(collectionsProvider).value ?? const [])
          QuickPlace(QuickKind.collection, '${c.id}', c.name,
              line: 'Collection'),
        for (final f in ref.watch(smartFilterListProvider).value ?? const [])
          QuickPlace(QuickKind.smartList, '${f.id}', f.name,
              line: 'Smart list'),
        const QuickPlace(QuickKind.page, 'server', 'Server'),
        if (!ref.watch(hiddenDestinationsProvider).contains(NavDestination.review))
          const QuickPlace(QuickKind.page, 'inbox', 'Inbox'),
        const QuickPlace(QuickKind.page, 'all', 'Series', line: 'All of them'),
        const QuickPlace(QuickKind.page, 'new_issues', 'New Issues'),
        const QuickPlace(QuickKind.page, 'in_progress', 'In Progress'),
        const QuickPlace(QuickKind.page, 'unread', 'Unread'),
        const QuickPlace(QuickKind.page, 'completed', 'Read'),
        const QuickPlace(QuickKind.page, 'settings', 'Settings'),
        for (final s in SettingsSection.values)
          QuickPlace(QuickKind.page, 'settings/${s.name}', '${s.title} Settings'),
      ];

  void _go(QuickPlace? to) {
    if (to != null) Navigator.pop(context, to);
  }

  void _move(List<QuickPlace> found, int by) {
    if (found.isEmpty) return;
    setState(() => _at = (_at + by) % found.length);
    final top = _at * _rowHeight, view = _scroll.position;
    if (top < view.pixels) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > view.pixels + view.viewportDimension) {
      _scroll.jumpTo(top + _rowHeight - view.viewportDimension);
    }
    _say(found[_at]);
  }

  /// The keyboard stays in the field, so VoiceOver doesn't see the row change.
  void _say(QuickPlace to) => SemanticsService.sendAnnouncement(View.of(context),
      [to.name, to.line].where((s) => s.isNotEmpty).join(', '), TextDirection.ltr);

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final found = quickPlaces(_all(), _words.text);
    final at = found.isEmpty ? 0 : _at.clamp(0, found.length - 1);
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, e) {
        final by = e is KeyUpEvent
            ? 0
            : e.logicalKey == LogicalKeyboardKey.arrowDown
                ? 1
                : e.logicalKey == LogicalKeyboardKey.arrowUp
                    ? -1
                    : 0;
        if (by == 0) return KeyEventResult.ignored;
        _move(found, by);
        return KeyEventResult.handled;
      },
      child: SizedBox(
        height: 400,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: grown(context, 34),
                child: ShopField(
                  controller: _words,
                  hint: 'Go to a series, a collection or a page',
                  semanticLabel: 'Quick Open',
                  icon: Icons.search_rounded,
                  autofocus: true,
                  onChanged: (_) {
                    setState(() => _at = 0);
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  },
                  onSubmitted: (_) => _go(found.elementAtOrNull(at)),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: found.isEmpty
                    ? Center(
                        child: Text('Nothing here has that name.',
                            style: TextStyle(fontSize: 13, color: c.t2)))
                    : ListView.builder(
                        controller: _scroll,
                        itemExtent: _rowHeight,
                        itemCount: found.length,
                        itemBuilder: (_, i) => _Row(found[i],
                            selected: i == at, onTap: () => _go(found[i])),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  final QuickPlace to;
  final bool selected;
  final VoidCallback onTap;
  const _Row(this.to, {required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final covers = ref.watch(coversDirProvider);
    final picture = to.kind == QuickKind.series
        ? ShelfCover(
            width: 24,
            file: covers == null
                ? null
                : FileImage(File(p.join(covers, '${to.id}.jpg'))),
            url: '',
          )
        : Icon(
            switch (to.kind) {
              QuickKind.collection => Icons.folder_outlined,
              QuickKind.smartList => Icons.auto_awesome_outlined,
              _ => Icons.arrow_forward_rounded,
            },
            size: 17,
            color: c.t2);
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? c.well : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          // The arrows go through the list; Tab leaves it.
          canRequestFocus: false,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              SizedBox(
                  width: 28, child: ExcludeSemantics(child: Center(child: picture))),
              const SizedBox(width: 10),
              Expanded(
                child: Text(to.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.tx)),
              ),
              if (to.line.isNotEmpty) ...[
                const SizedBox(width: 12),
                Text(to.line, style: TextStyle(fontSize: 12.5, color: c.t2)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
