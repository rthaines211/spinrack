import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../models/collection.dart';
import '../models/library_filter.dart';
import '../models/series.dart';
import '../models/smart_filter.dart';
import '../providers/accent_provider.dart';
import '../providers/collection_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/facet_provider.dart';
import '../providers/grid_density_provider.dart';
import '../providers/library_mode_provider.dart';
import '../providers/library_provider.dart';
import '../providers/providers.dart';
import '../providers/smart_filter_provider.dart';
import '../services/device_lock.dart' show canLockSeries;
import '../services/series_people.dart';
import 'connectivity_overlay.dart';
import 'look_controls.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'series_lock.dart';
import 'smart_filter_editor.dart';
import 'sort_picker_sheet.dart';
import 'sync_progress_view.dart';

/// Look D's Library: its header, cover tiles, and the View and Filter sheets.
/// `LibraryScreen` puts them together.

/// The page's side margin: wider on an iPad.
double lookMargin(BuildContext context) =>
    LayoutBreakpoint.isTablet(context) ? 28 : 20;

/// A comic cover's shape, height over width.
const lookCoverShape = 1.54;

/// Read, on a cover: blue on white with an ink line, whatever the cover.
const _progressBlue = Color(0xFF0A62C9);

/// Rows of whole covers with room for the words under them. The words grow
/// with the system text size, so the height can't be a fixed ratio.
class LookGridDelegate extends SliverGridDelegate {
  /// How many across; null fits as many of [minWidth] as there is room for.
  final int? columns;
  final double minWidth, gap, rowGap, words;

  const LookGridDelegate(
      {this.columns,
      this.minWidth = 78,
      this.gap = 12,
      this.rowGap = 14,
      required this.words});

  int columnsFor(double width) =>
      columns ?? math.max(1, ((width + gap) / (minWidth + gap)).floor());

  double _tile(double width) {
    final n = columnsFor(width);
    return math.max(0, (width - gap * (n - 1)) / n);
  }

  /// One row and the space under it.
  double rowExtent(double width) =>
      _tile(width) * lookCoverShape + words + rowGap;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent, tile = _tile(width);
    return SliverGridRegularTileLayout(
      crossAxisCount: columnsFor(width),
      mainAxisStride: rowExtent(width),
      crossAxisStride: tile + gap,
      childMainAxisExtent: rowExtent(width) - rowGap,
      childCrossAxisExtent: tile,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(LookGridDelegate old) =>
      old.columns != columns ||
      old.minWidth != minWidth ||
      old.gap != gap ||
      old.rowGap != rowGap ||
      old.words != words;
}

/// The words under a tile grow with the text size up to here; past it two
/// lines under a small cover would be a few letters each.
TextScaler lookTileScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);

double _titleSize(int density) => switch (density) { 2 => 15, 3 => 13.5, _ => 12.5 };

/// The Library's grid at [density]: [columns] across.
/// [facts]: room for that many lines of [lookSeriesFacts].
LookGridDelegate lookLibraryGrid(BuildContext context,
    {required int columns, required int density, int facts = 0}) {
  final t = lookTileScaler(context);
  final tablet = LayoutBreakpoint.isTablet(context);
  return LookGridDelegate(
    columns: columns,
    gap: tablet ? 16 : 12,
    words: _tileWords(t, density, facts),
  );
}

/// Room under a cover for a two-line name and the lines after it.
double _tileWords(TextScaler t, int density, int facts) => (8 +
        t.scale(_titleSize(density)) * 1.22 * 2 +
        t.scale(13) * 1.3 * (1 + facts) +
        2)
    .ceilToDouble();

