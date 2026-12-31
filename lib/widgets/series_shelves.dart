import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/shop_colors.dart';
import '../models/library_filter.dart';
import '../models/series.dart';
import '../providers/collection_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_offline.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/series_selection.dart';
import '../providers/smart_filter_provider.dart';
import '../models/smart_filter.dart';
import '../providers/source_provider.dart';
import 'facet_picker_sheet.dart';
import 'desktop_sidebar.dart';
import 'mac_actions.dart';
import 'series_menu.dart';
import 'shelf_grid.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';
import 'sort_picker_sheet.dart';
import 'sync_progress_view.dart';

/// The Mac's Series header: which view this is, how to sort and filter it, and
/// search. The views themselves are in the sidebar.
class SeriesToolbar extends ConsumerWidget {
  final TextEditingController search;

  /// How many series are listed; null while they load.
  final int? count;
  const SeriesToolbar({super.key, required this.search, required this.count});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final filter = ref.watch(libraryFilterProvider);
    final filters = ref.read(libraryFilterProvider.notifier);
    final active = filter.activeFilterCount;
    final picked = ref.watch(pickedSeriesProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
      child: Row(children: [
        // One Expanded: a Flexible beside it would push the buttons mid-row.
        Expanded(
          child: Row(children: [
            Flexible(
              child: Semantics(
                liveRegion: picked.isNotEmpty,
                child: ShopHeading(
                    picked.isEmpty
                        ? seriesViewTitle(ref)
                        : '${picked.length} selected',
                    size: 22),
              ),
            ),
            const SizedBox(width: 10),
            if (count case final n? when picked.isEmpty)
              Text('$n', style: TextStyle(fontSize: 13, color: c.t2)),
            const SizedBox(width: 10),
            const SyncIndicator(),
          ]),
        ),
        if (picked.isNotEmpty) ...[
          Builder(
            builder: (context) => ShopButton('Actions…', primary: true,
                onPressed: () {
              final box = context.findRenderObject()! as RenderBox;
              showSelectionMenu(
                  context,
                  box.localToGlobal(
                      box.size.bottomLeft(const Offset(0, 4))),
                  picked,
                  onDeselect: ref.read(seriesSelectionProvider.notifier).clear);
            }),
          ),
          const SizedBox(width: 10),
          ShopButton('Deselect',
              onPressed: ref.read(seriesSelectionProvider.notifier).clear),
        ] else ...[
        ShopButton(
          active == 0 ? 'Filter…' : 'Filter ($active)…',
          onPressed: () => showShopPanel<void>(context,
              child: const FacetPickerSheet(panel: true)),
        ),
        const SizedBox(width: 10),
        ShopPopup<String>(
          semanticLabel: 'Sort by',
          label: SortPickerSheet.options
                  .where((o) => o.key == filter.sort)
                  .firstOrNull
                  ?.label ??
              'Name',
          checked: {filter.sort, filter.order},
          items: [
            for (final o in SortPickerSheet.options) ShopMenuItem(o.key, o.label),
            const ShopMenuItem('asc', 'Ascending', divided: true),
            const ShopMenuItem('desc', 'Descending'),
          ],
          onSelected: (v) {
            if (v == 'asc' || v == 'desc') return filters.setOrder(v);
            filters.setSort(v);
            filters.setOrder(SortPickerSheet.defaultOrderFor(v));
          },
        ),
        ],
        const SizedBox(width: 10),
        SizedBox(width: 190, child: _Search(controller: search)),
      ]),
    );
  }
}

/// The name of the view the sidebar has selected.
String seriesViewTitle(WidgetRef ref) {
  final smart = ref.watch(librarySmartFilterProvider);
  if (smart.startsWith('smart:')) {
    return ref
            .watch(smartFilterListProvider)
            .value
            ?.where((f) => smart == 'smart:${f.id}')
            .firstOrNull
            ?.name ??
        'Smart List';
  }
  final collection = ref.watch(activeCollectionProvider);
  if (collection != null) {
    return ref
            .watch(collectionsProvider)
            .value
            ?.where((c) => c.id == collection)
            .firstOrNull
            ?.name ??
        'Collection';
  }
  return switch (ref.watch(libraryFilterProvider.select((f) => f.status))) {
    'in_progress' => 'In Progress',
    'unread' => 'Unread',
    'completed' => 'Read',
    _ => 'Series',
  };
}

/// "1990–1999", "from 1990"; null without years.
String? _yearsLabel(LibraryFilter f) {
  final (from, to) = (f.yearMin, f.yearMax);
  return from == to
      ? from?.toString()
      : from == null
          ? 'to $to'
          : to == null
              ? 'from $from'
              : '$from–$to';
}

