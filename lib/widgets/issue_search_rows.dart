import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../models/collection.dart';
import '../models/series.dart';
import '../providers/library_provider.dart';
import '../screens/reader_screen.dart';
import '../services/library_search.dart';
import 'cover_flight_route.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_series.dart' show LookIssueCover;

/// The series of the open collection; null when none is open.
Set<String>? collectionSeriesIds(
        int? collection, AsyncValue<List<Collection>> collections) =>
    collection == null
        ? null
        : collections.value
            ?.where((c) => c.id == collection)
            .firstOrNull
            ?.seriesIds
            .toSet();

/// Says that what is listed is only spelled like what was typed.
class CloseMatchLine extends ConsumerWidget {
  final String query;
  final double side;
  const CloseMatchLine({super.key, required this.query, required this.side});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final close = ref.watch(
        librarySearchProvider.select((found) => found?.close ?? false));
    return SliverToBoxAdapter(
      child: !close
          ? null
          : Padding(
              padding: EdgeInsets.fromLTRB(side, 10, side, 10),
              child: Text('Nothing matches “$query”. These are close:',
                  style: TextStyle(
                      fontSize: 15, height: 1.35, color: context.scheme.t2)),
            ),
    );
  }
}

/// The comics a Library search found by their own title, number or creators,
/// under the series it found. A tap reads one.
class IssueSearchRows extends ConsumerWidget {
  /// The open collection's series, to keep to; null for all.
  final Set<String>? among;
  final double side;
  const IssueSearchRows({super.key, this.among, required this.side});

  static List<IssueText> _of(LibraryMatches? found, Set<String>? among) => [
        for (final i in found?.issues ?? const <IssueText>[])
          if (among?.contains(i.seriesId) ?? true) i,
      ];

  /// Whether there is anything to list. Watches the search.
  static bool found(WidgetRef ref, Set<String>? among) =>
      _of(ref.watch(librarySearchProvider), among).isNotEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = _of(ref.watch(librarySearchProvider), among);
    if (issues.isEmpty) return const SliverToBoxAdapter();
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(side, 14, side, 28),
      sliver: SliverMainAxisGroup(slivers: [
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: LookHeading('Issues'),
          ),
        ),
        SliverList.builder(
          itemCount: issues.length,
          itemBuilder: (context, i) =>
              _IssueRow(issues[i], key: ValueKey(issues[i].id)),
        ),
        if (issues.length == LibrarySearch.maxIssues)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                  'The first ${LibrarySearch.maxIssues}. Type more to narrow it down.',
                  style: TextStyle(fontSize: 14.5, color: context.scheme.t2)),
            ),
          ),
      ]),
    );
  }
}

class _IssueRow extends ConsumerWidget {
  final IssueText found;
  const _IssueRow(this.found, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final detail = ref.watch(seriesDetailProvider(found.seriesId)).value;
    final issue = detail?.issues.where((i) => i.id == found.id).firstOrNull;
    // Its place is kept while the series is read from the mirror.
    if (detail == null || issue == null) return const SizedBox(height: 75);
    final name = issue.isNumbered
        ? issue.nameIn(detail.name)
        : '${detail.name}: ${issue.displayName}';
    final title = issue.title ?? '';
    void open() => _open(context, detail, issue);
    return Semantics(
      container: true,
      button: true,
      label: [name, if (title.isNotEmpty) title].join(', '),
      excludeSemantics: true,
      onTap: open,
      child: LookPress(
        scale: .985,
        onTap: open,
        child: Container(
          constraints: const BoxConstraints(minHeight: 75),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration:
              BoxDecoration(border: Border(bottom: BorderSide(color: s.hair))),
          child: Row(
            children: [
              SizedBox(
                  width: 38,
                  height: 58,
                  child: InkFrame(child: LookIssueCover(issue))),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16.5,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: s.tx)),
                    if (title.isNotEmpty)
                      Text(title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 14.5, height: 1.35, color: s.t2)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, SeriesDetail detail, SeriesIssue issue) {
    HapticFeedback.selectionClick();
    final run = detail.inReadingOrder;
    Navigator.of(context).push(readerRoute<void>(
      context,
      comicId: issue.id,
      builder: (_) => ReaderScreen(
        comicId: issue.id,
        comicPath: issue.name,
        initialPage: issue.currentPage ?? 0,
        seriesIssues: run,
        currentIssueIndex: run.indexWhere((i) => i.id == issue.id),
        seriesId: detail.id,
        seriesName: detail.name,
      ),
    ));
  }
}