/// What the metadata says about a series, for the lines under its cover: when
/// it began and who published it, who wrote and drew it, its genres. A line
/// with nothing to say is left out. [publisher] is false where a heading over
/// it already says so.
List<String> lookSeriesFacts(Series s, {bool publisher = true}) {
  final credits = creditLines(seriesPeople(s.creators, s.writer, s.penciller));
  String who(String label) =>
      (credits[label] ?? const []).map((p) => p.name).join(', ');
  final by = who(writtenBy), art = who(artBy);
  return [
    [
      // First, so a long publisher can't push it off.
      if (s.startYear ?? s.year case final year?) '$year',
      if (publisher && (s.publisher ?? '').isNotEmpty) s.publisher!,
    ].join(', '),
    if (by.isNotEmpty) 'By $by',
    if (art.isNotEmpty) 'Art by $art',
    s.genres.join(', '),
  ].where((line) => line.isNotEmpty).toList();
}

/// What the line under a series says.
String lookSeriesLine(Series s, {int? onDevice}) {
  if ((onDevice ?? 0) > 0) return '$onDevice on ${LayoutBreakpoint.deviceNoun}';
  if (s.isCompleted) return 'Read';
  if (s.readCount > 0) return '${s.readCount} of ${s.issueCount} read';
  if (s.isInProgress) return 'Reading';
  return s.issueCount == 1 ? '1 issue' : '${s.issueCount} issues';
}

/// Reading progress along the foot of a cover.
class LookProgressFoot extends StatelessWidget {
  final double value;
  const LookProgressFoot(this.value, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        height: 8,
        alignment: Alignment.centerLeft,
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: lookInk, width: 2)),
        ),
        child: AnimatedFractionallySizedBox(
          duration: lookTime(context, lookMove),
          curve: lookCurve,
          // Just started still shows.
          widthFactor: value.clamp(.04, 1),
          child: const ColoredBox(
              color: _progressBlue, child: SizedBox.expand()),
        ),
      );
}

/// A small framed mark in a cover's corner: an icon, or a word.
class LookMark extends ConsumerWidget {
  final IconData? icon;
  final String? word;

  /// White for "read"; the highlight color for what wants noticing.
  final bool plain;
  const LookMark.icon(IconData this.icon, {super.key, this.plain = false})
      : word = null;
  const LookMark.word(String this.word, {super.key})
      : icon = null,
        plain = false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = plain ? Colors.white : ref.watch(highlightProvider);
    final on = Scheme.onAccent(fill);
    return Container(
      height: 21,
      constraints: const BoxConstraints(minWidth: 21),
      padding: EdgeInsets.symmetric(horizontal: word == null ? 0 : 5),
      alignment: word == null ? Alignment.center : null,
      width: word == null ? 21 : null,
      decoration: BoxDecoration(
          color: fill, border: Border.all(color: lookInk, width: 2)),
      child: word == null
          ? Icon(icon, size: 14, color: on)
          : Center(
              widthFactor: 1,
              child: Text(word!,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                      fontSize: 11,
                      height: 1,
                      fontWeight: FontWeight.w800,
                      color: on)),
            ),
    );
  }
}

/// A cover in its ink frame with the marks look D puts on it.
class LookCover extends StatelessWidget {
  final Widget image;
  final bool read, isNew, downloaded;

  /// Null for no bar.
  final double? progress;
  final Widget? corner;

  const LookCover({
    super.key,
    required this.image,
    this.read = false,
    this.isNew = false,
    this.downloaded = false,
    this.progress,
    this.corner,
  });

  @override
  Widget build(BuildContext context) => InkFrame(
        color: context.scheme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Read is softer, so what's left to read stands out.
            AnimatedOpacity(
                duration: lookTime(context, lookMove),
                opacity: read ? .6 : 1,
                child: image),
            if (isNew)
              const Positioned(
                  top: -2, left: -2, child: LookMark.word('NEW')),
            Positioned(
              top: -2,
              right: -2,
              child: LookPop(
                child: read
                    ? const LookMark.icon(Icons.check_rounded,
                        key: ValueKey('read'), plain: true)
                    : downloaded
                        ? const LookMark.icon(Icons.arrow_downward_rounded,
                            key: ValueKey('here'))
                        : const SizedBox.shrink(key: ValueKey('none')),
              ),
            ),
            if (corner != null) Positioned(left: 0, bottom: 0, child: corner!),
            if (progress != null)
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LookProgressFoot(progress!)),
          ],
        ),
      );
}