/// "Publisher: DC" and the like for each filter in [f], and what drops it.
List<(String, VoidCallback)> _filterLabels(
    LibraryFilter f, LibraryFilterNotifier filters) {
  final years = _yearsLabel(f);
  return [
    for (final (what, value, drop) in [
      ('Publisher', f.publisher, () => filters.setPublisher(null)),
      ('Writer', f.writer, () => filters.setWriter(null)),
      ('Artist', f.penciller, () => filters.setPenciller(null)),
      ('Genre', f.genre, () => filters.setGenre(null)),
      ('Years', years, () => filters.setYearRange(null, null)),
    ])
      if (value != null) ('$what: $value', drop),
  ];
}

/// The smart list that would show what [f] does, together with the view it is
/// in; null when there is none: a collection isn't a rule, and the server keeps
/// the lists.
SmartFilter? _smartListOf(WidgetRef ref, LibraryFilter f) {
  if (!ref.watch(libraryFeaturesProvider) ||
      !ref.watch(connectivityProvider) ||
      ref.watch(activeCollectionProvider) != null) {
    return null;
  }
  final smart = ref.watch(librarySmartFilterProvider);
  final base = !smart.startsWith('smart:')
      ? null
      : ref
          .watch(smartFilterListProvider)
          .value
          ?.where((l) => smart == 'smart:${l.id}')
          .firstOrNull;
  if (base == null && smart.startsWith('smart:')) return null;
  final (from, to) = (f.yearMin, f.yearMax);
  FilterCondition rule(String field, String op, Object value) =>
      FilterCondition(field: field, op: op, value: '$value');
  final status = base == null && f.status != 'all';
  final now = DateTime.now();
  return SmartFilter(
    id: 0,
    name: [
      if (base != null) base.name,
      if (status) seriesViewTitle(ref),
      ?f.publisher,
      ?f.writer,
      ?f.penciller,
      ?f.genre,
      ?_yearsLabel(f),
    ].join(', '),
    icon: 'filter_list',
    color: '#64B5F6',
    conditions: [
      ...?base?.conditions,
      if (status) rule('status', 'eq', f.status),
      if (f.publisher case final v?) rule('publisher', 'eq', v),
      if (f.writer case final v?) rule('writer', 'eq', v),
      if (f.penciller case final v?) rule('penciller', 'eq', v),
      if (f.genre case final v?) rule('genre', 'eq', v),
      if (from != null && from == to)
        rule('year', 'eq', from)
      else ...[
        if (from != null) rule('year', 'gte', from),
        if (to != null) rule('year', 'lte', to),
      ],
    ],
    position: 0,
    createdAt: now,
    updatedAt: now,
  );
}

/// What Series is filtered by, each with a way to drop it; nothing without
/// filters.
class SeriesFilterChips extends ConsumerWidget {
  const SeriesFilterChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(libraryFilterProvider);
    if (f.activeFilterCount == 0) return const SizedBox.shrink();
    final filters = ref.read(libraryFilterProvider.notifier);
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (label, drop) in _filterLabels(f, filters))
          _FilterChip(label: label, onRemove: drop),
        if (_smartListOf(ref, f) case final draft?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: ShopLink('Save as Smart List…', onTap: () async {
              final made = await editSmartList(context, null, draft);
              if (made != null && context.mounted) {
                showSeries(ref, smartList: made);
              }
            }),
          ),
      ]),
    );
  }
}

/// The Mac's Series with nothing in it: why, and the way out.
class SeriesEmpty extends ConsumerWidget {
  /// What to say when it isn't the search, a filter or the view that is empty.
  final String line;

  /// Offers Add Folder… then.
  final bool addFolder;
  const SeriesEmpty({super.key, this.line = '', this.addFolder = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final filter = ref.watch(libraryFilterProvider);
    final filters = ref.read(libraryFilterProvider.notifier);
    final collection = ref.watch(activeCollectionProvider) != null;
    final smart = ref.watch(librarySmartFilterProvider).startsWith('smart:');
    final whole = filter.status == 'all' && !collection && !smart;
    final view = seriesViewTitle(ref);

    final String title, body;
    final (String, VoidCallback)? action;
    if (addFolder) {
      title = 'No comics yet';
      body = line;
      action = (
        'Add Folder…',
        () => addComicsFolder(context)
      );
    } else if (filter.narrows) {
      final search = filter.query;
      final labels = [for (final (l, _) in _filterLabels(filter, filters)) l];
      title = 'Nothing matches';
      body = [
        if (whole) 'Your comics are still here.' else 'You are in “$view”.',
        [
          'This page shows only what fits ',
          if (search.isNotEmpty) 'your search for “$search”',
          if (search.isNotEmpty && labels.isNotEmpty) ' and ',
          if (labels.isNotEmpty)
            '${labels.length == 1 ? 'the filter' : 'the filters'} '
                '${labels.join(', ')}',
          '.',
        ].join(),
      ].join('\n');
      action = (
        search.isEmpty
            ? labels.length == 1
                ? 'Clear Filter'
                : 'Clear Filters'
            : labels.isEmpty
                ? 'Clear Search'
                : 'Clear Search and Filters',
        filters.clearSearchAndFilters
      );
    } else if (!whole) {
      title = collection || smart
          ? '“$view” is empty'
          : switch (filter.status) {
              'in_progress' => 'Nothing in progress',
              'completed' => 'Nothing read yet',
              _ => 'Nothing unread',
            };
      body = smart
          ? 'No series fit its rules. To change them, right-click the list.'
          : collection
          ? 'To add a series, right-click its cover.'
          : switch (filter.status) {
              'in_progress' => 'Series you have started show here.',
              'completed' => 'Series you have finished show here.',
              _ => 'You have started or read every series.',
            };
      action = ('Show All Series', () => showSeries(ref));
    } else {
      title = 'No comics yet';
      body = line;
      action = null;
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ShopHeading(title, size: 20),
            const SizedBox(height: 10),
            Text(body,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, height: 1.4, color: c.t2)),
            if (action case (final label, final go)?) ...[
              const SizedBox(height: 16),
              ShopButton(label, primary: true, onPressed: go),
            ],
          ]),
        ),
      ),
    );
  }
}

