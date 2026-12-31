import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/facet_value.dart';
import '../models/library_filter.dart';
import '../providers/facet_provider.dart';
import '../providers/library_provider.dart';
import '../services/library_search.dart' show foldText;
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// What LCS calls the kinds of names in a filter or a smart list's rule.
const macKindLabels = {
  'publisher': 'Publisher',
  'writer': 'Writer',
  'penciller': 'Artist',
  'genre': 'Genre',
};

/// "1990", "1980–1989", "from 1990" or "to 1990"; null without years.
String? yearsLabel(LibraryFilter f) {
  final (from, to) = (f.yearMin, f.yearMax);
  return from == to
      ? from?.toString()
      : from == null
          ? 'to $to'
          : to == null
              ? 'from $from'
              : '$from–$to';
}

Future<void> showMacFilter(BuildContext context) =>
    showShopPanel<void>(context, child: const MacFilterPanel());

/// The Mac's Filter: every name there is, one kind open at a time, and the
/// years. Several names of a kind can be ticked; the shelves follow each tick.
class MacFilterPanel extends ConsumerStatefulWidget {
  const MacFilterPanel({super.key});

  @override
  ConsumerState<MacFilterPanel> createState() => _MacFilterPanelState();
}

class _MacFilterPanelState extends ConsumerState<MacFilterPanel> {
  /// The kind that is open: a long list above would push another out of sight.
  String? _open;
  final _search = TextEditingController();
  late final _from = TextEditingController(), _to = TextEditingController();

  LibraryFilterNotifier get _filters =>
      ref.read(libraryFilterProvider.notifier);

  @override
  void initState() {
    super.initState();
    _showYears(ref.read(libraryFilterProvider));
  }