/// One series: its whole cover, name, and how far you are.
class LookSeriesTile extends StatelessWidget {
  final Series series;
  final Widget cover;
  final int density;

  /// See `SeriesGridTile.onDevice`.
  final int? onDevice;
  final bool showNewBadge;

  /// See [lookSeriesFacts], and how many lines of them the grid has room for.
  final List<String> facts;
  final int factLines;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const LookSeriesTile({
    super.key,
    required this.series,
    required this.cover,
    required this.density,
    required this.onDevice,
    required this.showNewBadge,
    this.facts = const [],
    this.factLines = 0,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.scheme, t = lookTileScaler(context);
    final line = lookSeriesLine(series, onDevice: onDevice);
    final tile = LookPress(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LookSeriesHero(
              seriesId: series.id,
              child: LookCover(
                image: cover,
                read: series.isCompleted,
                isNew: showNewBadge && series.isNew,
                progress: series.isInProgress ? series.progress : null,
              ),
            ),
          ),
          // A fixed height, so covers in a row match whatever their names.
          Container(
            height: _tileWords(t, density, factLines),
            padding: const EdgeInsets.only(top: 6),
            clipBehavior: Clip.hardEdge,
            decoration: const BoxDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: Text(series.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textScaler: t,
                      style: TextStyle(
                          fontSize: _titleSize(density),
                          height: 1.22,
                          fontWeight: FontWeight.w600,
                          color: s.tx)),
                ),
                const SizedBox(height: 1),
                for (final words in [line, ...facts])
                  Text(words,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: t,
                      style:
                          TextStyle(fontSize: 13, height: 1.3, color: s.t2)),
              ],
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: [
        series.name,
        line,
        ...facts,
        if (showNewBadge && series.isNew) 'new',
        if (onDevice == 0) 'not downloaded',
      ].join(', '),
      onTap: onTap,
      onLongPress: onLongPress,
      child:
          onDevice == 0 ? Opacity(opacity: 0.4, child: tile) : tile,
    );
  }
}

/// The Library's heading, search, view and filter buttons, and its views.
class LookLibraryHeader extends ConsumerStatefulWidget {
  final TextEditingController controller;
  final int? count;

  /// Import, on the local source.
  final Widget? extra;
  final bool narrow;

  const LookLibraryHeader(
      {super.key,
      required this.controller,
      required this.count,
      this.extra,
      this.narrow = false});

  @override
  ConsumerState<LookLibraryHeader> createState() => _LookLibraryHeaderState();
}

class _LookLibraryHeaderState extends ConsumerState<LookLibraryHeader> {
  late bool _searching = widget.controller.text.isNotEmpty;