class _FilterChip extends ConsumerWidget {
  final String label;
  final VoidCallback onRemove;
  const _FilterChip({required this.label, required this.onRemove});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      container: true,
      button: true,
      label: 'Remove filter $label',
      excludeSemantics: true,
      onTap: onRemove,
      child: Material(
        color: c.button,
        shape: StadiumBorder(side: BorderSide(color: c.buttonBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          focusColor: c.accent.withValues(alpha: 0.25),
          onTap: onRemove,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 4, 7, 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: c.tx)),
              ),
              const SizedBox(width: 5),
              Icon(Icons.close_rounded, size: 14, color: c.t2),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Search extends ConsumerStatefulWidget {
  final TextEditingController controller;
  const _Search({required this.controller});

  @override
  ConsumerState<_Search> createState() => _SearchState();
}

class _SearchState extends ConsumerState<_Search> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_typed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_typed);
    super.dispose();
  }

  void _typed() => setState(() {}); // the clear button comes and goes

  void _clear() {
    widget.controller.clear();
    ref.read(libraryFilterProvider.notifier).setQuery('');
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: color, width: width),
        );
    return SizedBox(
      height: 28,
      child: CallbackShortcuts(
        bindings: {
          if (widget.controller.text.isNotEmpty)
            const SingleActivator(LogicalKeyboardKey.escape): _clear,
        },
        child: TextField(
          controller: widget.controller,
          focusNode: ref.watch(librarySearchFocusProvider),
          style: TextStyle(fontSize: 13, color: c.tx),
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: c.field,
            hintText: 'Search',
            hintStyle: TextStyle(fontSize: 13, color: c.t2),
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            prefixIcon: Icon(Icons.search_rounded, size: 16, color: c.t2),
            prefixIconConstraints: const BoxConstraints(minWidth: 30),
            suffixIcon: widget.controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.cancel_rounded, size: 15, color: c.t2),
                    onPressed: _clear,
                  ),
            suffixIconConstraints:
                const BoxConstraints(minWidth: 28, maxHeight: 28),
            enabledBorder: border(c.buttonBorder),
            focusedBorder: border(c.accent, 2),
          ),
          onChanged: ref.read(libraryFilterProvider.notifier).setQuery,
        ),
      ),
    );
  }
}

/// "15 issues", "5 of 14 read" or "Read": a series' shelf label.
String seriesShelfLine(Series s) => s.isCompleted
    ? 'Read'
    : s.isInProgress
        ? '${s.readCount} of ${s.issueCount} read'
        : s.issueCount == 1
            ? '1 issue'
            : '${s.issueCount} issues';

/// A sliver of [series] on wooden shelves.
class SeriesShelves extends StatelessWidget {
  final List<Series> series;

  /// The focus node for a series' cover.
  final FocusNode Function(String seriesId)? focusNodeFor;
  final GlobalKey<ShelfGridState>? gridKey;
  const SeriesShelves(
      {super.key, required this.series, this.focusNodeFor, this.gridKey});

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
        sliver: ShelfGrid(
          key: gridKey,
          itemCount: series.length,
          itemBuilder: (_, i) => SeriesOnShelf(
              key: ValueKey('series-${series[i].id}'),
              series: series[i],
              selectable: true,
              focusNode: focusNodeFor?.call(series[i].id)),
        ),
      );
}

/// One series standing on a shelf. [labelled] hangs its name on the edge.
class SeriesOnShelf extends ConsumerWidget {
  final Series series;
  final bool labelled;

