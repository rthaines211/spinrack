import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../providers/mac_data_file_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_lookups_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/review_provider.dart';
import '../providers/source_provider.dart';
import '../services/api_error.dart';
import 'accept_likely.dart';
import 'data_file_problem.dart';
import 'issues_table.dart';
import 'match_key_form.dart';
import 'match_picker.dart';
import 'shop_parts.dart';

/// The Mac's Inbox: the series LCS isn't sure about in a list on the left, and
/// what the chosen one could be on the right. Deciding takes it off the list
/// and opens the next.
class MacInbox extends ConsumerStatefulWidget {
  const MacInbox({super.key});

  @override
  ConsumerState<MacInbox> createState() => _MacInboxState();
}

class _MacInboxState extends ConsumerState<MacInbox> {
  String? _id;

  /// Where the chosen one stood, so the one after it is next.
  int _at = 0;

  /// Showing what LCS matched by itself instead.
  bool _matched = false;

  void _reload() =>
      ref.read(reviewQueueProvider.notifier).reload().catchError((_) {});

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    // The shell keeps this mounted; refetch whenever it's opened.
    ref.listen(navigationProvider, (prev, next) {
      if (next == NavDestination.review &&
          prev != next &&
          !ref.read(reviewQueueProvider).isLoading) {
        _reload();
        ref.invalidate(matchedByItselfProvider);
        if (_matched) setState(() => _matched = false);
      }
    });
    final queue = ref.watch(reviewQueueProvider);
    final st = queue.value;
    final badFile = ref.watch(macDataFileProvider).value;
    ref.listen(macDataFileProvider, (prev, next) {
      if (prev?.value != null && next.value == null && !next.isLoading) {
        ref.invalidate(reviewQueueProvider);
      }
    });
    final likely = [...?st?.items.where((i) => i.likely && i.hasGuess)];
    return ColoredBox(
      color: c.bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShopHeading(_matched ? 'Matched by LCS' : 'Inbox',
                          size: 21),
                      const SizedBox(height: 4),
                      Text(
                        _matched
                            ? 'LCS picked these by itself. Look at the cover '
                                'and the year.'
                            : st == null
                                ? ''
                                : _summary(st),
                        style:
                            TextStyle(fontSize: 13, height: 1.35, color: c.t2),
                      ),
                    ]),
              ),
              // One is as quick to accept in the list.
              if (likely.length > 1 && !_matched) ...[
                const SizedBox(width: 12),
                ShopButton('Accept ${likely.length} Likely Matches…',
                    onPressed: () => showAcceptLikely(context, likely)),
              ],
              const SizedBox(width: 12),
              ShopButton(_matched ? 'Back to Inbox' : 'Matched by LCS',
                  onPressed: () => setState(() => _matched = !_matched)),
            ]),
            const SizedBox(height: 16),
            Expanded(
              child: _matched
                  ? const _MatchedList()
                  : st?.problem == 'key'
                  ? _OnCard(
                      child: MatchKeyForm(
                        query: matchQuery(st!.items.firstOrNull?.name ?? ''),
                        refused: true,
                        onDone: () => ref.invalidate(reviewQueueProvider),
                      ),
                    )
                  : st != null
                      ? _list(st, c)
                      : queue.hasError && badFile != null
                          ? _OnCard(child: DataFileProblem(badFile))
                          : queue.hasError
                          ? Center(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(apiErrorText(queue.error!),
                                        style: TextStyle(
                                            fontSize: 13, color: c.tx)),
                                    const SizedBox(height: 12),
                                    ShopButton('Try Again',
                                        onPressed: () => ref
                                            .invalidate(reviewQueueProvider)),
                                  ]),
                            )
                          : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  String _summary(ReviewQueueState st) {
    final n = st.items.length;
    final waiting = st.waiting == 0
        ? ''
        : ' ${_lookingUp(st.waiting)}';
    return switch (n) {
          0 => st.waiting == 0
              ? "Every series has been decided. New ones LCS isn't sure about "
                  'come here.'
              : 'Nothing to decide yet.',
          1 => '1 series needs you to pick its match.',
          _ => '$n series need you to pick their match.',
        } +
        waiting;
  }

  /// How the lookups are getting on, and what holds them up.
  String _lookingUp(int waiting) {
    final l = ref.watch(macLookupsProvider);
    final at = l?.continuesAt;
    final again = at == null
        ? 'LCS tries again by itself.'
        : at.isAfter(clock.now())
            ? 'LCS tries again at about '
                '${TimeOfDay.fromDateTime(at).format(context)}.'
            : 'LCS tries again in a moment.';
    final left = '$waiting more ${waiting == 1 ? 'is' : 'are'} still to be '
        'looked up.';
    return switch (l?.problem) {
      'limit' => "This hour's ComicVine lookups are used up. $again $left",
      'down' => "ComicVine can't be reached right now. $again $left",
      _ => 'LCS is still looking up $waiting more; ComicVine allows '
          'about 200 lookups an hour.',
    };
  }

  Widget _list(ReviewQueueState st, ShopColors c) {
    final items = st.items;
    if (items.isEmpty) return const SizedBox.shrink();
    var at = items.indexWhere((i) => i.seriesId == _id);
    if (at < 0) at = _at.clamp(0, items.length - 1);
    final item = items[at];
    _id = item.seriesId;
    _at = at;
    final series = ref
        .watch(allSeriesProvider)
        .where((s) => s.id == item.seriesId)
        .firstOrNull;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 236,
        child: ListView.builder(
          padding: const EdgeInsets.only(right: 12),
          itemCount: items.length,
          itemBuilder: (_, i) => _InboxRow(
            key: ValueKey(items[i].seriesId),
            item: items[i],
            selected: i == at,
            onTap: () => setState(() => _id = items[i].seriesId),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: _OnCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShopHeading(item.name),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (series != null)
                              series.issueCount == 1
                                  ? 'You have 1 issue.'
                                  : 'You have ${series.issueCount} issues.',
                            if (item.parentName.isNotEmpty)
                              'They show inside ${item.parentName}.'
                            else if (item.isCollection)
                              'It looks like a folder of separate books.'
                            else
                              'Which series is it?',
                          ].join(' '),
                          style: TextStyle(fontSize: 13, color: c.t2),
                        ),
                        if (item.reason.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(item.reason,
                              style: TextStyle(fontSize: 13, color: c.t2)),
                        ],
                        _Files(item.seriesId),
                      ]),
                ),
                const SizedBox(width: 12),
                ShopButton(
                    item.parentName.isEmpty
                        ? 'Open Series'
                        : 'Open ${item.parentName}', onPressed: () {
                  showSeries(ref);
                  ref.read(desktopSeriesProvider.notifier).open(
                      item.parentId.isEmpty ? item.seriesId : item.parentId);
                }),
              ]),
              const SizedBox(height: 14),
              Expanded(
                child: MatchPicker(
                  key: ValueKey(item.seriesId),
                  seriesId: item.seriesId,
                  name: item.name,
                  issueCount: series?.issueCount,
                  choices: item.choices,
                  isCollection: item.isCollection,
                ),
              ),
            ],
          ),
        ),
      ),
    ]);
  }
}