  void _open() {
    setState(() => _searching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(librarySearchFocusProvider).requestFocus();
    });
  }

  void _close() {
    widget.controller.clear();
    ref.read(libraryFilterProvider.notifier).setQuery('');
    ref.read(librarySearchFocusProvider).unfocus();
    setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    // A query cleared from elsewhere (Clear search and filters) closes it.
    ref.listen(libraryFilterProvider.select((f) => f.query), (was, now) {
      if (now.isEmpty && was != '' && widget.controller.text.isNotEmpty) {
        widget.controller.clear();
        setState(() => _searching = false);
      }
    });
    final filter = ref.watch(libraryFilterProvider);
    final margin = lookMargin(context);
    final tablet = LayoutBreakpoint.isTablet(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
            height: MediaQuery.paddingOf(context).top +
                offlineStripRoom(context, ref) +
                (tablet ? 14 : 4)),
        Padding(
          padding: EdgeInsets.fromLTRB(margin, 0, _searching ? margin - 8 : 8, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: _searching ? _search(context) : _title(context, filter),
          ),
        ),
        const _Views(),
        if (filter.activeFilterCount > 0) _Filters(filter),
        Padding(
          padding: EdgeInsets.fromLTRB(margin, 0, margin, 4),
          child: const SyncIndicator.strip(),
        ),
      ],
    );
  }

  Widget _title(BuildContext context, LibraryFilter filter) {
    final big = LayoutBreakpoint.isTablet(context) && !widget.narrow;
    return Row(
      children: [
        Expanded(
          child: MediaQuery.withClampedTextScaling(
            // Three or four buttons share this row with it on a small phone.
            maxScaleFactor: MediaQuery.sizeOf(context).width < 375 ? 1 : 1.35,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                LookHeading('Library',
                    fontSize: big
                        ? 50
                        : MediaQuery.sizeOf(context).width < 375
                            ? 34
                            : 38,
                    maxLines: 1),
                // No room beside four buttons on the smallest phone.
                if (widget.count != null &&
                    (widget.extra == null ||
                        MediaQuery.sizeOf(context).width >= 375)) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text('${widget.count}',
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        semanticsLabel: '${widget.count} series',
                        style:
                            TextStyle(fontSize: 16, color: context.scheme.t2)),
                  ),
                ],
                const SizedBox(width: 10),
                const Flexible(child: SyncIndicator()),
              ],
            ),
          ),
        ),
        if (widget.extra != null) widget.extra!,
        LookIconButton(Icons.search_rounded, label: 'Search', onTap: _open),
        LookIconButton(Icons.sort_rounded,
            label: 'View and sort',
            onTap: () =>
                showLookSheet<void>(context, (_) => const LookViewSheet())),
        LookIconButton(Icons.tune_rounded,
            label: filter.activeFilterCount == 0
                ? 'Filter'
                : 'Filter, ${filter.activeFilterCount} on',
            active: filter.activeFilterCount > 0,
            onTap: () =>
                showLookSheet<void>(context, (_) => const LookFilterSheet())),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _search(BuildContext context) => Row(
        children: [
          Expanded(
            child: LookField(
              controller: widget.controller,
              focusNode: ref.watch(librarySearchFocusProvider),
              hint: 'Series, issue or creator',
              onChanged: (v) =>
                  ref.read(libraryFilterProvider.notifier).setQuery(v),
            ),
          ),
          TextButton(
            onPressed: _close,
            style: TextButton.styleFrom(
                foregroundColor: context.scheme.tx,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10)),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.35,
              child: const Text('Cancel',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      );
}

/// A text field in an ink frame, with Clear once there is something in it.
class LookField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;
  final ValueChanged<String> onChanged;

  const LookField(
      {super.key,
      required this.controller,
      this.focusNode,
      required this.hint,
      required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.only(left: 11),
      decoration: BoxDecoration(border: Border.all(color: s.ink, width: 2)),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 21, color: s.t2),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              cursorColor: s.tx,
              style: TextStyle(fontSize: 17, color: s.tx),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(fontSize: 17, color: s.t2),
                hintMaxLines: 1,
                // The box around it is the frame; the theme's would be a second.
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
              onChanged: onChanged,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox(width: 11)
                : LookIconButton(Icons.close_rounded,
                    label: 'Clear search',
                    size: 20,
                    onTap: () {
                      controller.clear();
                      onChanged('');
                    }),
          ),
        ],
      ),
    );
  }
}

/// All, In progress, Unread and On this device, then the smart filters and
/// collections a Gutter server keeps.
class _Views extends ConsumerWidget {
  const _Views();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(libraryFilterProvider.select((f) => f.status));
    final view = ref.watch(librarySmartFilterProvider);
    final collection = ref.watch(activeCollectionProvider);
    final server = ref.watch(isCustomSourceProvider);
    // Smart filters and collections need the server.
    final online = server && ref.watch(connectivityProvider);
    final filters = online
        ? ref.watch(smartFilterListProvider).value ?? const <SmartFilter>[]
        : const <SmartFilter>[];
    final collections = online
        ? ref.watch(shownCollectionsProvider).value ?? const <Collection>[]
        : const <Collection>[];
    final smart = view.startsWith('smart:');
    final margin = lookMargin(context);