  /// ⌘-click and ⇧-click pick it out, and so does its menu.
  final bool selectable;

  /// What came into the series, on a sticker on its cover: "#12", "3 new".
  final String? news;
  final FocusNode? focusNode;
  const SeriesOnShelf({
    super.key,
    required this.series,
    this.focusNode,
    this.labelled = true,
    this.selectable = false,
    this.news,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final news = this.news;
    final covers = ref.watch(coversDirProvider);
    final server = ref.watch(activeSourceProvider.select((s) => s.baseUrl));
    final offline = offlineFolderOf(
            series.folderPath, ref.watch(macFoldersProvider)) !=
        null;
    // A series found by a comic in it says which one.
    final comic = labelled
        ? ref.watch(librarySearchProvider.select((found) =>
            found == null || found.seriesIds.contains(series.id)
                ? null
                : found.inIssues[series.id]?.label))
        : null;
    final line = offline
        ? 'Offline'
        : comic == null || comic.isEmpty
            ? seriesShelfLine(series)
            : comic;
    final selected = selectable &&
        ref.watch(seriesSelectionProvider.select((s) => s.contains(series.id)));
    final selection = ref.read(seriesSelectionProvider.notifier);
    void select({required bool range}) {
      if (range) {
        selection.extend(series.id, [
          for (final s in ref.read(shelfSeriesProvider) ?? const <Series>[]) s.id,
        ]);
      } else {
        selection.toggle(series.id);
      }
      focusNode?.requestFocus();
    }

    return ShelfItem(
      focusNode: focusNode,
      selected: selected,
      onSelect: selectable ? select : null,
      title: labelled ? series.name : null,
      line: line,
      semanticLabel: labelled || offline
          ? '${series.name}, $line'
          : news == null
              ? series.name
              : '${series.name}, new: $news',
      onOpen: () {
        HapticFeedback.selectionClick();
        // From the Server page too, where Series isn't showing yet.
        if (!labelled) showSeries(ref);
        ref.read(desktopSeriesProvider.notifier).open(series.id);
      },
      onMenu: (at) => selected
          ? showSelectionMenu(context, at, ref.read(pickedSeriesProvider),
              onDeselect: selection.clear)
          : showSeriesMenu(context, ref, at,
          onSelect: selectable ? () => select(range: false) : null,
          id: series.id,
          name: series.name,
          issueCount: series.issueCount,
          enrichmentStatus: series.enrichmentStatus,
          folderPath: series.folderPath,
          completed: series.isCompleted,
          unread: series.isUnread),
      cover: _stickered(
        news,
        ShelfCover(
          dimmed: offline,
          file: covers == null
              ? null
              : FileImage(File(p.join(covers, '${series.id}.jpg'))),
          url: series.coverUrl.isEmpty ? '' : '$server${series.coverUrl}',
        ),
      ),
    );
  }
}

Widget _stickered(String? news, Widget cover) => news == null
    ? cover
    : Stack(fit: StackFit.expand, children: [
        cover,
        Positioned(left: 4, right: 4, bottom: 4, child: _Sticker(news)),
      ]);

class _Sticker extends ConsumerWidget {
  final String text;
  const _Sticker(this.text);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Align(
      alignment: Alignment.bottomLeft,
      child: Container(
        padding: const EdgeInsets.fromLTRB(5, 2, 5, 3),
        decoration: BoxDecoration(
          color: c.strip,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: c.stripBorder),
        ),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 11,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: c.tx)),
      ),
    );
  }
}

/// Series when what it should list can't be shown: why, and the way out.
/// [list] is a smart list, which only the server can answer.
class SeriesUnavailable extends ConsumerWidget {
  final bool list;
  final VoidCallback onRetry;
  const SeriesUnavailable({super.key, required this.list, required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final state = ref.watch(macServerProvider.select((s) => s?.state));
    final (String title, String body, (String, VoidCallback)? action) =
        switch (state) {
      _ when !list => (
          "Couldn't open your library",
          'Your comics are safe. Try again.',
          ('Try Again', onRetry)
        ),
      'stopped' => (
          'The server is off',
          'Smart lists need it.',
          ('Start Server', () => ref.read(macServerClientProvider).start())
        ),
      'offline' => (
          'The server is waiting for your folder',
          'This list opens when the drive is back.',
          null
        ),
      'starting' => ('The server is starting…', 'This list opens then.', null),
      _ => (
          "Couldn't open this list",
          "The server didn't answer.",
          ('Try Again', onRetry)
        ),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ShopHeading(title, size: 20),
          const SizedBox(height: 10),
          Text(body,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, height: 1.4, color: c.t2)),
          if (action case (final label, final go)?) ...[
            const SizedBox(height: 16),
            ShopButton(label, primary: true, onPressed: go),
          ],
        ]),
      ),
    );
  }
}
