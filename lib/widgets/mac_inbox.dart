import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/review_provider.dart';
import '../providers/source_provider.dart';
import '../services/api_error.dart';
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
      }
    });
    final queue = ref.watch(reviewQueueProvider);
    final st = queue.value;
    return ColoredBox(
      color: c.bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ShopHeading('Inbox', size: 21),
            const SizedBox(height: 4),
            Text(
              st == null ? '' : _summary(st),
              style: TextStyle(fontSize: 13, height: 1.35, color: c.t2),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: st?.problem == 'key'
                  ? _OnCard(
                      child: MatchKeyForm(
                        query: matchQuery(st!.items.firstOrNull?.name ?? ''),
                        refused: true,
                        onDone: () => ref.invalidate(reviewQueueProvider),
                      ),
                    )
                  : st != null
                      ? _list(st, c)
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
        : ' LCS is still looking up ${st.waiting} more; ComicVine allows '
            'about 200 lookups an hour.';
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
                            if (item.isCollection)
                              'It looks like a folder of separate books.'
                            else
                              'Which series is it?',
                          ].join(' '),
                          style: TextStyle(fontSize: 13, color: c.t2),
                        ),
                      ]),
                ),
                const SizedBox(width: 12),
                ShopButton('Open Series', onPressed: () {
                  showSeries(ref);
                  ref.read(desktopSeriesProvider.notifier).open(item.seriesId);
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
    final line = item.isCollection
        ? 'Separate books?'
        : n > 1
            ? '$n possible'
            : item.hasGuess
                ? 'A guess to check'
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
