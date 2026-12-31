import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../providers/facet_provider.dart';
import '../providers/library_provider.dart';
import 'shop_parts.dart';

class FacetPickerSheet extends ConsumerStatefulWidget {
  final Color accent;

  /// On a card of its own (the Mac), not a sheet to drag: no handle, and a
  /// Done button. It lists every name there is to pick, one kind at a time.
  final bool panel;

  const FacetPickerSheet(
      {super.key, this.accent = AppTheme.accent, this.panel = false});

  @override
  ConsumerState<FacetPickerSheet> createState() => _FacetPickerSheetState();
}

class _FacetPickerSheetState extends ConsumerState<FacetPickerSheet> {
  final _expanded = <String, bool>{
    'publisher': false,
    'writer': false,
    'penciller': false,
    'genre': false,
    'year': false,
  };

  final _queries = <String, String>{
    'publisher': '',
    'writer': '',
    'penciller': '',
    'genre': '',
    'year': '',
  };

  final _searchControllers = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    for (final key in _queries.keys) {
      _searchControllers[key] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final c in _searchControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.panel) return SizedBox(height: 480, child: _body(context, null));
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: _body,
    );
  }

  /// [child] to press. In the Mac's panel Tab reaches it, Return and Space
  /// press it, and VoiceOver hears [says] and that it is a button.
  Widget _press(
      {required String says,
      required VoidCallback onTap,
      required Widget child,
      double radius = 0,
      bool? selected}) {
    if (!widget.panel) {
      return GestureDetector(
          onTap: onTap, behavior: HitTestBehavior.opaque, child: child);
    }
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: says,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          focusColor: widget.accent.withValues(alpha: 0.25),
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }

  Widget _body(BuildContext context, ScrollController? scrollController) {
    final filter = ref.watch(libraryFilterProvider);
    return Container(
        decoration: BoxDecoration(
          color: context.scheme.s2,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          children: [
            // Handle
            if (widget.panel) const SizedBox(height: 16) else Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 12),
              decoration: BoxDecoration(
                color: context.scheme.hairStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
              child: Row(
                children: [
                  Text('Filters',
                      style: TextStyle(
                          color: context.scheme.tx,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (filter.activeFilterCount > 0)
                    _press(
                      says: 'Clear All',
                      radius: 8,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ref.read(libraryFilterProvider.notifier).clearMetadataFilters();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: widget.accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: widget.accent.withValues(alpha: 0.3),
                            width: 0.5,
                          ),
                        ),
                        child: Text('Clear All',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: widget.accent)),
                      ),
                    ),
                  if (widget.panel) ...[
                    const SizedBox(width: 10),
                    ShopButton('Done', onPressed: () => Navigator.pop(context)),
                  ],
                ],
              ),
            ),
            Divider(color: context.scheme.hair, height: 1),
            // Facet sections
            Expanded(
              child: CustomScrollView(
                controller: scrollController,
                slivers: [
                  _buildFacetSection(
                    context,
                    label: 'Publisher',
                    facetKey: 'publisher',
                    currentValue: filter.publisher,
                    onSelect: (v) =>
                        ref.read(libraryFilterProvider.notifier).setPublisher(v),
                  ),
                  _buildFacetSection(
                    context,
                    label: 'Writer',
                    facetKey: 'writer',
                    currentValue: filter.writer,
                    onSelect: (v) =>
                        ref.read(libraryFilterProvider.notifier).setWriter(v),
                  ),
                  _buildFacetSection(
                    context,
                    label: 'Penciller',
                    facetKey: 'penciller',
                    currentValue: filter.penciller,
                    onSelect: (v) =>
                        ref.read(libraryFilterProvider.notifier).setPenciller(v),
                  ),
                  _buildFacetSection(
                    context,
                    label: 'Genre',
                    facetKey: 'genre',
                    currentValue: filter.genre,
                    onSelect: (v) =>
                        ref.read(libraryFilterProvider.notifier).setGenre(v),
                  ),
                  _buildFacetSection(
                    context,
                    label: 'Year',
                    facetKey: 'year',
                    currentValue: filter.yearMin?.toString(),
                    onSelect: (v) {
                      final year = int.tryParse(v ?? '');
                      ref.read(libraryFilterProvider.notifier).setYearRange(year, year);
                    },
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 40)),
                ],
              ),
            ),
          ],
        ),
      );
  }

  Widget _buildFacetSection(
    BuildContext context, {
    required String label,
    required String facetKey,
    required String? currentValue,
    required void Function(String?) onSelect,
  }) {
    final isExpanded = _expanded[facetKey] ?? false;

    final header = _press(
          says: [
            label,
            if (currentValue != null) '$currentValue selected',
            isExpanded ? 'open' : 'closed',
          ].join(', '),
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() {
              // A long list open above would push this one out of sight.
              if (widget.panel) _expanded.updateAll((_, _) => false);
              _expanded[facetKey] = !isExpanded;
            });
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Text(label, style: context.sectionHeader),
                      if (currentValue != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: widget.accent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(currentValue,
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: widget.accent),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: context.scheme.t3,
                ),
              ],
            ),
          ),
        );
    final divider = SliverToBoxAdapter(
        child: Divider(color: context.scheme.hair, height: 1));
    if (!isExpanded) {
      return SliverMainAxisGroup(
          slivers: [SliverToBoxAdapter(child: header), divider]);
    }
    final top = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [header, _searchBox(context, facetKey)]);
    return SliverMainAxisGroup(slivers: [
      // Pinned: closing the list or searching it takes no scrolling back.
      widget.panel
          ? PinnedHeaderSliver(
              child: ColoredBox(color: context.scheme.s2, child: top))
          : SliverToBoxAdapter(child: top),
      _values(context, facetKey, currentValue, onSelect),
      const SliverToBoxAdapter(child: SizedBox(height: 4)),
      divider,
    ]);
  }

  Widget _searchBox(BuildContext context, String facetKey) {
    final query = _queries[facetKey] ?? '';
    return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              color: context.scheme.s1,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: context.scheme.borderFaint,
                width: 0.5,
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 10),
                Icon(Icons.search, size: 14, color: context.scheme.t3),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchControllers[facetKey],
                    style: TextStyle(color: context.scheme.tx, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Search...',
                      hintStyle: TextStyle(color: context.scheme.t3, fontSize: 13),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (v) => setState(() => _queries[facetKey] = v),
                  ),
                ),
                if (query.isNotEmpty)
                  Semantics(
                    button: !widget.panel,
                    label: widget.panel ? null : 'Clear search',
                    child: _press(
                    says: 'Clear search',
                    radius: 14,
                    onTap: () {
                      _searchControllers[facetKey]?.clear();
                      setState(() => _queries[facetKey] = '');
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(Icons.close, size: 12, color: context.scheme.t3),
                    ),
                  ),
                  ),
              ],
            ),
          ),
        );
  }

  Widget _values(BuildContext context, String facetKey, String? currentValue,
      void Function(String?) onSelect) {
    // The panel goes on showing the rest once one is picked, to switch to.
    final facetAsync = ref.watch(
        widget.panel ? openFacetProvider(facetKey) : facetProvider(facetKey));
    final query = (_queries[facetKey] ?? '').toLowerCase();
    return facetAsync.when(
      // Picking one counts again: the list stays where it is meanwhile.
      skipLoadingOnReload: widget.panel,
      loading: () => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: widget.accent),
            ),
          ),
        ),
      ),
      error: (e, st) => _note(context, 'Failed to load'),
      data: (values) {
        final filtered = query.isEmpty
            ? values
            : [
                for (final v in values)
                  if (v.value.toLowerCase().contains(query)) v
              ];
        if (filtered.isEmpty) return _note(context, 'No results');

        final shown =
            widget.panel ? filtered : filtered.take(_sheetValues).toList();
        final any = currentValue == null ? 0 : 1;
        final more = filtered.length - shown.length;
        // Built as they scroll in: a big library has thousands of names.
        return SliverList.builder(
          itemCount: any + shown.length + (more > 0 ? 1 : 0),
          itemBuilder: (context, i) {
            if (i < any) {
              return _facetValueRow(
                context,
                label: 'Any',
                count: null,
                selected: false,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelect(null);
                },
                isAny: true,
              );
            }
            if (i - any == shown.length) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  '+$more more — search to narrow',
                  style: TextStyle(fontSize: 11, color: context.scheme.t3),
                ),
              );
            }
            final fv = shown[i - any];
            final selected = currentValue == fv.value;
            return _facetValueRow(
              context,
              label: fv.value,
              count: fv.count,
              selected: selected,
              onTap: () {
                HapticFeedback.selectionClick();
                onSelect(selected ? null : fv.value);
              },
            );
          },
        );
      },
    );
  }

  /// How many the bottom sheet lists before it says to search.
  static const _sheetValues = 8;

  Widget _note(BuildContext context, String text) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 20),
          child: Text(text,
              style: TextStyle(color: context.scheme.t3, fontSize: 12)),
        ),
      );

  Widget _facetValueRow(
    BuildContext context, {
    required String label,
    required int? count,
    required bool selected,
    required VoidCallback onTap,
    bool isAny = false,
  }) {
    return _press(
      // The words say what is selected too, whatever its role makes of it.
      says: [
        label,
        if (count != null) count == 1 ? '1 series' : '$count series',
        if (selected) 'selected',
      ].join(', '),
      selected: selected,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          children: [
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 16,
              color: selected ? widget.accent : context.scheme.t3,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: isAny
                        ? context.scheme.t3
                        : (selected ? context.scheme.tx : context.scheme.t2),
                    fontStyle: isAny ? FontStyle.italic : FontStyle.normal,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1),
            ),
            if (count != null)
              Text('$count',
                  style: TextStyle(
                      fontSize: 11,
                      color: context.scheme.t3,
                      fontFamily: '.SF Mono')),
          ],
        ),
      ),
    );
  }
}