    void show(String status, {int? filter, int? collection}) {
      final smartFilter = ref.read(librarySmartFilterProvider.notifier);
      filter == null ? smartFilter.clear() : smartFilter.select(filter);
      ref.read(activeCollectionProvider.notifier).select(collection);
      ref.read(libraryFilterProvider.notifier).setStatus(status);
    }

    final locks = canLockSeries && ref.watch(lockedCountProvider) > 0;
    final views = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(margin, 2, margin, 6),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.6,
        child: Row(
          children: [
            for (final (value, label) in [
              ('all', 'All'),
              ('in_progress', 'In progress'),
              ('unread', 'Unread'),
              ('on_device', 'On ${LayoutBreakpoint.deviceNoun}'),
            ])
              LookChip(label,
                  on: !smart && collection == null && status == value,
                  onTap: () => show(value)),
            for (final f in filters)
              LookChip(f.name,
                  icon: Icons.filter_list_rounded,
                  on: view == 'smart:${f.id}',
                  onTap: () => view == 'smart:${f.id}'
                      ? show('all')
                      : show('all', filter: f.id),
                  onLongPress: () => _editFilter(context, ref, f)),
            for (final c in collections)
              LookChip(c.name,
                  icon: Icons.bookmark_rounded,
                  on: !smart && collection == c.id,
                  onTap: () => collection == c.id
                      ? show('all')
                      : show('all', collection: c.id)),
            if (server)
              LookIconButton(Icons.add_rounded,
                  label: 'New smart filter',
                  size: 22,
                  onTap: () => _openEditor(context)),
          ],
        ),
      ),
    );
    if (!locks) return views;
    // Beside the views, not among them: it stays put while they scroll.
    return Row(children: [
      Expanded(child: views),
      Container(width: 2, height: 26, color: context.scheme.ink),
      Padding(
        padding: EdgeInsets.fromLTRB(8, 2, margin, 6),
        child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.35, child: const LockedButton()),
      ),
    ]);
  }

  static void _openEditor(BuildContext context, [SmartFilter? existing]) =>
      showLookSheet<void>(
          context, (_) => SmartFilterEditor(existing: existing));

  void _editFilter(BuildContext context, WidgetRef ref, SmartFilter f) =>
      showLookSheet<void>(
        context,
        (sheet) => LookSheet(
          title: f.name,
          child: Column(children: [
            const LookRule(),
            LookRow('Edit', icon: Icons.edit_outlined, onTap: () {
              Navigator.pop(sheet);
              _openEditor(context, f);
            }),
            LookRow('Delete',
                icon: Icons.delete_outline_rounded,
                color: context.scheme.dark
                    ? const Color(0xFFFF8A7E)
                    : const Color(0xFFB3261E), onTap: () async {
              Navigator.pop(sheet);
              await ref.read(smartFilterNotifierProvider.notifier).delete(f.id);
              if (ref.read(librarySmartFilterProvider) == 'smart:${f.id}') {
                ref.read(librarySmartFilterProvider.notifier).clear();
              }
            }),
          ]),
        ),
      );
}