  @override
  void dispose() {
    _search.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  void _toggleOpen(String kind) => setState(() {
        _open = _open == kind ? null : kind;
        _search.clear();
      });

  // ---- Years

  static int? _year(TextEditingController c) =>
      c.text.length == 4 ? int.parse(c.text) : null;

  /// What the two fields ask for: they can be typed the wrong way around.
  (int?, int?) get _typed {
    final (a, b) = (_year(_from), _year(_to));
    return a != null && b != null ? (math.min(a, b), math.max(a, b)) : (a, b);
  }

  void _onTyped(String _) {
    final (from, to) = _typed;
    _filters.setYearRange(from, to);
  }

  /// Puts years picked elsewhere in the fields; what is being typed stays.
  void _showYears(LibraryFilter f) {
    if (_typed == (f.yearMin, f.yearMax)) return;
    _from.text = f.yearMin?.toString() ?? '';
    _to.text = f.yearMax?.toString() ?? '';
  }

  void _pickYears(int from, int to) {
    HapticFeedback.selectionClick();
    final f = ref.read(libraryFilterProvider);
    f.yearMin == from && f.yearMax == to
        ? _filters.setYearRange(null, null)
        : _filters.setYearRange(from, to);
  }

  // ---- The panel

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final filter = ref.watch(libraryFilterProvider);
    ref.listen(libraryFilterProvider, (_, f) => _showYears(f));
    final kinds = [...LibraryFilter.nameKinds, 'year'];
    return Material(
      color: c.card,
      child: SizedBox(
        height: 520,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
            child: Row(children: [
              const Expanded(child: ShopHeading('Filter', size: 18)),
              if (filter.chipCount > 0) ...[
                ShopButton('Clear All', onPressed: () {
                  HapticFeedback.selectionClick();
                  _filters.clearMetadataFilters();
                  // Also a year that is only half typed.
                  _from.clear();
                  _to.clear();
                }),
                const SizedBox(width: 10),
              ],
              ShopButton('Done',
                  primary: true, onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Divider(height: 1, color: c.hair),
          Expanded(
            child: CustomScrollView(slivers: [
              for (final kind in kinds) _section(c, filter, kind),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _section(ShopColors c, LibraryFilter filter, String kind) {
    final open = _open == kind;
    final label = macKindLabels[kind] ?? 'Year';
    final picked =
        kind == 'year' ? [?yearsLabel(filter)] : filter.valuesOf(kind);
    final header = _Press(
      says: [
        label,
        if (picked.isNotEmpty) '${picked.join(' and ')} selected',
        open ? 'open' : 'closed',
      ].join(', '),
      onTap: () => _toggleOpen(kind),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
        child: Row(children: [
          Text(label,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: c.tx)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(picked.join(', '),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.accent)),
          ),
          const SizedBox(width: 8),
          Icon(
              open
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: c.t2),
        ]),
      ),
    );
    final line =
        SliverToBoxAdapter(child: Divider(height: 1, color: c.hair));
    if (!open) {
      return SliverMainAxisGroup(
          slivers: [SliverToBoxAdapter(child: header), line]);
    }
    return SliverMainAxisGroup(slivers: [
      // Pinned: closing the list or searching it takes no scrolling back.
      PinnedHeaderSliver(
        child: ColoredBox(
          color: c.card,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: kind == 'year' ? _yearFields(c) : _searchField(label),
                ),
              ]),
        ),
      ),
      kind == 'year' ? _decades(c, filter) : _names(c, filter, kind),
      const SliverToBoxAdapter(child: SizedBox(height: 8)),
      line,
    ]);
  }

  Widget _searchField(String label) => ShopField(
        controller: _search,
        hint: 'Search ${label.toLowerCase()}s',
        icon: Icons.search_rounded,
        onChanged: (_) => setState(() {}),
      );

  /// The rows of a kind, or why there are none.
  Widget _counted(ShopColors c, String kind,
          Widget Function(List<FacetValue> all) rows) =>
      ref.watch(openFacetProvider(kind)).when(
            // A tick counts again: the list stays where it is meanwhile.
            skipLoadingOnReload: true,
            loading: () => _note(c, 'Loading…'),
            error: (_, _) => _note(c, "Couldn't load these."),
            data: rows,
          );

  Widget _names(ShopColors c, LibraryFilter filter, String kind) =>
      _counted(c, kind, (all) {
        final picked = filter.valuesOf(kind);
        final query = foldText(_search.text);
        final there = {for (final v in all) v.value};
        final shown = [
          // Ticked, and in no series that fits the other filters.
          for (final v in picked)
            if (!there.contains(v)) FacetValue(value: v, count: 0),
          ...all,
        ].where((v) => query.isEmpty || foldText(v.value).contains(query))
            .toList();
        if (shown.isEmpty) {
          return _note(c, query.isEmpty ? 'None yet.' : 'Nothing found.');
        }
        final any = picked.isEmpty ? 0 : 1;
        // Built as they scroll in: a big library has thousands of names.
        return SliverList.builder(
          itemCount: any + shown.length,
          itemBuilder: (_, i) {
            if (i < any) {
              return _ValueRow('Any', onTap: () => _filters.clearKind(kind));
            }
            final v = shown[i - any];
            return _ValueRow(
              v.value,
              count: v.count,
              ticked: picked.contains(v.value),
              onTap: () {
                HapticFeedback.selectionClick();
                _filters.toggleValue(kind, v.value);
              },
            );
          },
        );
      });

  Widget _yearFields(ShopColors c) {
    Widget field(TextEditingController controller, String label, String hint) =>
        Expanded(
          child: ShopField(
            controller: controller,
            hint: hint,
            semanticLabel: '$label year',
            formatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            onChanged: _onTyped,
          ),
        );
    final words = TextStyle(fontSize: 13, color: c.t2);
    return Row(children: [
      ExcludeSemantics(child: Text('From', style: words)),
      const SizedBox(width: 8),
      field(_from, 'From', 'First year'),
      const SizedBox(width: 12),
      ExcludeSemantics(child: Text('to', style: words)),
      const SizedBox(width: 8),
      field(_to, 'To', 'Last year'),
    ]);
  }

  /// Each decade is one click. The one picked shows its years, to pick one.
  Widget _decades(ShopColors c, LibraryFilter filter) =>
      _counted(c, 'year', (all) {
        final counts = {
          for (final v in all)
            ?int.tryParse(v.value): v.count,
        };
        final (from, to) = (filter.yearMin, filter.yearMax);
        int decade(int year) => year - year % 10;
        final decades = {
          for (final y in counts.keys) decade(y),
          // The one picked, when nothing that fits the rest is from then.
          if (from != null && to != null && decade(from) == decade(to))
            decade(from),
        }.toList()
          ..sort((a, b) => b.compareTo(a));
        if (decades.isEmpty) return _note(c, 'None yet.');
        final any = filter.hasYears ? 1 : 0;
        return SliverList.builder(
          itemCount: any + decades.length,
          itemBuilder: (_, i) {
            if (i < any) {
              return _ValueRow('Any',
                  onTap: () => _filters.setYearRange(null, null));
            }
            final d = decades[i - any];
            final years = [
              for (final y in counts.keys)
                if (decade(y) == d) y,
            ]..sort();
            final inside =
                from != null && to != null && from >= d && to <= d + 9;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ValueRow(
                  '${d}s',
                  count: years.fold<int>(0, (n, y) => n + counts[y]!),
                  ticked: from == d && to == d + 9,
                  onTap: () => _pickYears(d, d + 9),
                ),
                if (inside && years.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(46, 2, 20, 8),
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final y in years)
                        _YearButton(y,
                            count: counts[y]!,
                            on: from == y && to == y,
                            // Again goes back to the whole decade.
                            onTap: () => from == y && to == y
                                ? _pickYears(d, d + 9)
                                : _pickYears(y, y)),
                    ]),
                  ),
              ],
            );
          },
        );
      });

  Widget _note(ShopColors c, String text) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
          child: Text(text, style: TextStyle(fontSize: 13, color: c.t2)),
        ),
      );
}