/// The first of a series' files by name, to tell what it is. A click shows the
/// file in Finder.
class _Files extends ConsumerWidget {
  final String seriesId;
  const _Files(this.seriesId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(seriesDetailProvider(seriesId)).value;
    if (d == null || d.issues.isEmpty) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    final here = d.folderPath.isNotEmpty &&
        ref.watch(activeSourceProvider).baseUrl.startsWith('http://127.0.0.1:');
    final more = d.issues.length - 3;
    final quiet = TextStyle(fontSize: 13, height: 1.35, color: c.t2);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final i in d.issues.take(3))
          here
              ? ShopLink(i.name,
                  tooltip: 'Show in Finder',
                  onTap: () => ref
                      .read(macServerClientProvider)
                      .revealInFinder(issuePath(d.folderPath, i)))
              : Text(i.name, style: quiet),
        if (more > 0)
          Text('and $more more ${more == 1 ? 'file' : 'files'}', style: quiet),
      ]),
    );
  }
}

/// The series LCS matched by itself: someone's own beside what it was matched
/// to, with a way to change it.
class _MatchedList extends ConsumerWidget {
  const _MatchedList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final list = ref.watch(matchedByItselfProvider);
    if (list.hasError) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(apiErrorText(list.error!),
              style: TextStyle(fontSize: 13, color: c.tx)),
          const SizedBox(height: 12),
          ShopButton('Try Again',
              onPressed: () => ref.invalidate(matchedByItselfProvider)),
        ]),
      );
    }
    final items = list.value;
    if (items == null) return const SizedBox.shrink();
    if (items.isEmpty) {
      return Center(
        child: Text('Nothing yet.', style: TextStyle(fontSize: 13, color: c.t2)),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (_, i) =>
          _MatchedRow(items[i], key: ValueKey(items[i].seriesId)),
    );
  }
}

