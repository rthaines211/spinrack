import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../services/api_error.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Shows the matches LCS is nearly sure of, all ticked, to accept together.
Future<void> showAcceptLikely(BuildContext context, List<ReviewItem> items) =>
    showShopPanel<void>(context,
        width: 640, child: _AcceptLikely(items: items));

/// How many go to the server at once. Each can take it a moment.
const _atOnce = 25;

/// Sends [items] in parts. What was done stays done when a later part fails, so
/// that is in the answer beside the error.
Future<(List<ReviewItem>, Object?)> _send(
    ProviderContainer container, List<ReviewItem> items,
    {bool undo = false, void Function(int done)? onPart}) async {
  final done = <ReviewItem>[];
  for (var at = 0; at < items.length; at += _atOnce) {
    final part = items.sublist(at, min(at + _atOnce, items.length));
    try {
      final ids = await container
          .read(apiClientProvider)
          .acceptReviews(part, undo: undo);
      done.addAll(part.where((i) => ids.contains(i.seriesId)));
      onPart?.call(at + part.length);
    } catch (e) {
      return (done, e);
    }
  }
  return (done, null);
}

String _matches(int n) => n == 1 ? '1 match' : '$n matches';

class _AcceptLikely extends ConsumerStatefulWidget {
  final List<ReviewItem> items;
  const _AcceptLikely({required this.items});

  @override
  ConsumerState<_AcceptLikely> createState() => _AcceptLikelyState();
}

class _AcceptLikelyState extends ConsumerState<_AcceptLikely> {
  late final _ticked = {for (final i in widget.items) i.seriesId};
  bool _saving = false;
  int _sent = 0;

  Future<void> _accept() async {
    final items =
        widget.items.where((i) => _ticked.contains(i.seriesId)).toList();
    // These outlive the panel.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _saving = true);
    final (done, error) = await _send(container, items, onPart: (n) {
      if (mounted) setState(() => _sent = n);
    });

    void refresh() {
      container.invalidate(reviewQueueProvider);
      container.read(syncEngineProvider)?.sync().ignore();
    }

    void say(String text, {VoidCallback? undo}) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        persist: false,
        duration: Duration(seconds: undo == null ? 6 : 20),
        action: undo == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: undo),
      ));

    final left = items.length - done.length;
    final rest = left == 0
        ? ''
        : ' ${left == 1 ? '1 stays' : '$left stay'} in the Inbox.';
    say(
      [
        if (done.isNotEmpty || error == null)
          '${_matches(done.length)} accepted.$rest',
        if (error != null)
          "${done.isEmpty ? "Couldn't accept them. " : ''}"
              '${apiErrorText(error)}',
      ].join(' '),
      undo: done.isEmpty
          ? null
          : () async {
              final (back, error) = await _send(container, done, undo: true);
              if (error != null || back.length < done.length) {
                say('${_matches(back.length)} of ${done.length} taken back.'
                    '${error == null ? '' : ' ${apiErrorText(error)}'}');
              }
              refresh();
            },
    );
    refresh();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final counts = {
      for (final s in ref.watch(allSeriesProvider)) s.id: s.issueCount,
    };
    final n = _ticked.length;
    return PopScope(
      canPop: !_saving,
      child: SizedBox(
        height: 560,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const ShopHeading('Likely matches'),
              const SizedBox(height: 4),
              Text(
                  'LCS is nearly sure of these. Untick the ones you want to '
                  'check yourself.',
                  style: TextStyle(fontSize: 13, height: 1.35, color: c.t2)),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  itemCount: widget.items.length,
                  itemBuilder: (_, i) {
                    final item = widget.items[i];
                    return _LikelyRow(
                      item: item,
                      have: counts[item.seriesId],
                      ticked: _ticked.contains(item.seriesId),
                      onChanged: _saving
                          ? null
                          : (on) => setState(() => on
                              ? _ticked.add(item.seriesId)
                              : _ticked.remove(item.seriesId)),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: Text(
                      "Your files and your place in each comic don't change.",
                      style: TextStyle(fontSize: 12.5, color: c.t2)),
                ),
                const SizedBox(width: 12),
                ShopButton('Cancel',
                    onPressed: _saving ? null : () => Navigator.pop(context)),
                const SizedBox(width: 8),
                ShopButton(
                    _saving
                        ? 'Saving… $_sent of $n'
                        : n == 0
                            ? 'Accept'
                            : n == 1 ? 'Accept 1 Match' : 'Accept $n Matches',
                    primary: true,
                    onPressed: _saving || n == 0 ? null : _accept),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _LikelyRow extends ConsumerWidget {
  final ReviewItem item;

  /// How many issues the library has of it; null when unknown.
  final int? have;
  final bool ticked;
  final ValueChanged<bool>? onChanged;
  const _LikelyRow(
      {required this.item,
      required this.have,
      required this.ticked,
      required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final g = item.guess;
    final change = onChanged;
    final facts = [
      if (g.publisher.isNotEmpty) g.publisher,
      if (g.issueCount > 0)
        '${g.issueCount} ${g.issueCount == 1 ? 'issue' : 'issues'}',
      if (have != null) 'you have $have',
    ].join(', ');
    return MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: change == null ? null : () => change(!ticked),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Checkbox(
              value: ticked,
              onChanged: change == null ? null : (v) => change(v!),
              activeColor: c.accent,
              checkColor: c.onAccent,
              side: BorderSide(color: c.t2, width: 1.5),
            ),
            const SizedBox(width: 4),
            ExcludeSemantics(
              child: SizedBox(
                height: shelfCoverHeight(34),
                child: ShelfCover(width: 34, url: g.coverUrl),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: c.t2)),
                  Text(g.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: c.tx)),
                  Text(facts,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: c.t2)),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
