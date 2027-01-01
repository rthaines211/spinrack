import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/series.dart';
import '../providers/mac_sizes.dart';
import 'cut_text.dart';
import 'path_text.dart';
import 'series_shelves.dart';
import 'shop_parts.dart';

/// Series as rows in columns, for someone with more of them than covers can
/// show at once. What a row does is [SeriesOnShelf]'s, as for a cover.

/// A column: what [sortSeriesBy] takes for it, its name, and its width; those
/// without one share what is left.
enum SeriesColumn {
  name('name', 'Name', null, 3),
  publisher('publisher', 'Publisher', null, 2),
  year('year', 'Year', 62, 0),
  issues('issue_count', 'Issues', 70, 0),
  read('progress', 'Read', 110, 0),
  folder('folder', 'Folder', null, 3);

  const SeriesColumn(this.sort, this.label, this.width, this.flex);
  final String sort, label;
  final double? width;
  final int flex;
}

const _side = 24.0, _pad = 10.0;

/// The columns a list this wide has room for. The folder goes first, then the
/// publisher.
Set<SeriesColumn> seriesColumns(BuildContext context, double width) {
  final room = width / grown(context, 1);
  return {
    for (final c in SeriesColumn.values)
      if (switch (c) {
        SeriesColumn.folder => room >= 820,
        SeriesColumn.publisher => room >= 560,
        _ => true,
      })
        c,
  };
}

Widget _cells(BuildContext context, Set<SeriesColumn> columns,
        Widget Function(SeriesColumn) cell) =>
    Row(children: [
      for (final c in columns)
        if (c.width case final w?)
          SizedBox(width: grown(context, w), child: cell(c))
        else
          Expanded(
            flex: c.flex,
            child: Padding(
                padding: const EdgeInsets.only(right: 14), child: cell(c)),
          ),
    ]);

/// The names of the columns, over the list: a press sorts by one, another press
/// the other way.
class SeriesListHeader extends ConsumerWidget {
  const SeriesListHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final sorted = seriesSort(ref);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _side + _pad),
      child: LayoutBuilder(
        builder: (context, box) => _cells(
            context, seriesColumns(context, box.maxWidth + 2 * (_side + _pad)),
            (column) {
          final on = sorted.contains(column.sort);
          final down = sorted.contains('desc');
          void sort() => on
              ? sortSeriesBy(ref, down ? 'asc' : 'desc')
              : sortSeriesBy(ref, column.sort);
          return Semantics(
            container: true,
            button: true,
            label: 'Sort by ${column.label}'
                '${on ? down ? ', sorted descending' : ', sorted ascending' : ''}',
            excludeSemantics: true,
            onTap: sort,
            child: InkWell(
              onTap: sort,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(children: [
                  Flexible(
                    child: Text(column.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: on ? c.tx : c.t2)),
                  ),
                  if (on)
                    Icon(down ? Icons.arrow_downward : Icons.arrow_upward,
                        size: 12, color: c.t2),
                ]),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// A sliver of [series] as rows.
class SeriesList extends StatefulWidget {
  final List<Series> series;
  final FocusNode Function(String seriesId)? focusNodeFor;
  const SeriesList({super.key, required this.series, this.focusNodeFor});

  @override
  State<SeriesList> createState() => SeriesListState();
}

class SeriesListState extends State<SeriesList> {
  double get _row => grown(context, 30);

  /// Scrolls until row [i] is on screen, if it isn't already. Nothing is above
  /// the list in its scroll view.
  void reveal(int i) {
    final position = Scrollable.of(context).position;
    final top = i * _row;
    final to = position.pixels
        .clamp(top + _row - position.viewportDimension, top)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (to != position.pixels) position.jumpTo(to);
  }

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
        builder: (context, box) {
          final columns = seriesColumns(context, box.crossAxisExtent);
          final series = widget.series;
          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(_side, 0, _side, 24),
            sliver: SliverFixedExtentList.builder(
              itemExtent: _row,
              itemCount: series.length,
              itemBuilder: (_, i) => SeriesOnShelf(
                key: ValueKey('series-${series[i].id}'),
                series: series[i],
                selectable: true,
                row: (columns: columns, striped: i.isOdd),
                focusNode: widget.focusNodeFor?.call(series[i].id),
              ),
            ),
          );
        },
      );
}

/// One series' cells. [line] is what its cover's label would say.
class SeriesLine extends ConsumerWidget {
  final Series series;
  final Set<SeriesColumn> columns;
  final bool striped, selected, offline, fresh;
  final int stars;

  /// The comic in it that the search found.
  final String? found;
  const SeriesLine({
    super.key,
    required this.series,
    required this.columns,
    this.striped = false,
    this.selected = false,
    this.offline = false,
    this.fresh = false,
    this.stars = 0,
    this.found,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final s = series;
    final quiet = TextStyle(fontSize: 13, color: c.t2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: _pad),
      color: selected
          ? c.accent.withValues(alpha: 0.22)
          : striped
              ? c.field
              : null,
      child: _cells(
        context,
        columns,
        (column) => switch (column) {
          SeriesColumn.name => Row(children: [
              Flexible(
                child: CutText(
                    (found ?? '').isEmpty ? s.name : '${s.name}: $found',
                    style: TextStyle(
                        fontSize: 13, color: offline ? c.t2 : c.tx)),
              ),
              if (fresh) ...[
                const SizedBox(width: 6),
                Text('New',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: c.tx)),
              ],
              if (stars > 0) ...[
                const SizedBox(width: 6),
                Text('$stars', style: quiet),
                Icon(Icons.star_rounded, size: 13, color: c.accent),
              ],
            ]),
          SeriesColumn.publisher => CutText(s.publisher ?? '', style: quiet),
          SeriesColumn.year =>
            Text('${s.startYear ?? s.year ?? ''}', maxLines: 1, style: quiet),
          SeriesColumn.issues =>
            Text('${s.issueCount}', maxLines: 1, style: quiet),
          SeriesColumn.read => Text(
              offline
                  ? 'Offline'
                  : s.isCompleted
                      ? 'Read'
                      : s.isInProgress
                          ? '${s.readCount} of ${s.issueCount}'
                          : '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: quiet),
          SeriesColumn.folder => s.folderPath.isEmpty
              ? const SizedBox.shrink()
              : PathText(s.folderPath, style: quiet),
        },
      ),
    );
  }
}

/// Covers on shelves, or the list.
class SeriesListButton extends ConsumerWidget {
  const SeriesListButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(seriesAsListProvider);
    return ShopIconButton(
      list ? Icons.grid_view_rounded : Icons.view_list_rounded,
      list ? 'Show covers' : 'Show as a list',
      onPressed: (_) => ref.read(seriesAsListProvider.notifier).set(!list),
    );
  }
}