/// The filters that are on, each with a way off.
class _Filters extends ConsumerWidget {
  final LibraryFilter filter;
  const _Filters(this.filter);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    final on = Scheme.onAccent(fill);
    final n = ref.read(libraryFilterProvider.notifier);
    final (min, max) = (filter.yearMin, filter.yearMax);
    final margin = lookMargin(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(margin, 0, margin, 6),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.6,
        child: Row(
          children: [
            for (final (label, off) in [
              if (filter.publisher != null)
                (filter.publisher!, () => n.setPublisher(null)),
              if (filter.writer != null)
                (filter.writer!, () => n.setWriter(null)),
              if (filter.penciller != null)
                (filter.penciller!, () => n.setPenciller(null)),
              if (filter.genre != null) (filter.genre!, () => n.setGenre(null)),
              if (min != null || max != null)
                (
                  min == max
                      ? '$min'
                      : max == null
                          ? 'From $min'
                          : min == null
                              ? 'Up to $max'
                              : '$min to $max',
                  () => n.setYearRange(null, null)
                ),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Semantics(
                  container: true,
                  button: true,
                  label: 'Remove filter $label',
                  excludeSemantics: true,
                  onTap: off,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: off,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 6, 7, 6),
                          decoration: BoxDecoration(
                              color: fill,
                              border: Border.all(color: lookInk, width: 2)),
                          child: Row(children: [
                            Text(label,
                                style: TextStyle(
                                    fontSize: 14.5,
                                    height: 1.2,
                                    fontWeight: FontWeight.w700,
                                    color: on)),
                            const SizedBox(width: 5),
                            Icon(Icons.close_rounded, size: 17, color: on),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            LookChip('Clear', on: false, onTap: n.clearMetadataFilters),
          ],
        ),
      ),
    );
  }
}

/// View, cover size and sort, in one sheet.
class LookViewSheet extends ConsumerWidget {
  const LookViewSheet({super.key});

  /// Which end comes first, in words, for ascending and descending.
  static const _ends = {
    'name': ('A first', 'Z first'),
    'publisher': ('A first', 'Z first'),
    'recent': ('Oldest first', 'Newest first'),
    'recently_read': ('Oldest first', 'Latest first'),
    'year': ('Oldest first', 'Newest first'),
    'issue_count': ('Fewest first', 'Most first'),
    'unread_count': ('Fewest first', 'Most first'),
    'progress': ('Least first', 'Most first'),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final filter = ref.watch(libraryFilterProvider);
    final byName = filter.sort == 'name' && filter.order == 'asc';
    final mode = ref.watch(libraryModeProvider);
    Widget label(String text) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: Text(text,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: s.tx)),
        );
    return LookSheet(
      title: 'View and sort',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          label('View'),
          LookSegments(
            options: const [
              (LibraryMode.sectioned, 'A–Z'),
              (LibraryMode.publisher, 'Publisher'),
              (LibraryMode.flat, 'Grid'),
            ],
            // Letters only head a list in name order: any other sort is a
            // plain grid, so say so.
            value: mode == LibraryMode.sectioned && !byName
                ? LibraryMode.flat
                : mode,
            onChanged: (m) {
              ref.read(libraryModeProvider.notifier).select(m);
              if (m == LibraryMode.sectioned && !byName) {
                ref.read(libraryFilterProvider.notifier)
                  ..setSort('name')
                  ..setOrder('asc');
              }
            },
          ),
          label('Cover size'),
          LookSegments(
            options: const [(2, 'Large'), (3, 'Medium'), (4, 'Small')],
            value: ref.watch(gridDensityProvider),
            onChanged: ref.read(gridDensityProvider.notifier).select,
          ),
          label('Sort by'),
          const LookRule(),
          for (final o in SortPickerSheet.options)
            LookRow(
              o.label[0] + o.label.substring(1).toLowerCase(),
              bold: o.key == filter.sort,
              selected: o.key == filter.sort,
              trailing: o.key != filter.sort
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                          filter.order == 'asc'
                              ? _ends[o.key]!.$1
                              : _ends[o.key]!.$2,
                          style: TextStyle(fontSize: 14.5, color: s.t2)),
                      const SizedBox(width: 6),
                      Icon(Icons.swap_vert_rounded, size: 21, color: s.tx),
                    ]),
              onTap: () {
                final n = ref.read(libraryFilterProvider.notifier);
                if (o.key == filter.sort) {
                  n.setOrder(filter.order == 'asc' ? 'desc' : 'asc');
                } else {
                  n
                    ..setSort(o.key)
                    ..setOrder(SortPickerSheet.defaultOrderFor(o.key));
                }
              },
            ),
        ],
      ),
    );
  }
}