/// [child] to press: Tab reaches it, Return and Space press it, and VoiceOver
/// hears [says] and that it is a button. In words, because a ticked state on
/// top of them would be said twice.
class _Press extends ConsumerWidget {
  final String says;
  final VoidCallback onTap;
  final Widget child;
  const _Press({required this.says, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      container: true,
      button: true,
      label: says,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          hoverColor: c.tx.withValues(alpha: 0.05),
          focusColor: c.accent.withValues(alpha: 0.25),
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }
}

class _ValueRow extends ConsumerWidget {
  final String label;

  /// Null on Any, which unticks the rest.
  final int? count;
  final bool ticked;
  final VoidCallback onTap;
  const _ValueRow(this.label,
      {this.count, this.ticked = false, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return _Press(
      says: [
        label,
        if (count case final n?) n == 1 ? '1 series' : '$n series',
        if (ticked) 'selected',
      ].join(', '),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 5, 20, 5),
        child: Row(children: [
          SizedBox(
            width: 16,
            height: 16,
            child: count == null
                ? null
                : DecoratedBox(
                    decoration: BoxDecoration(
                      color: ticked ? c.accent : c.field,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                          color: ticked ? c.accent : c.buttonBorder),
                    ),
                    child: ticked
                        ? Icon(Icons.check_rounded,
                            size: 13, color: c.onAccent)
                        : null,
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    fontWeight: ticked ? FontWeight.w600 : FontWeight.w400,
                    color: count == null ? c.t2 : c.tx)),
          ),
          if (count case final n?)
            Text('$n', style: TextStyle(fontSize: 12.5, color: c.t2)),
        ]),
      ),
    );
  }
}

/// One year of the decade that is picked.
class _YearButton extends ConsumerWidget {
  final int year, count;
  final bool on;
  final VoidCallback onTap;
  const _YearButton(this.year,
      {required this.count, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      container: true,
      button: true,
      label: [
        '$year',
        count == 1 ? '1 series' : '$count series',
        if (on) 'selected',
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? c.accent : c.button,
        shape: StadiumBorder(
            side: BorderSide(color: on ? c.accent : c.buttonBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          focusColor: c.accent.withValues(alpha: 0.25),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Text('$year',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                    color: on ? c.onAccent : c.tx)),
          ),
        ),
      ),
    );
  }
}