class _MatchedRow extends ConsumerWidget {
  final MatchedItem item;
  const _MatchedRow(this.item, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final source = ref.watch(activeSourceProvider);
    final covers = ref.watch(coversDirProvider);
    final m = item.match;
    final year = item.year == 0 ? '' : '${item.year}';
    // What to look at first.
    final other = year.isNotEmpty && m.year.isNotEmpty && year != m.year;
    String count(int n) => '$n ${n == 1 ? 'issue' : 'issues'}';
    Widget side(Widget cover, String who, String name, String year,
            List<String> rest) =>
        Expanded(
          child: MergeSemantics(
            child: Row(children: [
              ExcludeSemantics(child: cover),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(who, style: TextStyle(fontSize: 12, color: c.t2)),
                      Text(name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: c.tx)),
                      if (year.isNotEmpty)
                        Text(year,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight:
                                    other ? FontWeight.w700 : FontWeight.w400,
                                color: other ? c.tx : c.t2)),
                      Text(rest.where((s) => s.isNotEmpty).join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.t2)),
                    ]),
              ),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 12),
      child: ShopCard(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          side(
              ShelfCover(
                width: 52,
                file: covers == null
                    ? null
                    : FileImage(File(p.join(covers, '${item.seriesId}.jpg'))),
                url: item.localCoverUrl.isEmpty
                    ? ''
                    : '${source.baseUrl}${item.localCoverUrl}',
              ),
              'Yours',
              item.name,
              year,
              [
                count(item.issueCount),
                if (item.parentName.isNotEmpty) 'inside ${item.parentName}',
              ]),
          const SizedBox(width: 12),
          side(ShelfCover(width: 52, url: m.coverUrl), 'Match', m.name, m.year,
              [m.publisher, if (m.issueCount > 0) count(m.issueCount)]),
          const SizedBox(width: 12),
          Semantics(
            label: 'Change the match of ${item.name}',
            button: true,
            excludeSemantics: true,
            onTap: () => _change(context),
            child: ShopButton('Change…', onPressed: () => _change(context)),
          ),
        ]),
      ),
    );
  }

  void _change(BuildContext context) => showMatchPanel(context,
      seriesId: item.seriesId, name: item.name, issueCount: item.issueCount);
}

class _OnCard extends StatelessWidget {
  final Widget child;
  const _OnCard({required this.child});

  @override
  Widget build(BuildContext context) =>
      ShopCard(padding: const EdgeInsets.all(16), child: child);
}

/// A series waiting in the Inbox.
class _InboxRow extends ConsumerWidget {
  final ReviewItem item;
  final bool selected;
  final VoidCallback onTap;
  const _InboxRow(
      {super.key,
      required this.item,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final source = ref.watch(activeSourceProvider);
    final covers = ref.watch(coversDirProvider);
    final n = item.candidates.length;
    final line = item.parentName.isNotEmpty
        ? 'Inside ${item.parentName}'
        : item.isCollection
        ? 'Separate books?'
        : n > 1
            ? '$n possible'
            : item.hasGuess
                ? 'A guess to check'
                : item.reason.isNotEmpty
                    ? "Couldn't be looked up"
                    : 'Nothing found';
    return Semantics(
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: selected ? c.well : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            focusColor: c.accent.withValues(alpha: 0.25),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                SizedBox(
                  height: shelfCoverHeight(34),
                  child: ShelfCover(
                    width: 34,
                    file: covers == null
                        ? null
                        : FileImage(File(p.join(covers, '${item.seriesId}.jpg'))),
                    url: item.localCoverUrl.isEmpty
                        ? ''
                        : '${source.baseUrl}${item.localCoverUrl}',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.25,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                        const SizedBox(height: 2),
                        Text(line,
                            style: TextStyle(fontSize: 12, color: c.t2)),
                      ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