/// Publisher, writer, penciller, genre and year, one list at a time.
class LookFilterSheet extends ConsumerStatefulWidget {
  const LookFilterSheet({super.key});

  @override
  ConsumerState<LookFilterSheet> createState() => _LookFilterSheetState();
}

class _LookFilterSheetState extends ConsumerState<LookFilterSheet> {
  static const _facets = [
    ('publisher', 'Publisher', 'publishers'),
    ('writer', 'Writer', 'writers'),
    ('penciller', 'Penciller', 'pencillers'),
    ('genre', 'Genre', 'genres'),
    ('year', 'Year', 'years'),
  ];

  final _query = TextEditingController();
  String _facet = 'publisher';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String? _picked(LibraryFilter f, String facet) => switch (facet) {
        'publisher' => f.publisher,
        'writer' => f.writer,
        'penciller' => f.penciller,
        'genre' => f.genre,
        _ => f.yearMin?.toString(),
      };

  void _pick(String? value) {
    final n = ref.read(libraryFilterProvider.notifier);
    switch (_facet) {
      case 'publisher':
        n.setPublisher(value);
      case 'writer':
        n.setWriter(value);
      case 'penciller':
        n.setPenciller(value);
      case 'genre':
        n.setGenre(value);
      default:
        final year = int.tryParse(value ?? '');
        n.setYearRange(year, year);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final filter = ref.watch(libraryFilterProvider);
    final values = ref.watch(openFacetProvider(_facet));
    final picked = _picked(filter, _facet);
    final count = ref.watch(libraryProvider).value?.length;
    final plural = _facets.firstWhere((f) => f.$1 == _facet).$3;
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Text(text, style: TextStyle(fontSize: 16, color: s.t2)),
        );
    return LookSheet(
      title: 'Filters',
      scrolls: true,
      footer: Row(
        children: [
          if (filter.activeFilterCount > 0) ...[
            Expanded(
              flex: 2,
              child: LookPlainButton('Clear all',
                  onTap: ref
                      .read(libraryFilterProvider.notifier)
                      .clearMetadataFilters),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            flex: 3,
            child: LookButton(
              label: count == null ? 'Show series' : 'Show $count',
              semanticLabel: count == null ? null : 'Show $count series',
              colors: highlightStripe(ref),
              onTap: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
      child: SizedBox(
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Row(children: [
                for (final (key, label, _) in _facets)
                  LookChip(label,
                      icon: _picked(filter, key) == null
                          ? null
                          : Icons.check_rounded,
                      on: key == _facet,
                      onTap: () => setState(() {
                            _facet = key;
                            _query.clear();
                          })),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: LookField(
                  controller: _query,
                  hint: 'Search $plural',
                  onChanged: (_) => setState(() {})),
            ),
            const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: LookRule()),
            Expanded(
              child: values.when(
                skipLoadingOnReload: true,
                loading: () => note('Reading your library…'),
                error: (_, _) => note("Couldn't read the $plural."),
                data: (all) {
                  final q = _query.text.trim().toLowerCase();
                  final shown = [
                    for (final v in all)
                      if (q.isEmpty || v.value.toLowerCase().contains(q)) v,
                  ];
                  if (shown.isEmpty) {
                    return note(q.isEmpty
                        ? 'Your comics list no $plural.'
                        : 'Nothing called “${_query.text.trim()}”.');
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final v = shown[i], on = v.value == picked;
                      return LookRow(
                        v.value,
                        bold: on,
                        selected: on,
                        leading: LookTick(on),
                        trailing: Text('${v.count}',
                            style: TextStyle(fontSize: 15, color: s.t2)),
                        onTap: () => _pick(on ? null : v.value),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
