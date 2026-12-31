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
import '../providers/queue_provider.dart';
import '../providers/smart_filter_provider.dart';
import '../providers/source_provider.dart';
import 'facet_picker_sheet.dart';
import 'mac_actions.dart';
import 'mac_details_editor.dart';
import 'mark_with_undo.dart';
import 'match_picker.dart';
import 'scan_report.dart';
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
      child: Row(children: [
        // One Expanded: a Flexible beside it would push the buttons mid-row.
        Expanded(
          child: Row(children: [
            Flexible(child: ShopHeading(seriesViewTitle(ref), size: 22)),
            const SizedBox(width: 10),
            if (count case final n?)
              Text('$n', style: TextStyle(fontSize: 13, color: c.t2)),
            const SizedBox(width: 10),
            const SyncIndicator(),
          ]),
        ),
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
    _ => 'Series',
  };
}

/// "Publisher: DC" and the like for each filter in [f], and what drops it.
List<(String, VoidCallback)> _filterLabels(
    LibraryFilter f, LibraryFilterNotifier filters) {
  final (from, to) = (f.yearMin, f.yearMax);
  final years = from == to
      ? from?.toString()
      : from == null
          ? 'to $to'
          : to == null
              ? 'from $from'
              : '$from–$to';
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
        () => ref.read(macServerClientProvider).addFolder()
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
          : filter.status == 'in_progress'
              ? 'Nothing in progress'
              : 'Nothing unread';
      body = smart
          ? 'No series fit its rules. To change them, right-click the list.'
          : collection
          ? 'To add a series, right-click its cover.'
          : filter.status == 'in_progress'
              ? 'Series you have started show here.'
              : 'You have started or read every series.';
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
  const SeriesShelves({super.key, required this.series, this.focusNodeFor});

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
        sliver: ShelfGrid(
          itemCount: series.length,
          itemBuilder: (_, i) => SeriesOnShelf(
              key: ValueKey('series-${series[i].id}'),
              series: series[i],
              focusNode: focusNodeFor?.call(series[i].id)),
        ),
      );
}

/// One series standing on a shelf. [labelled] hangs its name on the edge.
class SeriesOnShelf extends ConsumerWidget {
  final Series series;
  final bool labelled;

  /// What came into the series, on a sticker on its cover: "#12", "3 new".
  final String? news;
  final FocusNode? focusNode;
  const SeriesOnShelf({
    super.key,
    required this.series,
    this.focusNode,
    this.labelled = true,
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
    return ShelfItem(
      focusNode: focusNode,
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
      onMenu: (at) => showSeriesMenu(context, ref, at,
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

/// The menu for one series, at [at] (global): a right-click on its cover, or the
/// … on its page.
Future<void> showSeriesMenu(BuildContext context, WidgetRef ref, Offset at,
    {required String id,
    required String name,
    required int issueCount,
    required String? enrichmentStatus,
    required String folderPath,
    required bool completed,
    required bool unread}) async {
  final collections = ref.read(collectionsProvider).value ?? const [];
  final queues = ref.read(queuesProvider).value ?? const [];
  final local =
      ref.read(activeSourceProvider).baseUrl.startsWith('http://127.0.0.1:');
  // Not `ref`: the shelf can scroll this item away under the open menu.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final db = ref.read(mirrorDbProvider);
  final serverUp = container.read(libraryFeaturesProvider) &&
      container.read(connectivityProvider);

  Future<void> mark(bool read) async {
    final detail = await db.watchSeriesDetail(id).first;
    if (detail != null) {
      await markWithUndo(container, messenger, detail.issues,
          read: read, name: name);
    }
  }

  /// "Add to X", or "Remove from X" when the series is [inIt].
  ShopMenuItem<Future<void> Function()> membership(String name, bool inIt,
          {required Future<void> Function() add,
          required Future<void> Function() remove,
          required bool divided}) =>
      ShopMenuItem(inIt ? remove : add, inIt ? 'Remove from $name' : 'Add to $name',
          divided: divided);

  final inCollections = container.read(collectionsProvider.notifier);
  final inQueues = container.read(queueActionsProvider);
  final choice = await showShopMenu<Future<void> Function()>(context, at, [
    if (!completed) ShopMenuItem(() => mark(true), 'Mark as Read'),
    if (!unread) ShopMenuItem(() => mark(false), 'Mark as Unread'),
    for (final (i, c) in collections.indexed)
      membership(c.name, c.seriesIds.contains(id),
          add: () => inCollections.addSeries(c.id, id),
          remove: () => inCollections.removeSeries(c.id, id),
          divided: i == 0),
    if (serverUp)
      ShopMenuItem(() async {
        if (context.mounted) await newCollection(context, seriesId: id);
      }, 'New Collection…', divided: collections.isEmpty),
    for (final (i, q) in queues.indexed)
      membership(q.name, q.seriesIds.contains(id),
          add: () => inQueues.addSeries(q, id),
          remove: () => inQueues.removeSeries(q, id),
          divided: i == 0),
    if (serverUp)
      ShopMenuItem(() async {
        if (!context.mounted) return;
        await showMatchPanel(context,
            seriesId: id, name: name, issueCount: issueCount);
      }, matchLabel(enrichmentStatus), divided: true),
    if (serverUp)
      ShopMenuItem(() async {
        final detail = await db.watchSeriesDetail(id).first;
        if (detail != null && context.mounted) {
          await showSeriesEditor(context, detail);
        }
      }, 'Edit Details…'),
    if (serverUp && local)
      ShopMenuItem(() async {
        if (context.mounted) await rescanSeries(context, container, id, name);
      }, 'Rescan'),
    if (local && folderPath.isNotEmpty)
      ShopMenuItem(
          () => container
              .read(macServerClientProvider)
              .revealInFinder(folderPath),
          'Show in Finder',
          divided: !serverUp),
  ]);
  await choice?.call();
}
