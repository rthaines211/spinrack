import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/series.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/source_provider.dart';
import 'issues_table.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// A book of several issues: its number is the book's own.
final _book = RegExp(
    r'tpb|trade|paperback|hardcover|omnibus|collect|graphic|digest|volume|'
    r'one.?shot|\b(?:gn|hc)\b',
    caseSensitive: false);

/// The comics of [d] that say they are the same issue, two or more in each
/// list. Annual 1 isn't #1, and neither is the first book of a series. A folder
/// of separate books has a #1 of each.
List<List<SeriesIssue>> sameNumbers(SeriesDetail d) {
  if (d.enrichmentStatus == 'collection') return const [];
  final by = <String, List<SeriesIssue>>{};
  for (final i in d.issues) {
    final number = (i.number ?? '').trim();
    if (number.isEmpty) continue;
    final format = i.format ?? '';
    (by[[
      // "01" and "1" are one number.
      number.toLowerCase().replaceFirst(RegExp(r'^0+(?=\d)'), ''),
      i.annual ? i.displayName : '',
      i.annualSeriesId ?? i.joinedSeriesId ?? '',
      _book.hasMatch(format) ? format.toLowerCase() : '',
    ].join('\n')] ??= [])
        .add(i);
  }
  return [
    for (final same in by.values)
      if (same.length > 1) same,
  ];
}

/// On a series' page: two files have the same number, which is an extra copy or
/// a wrong name as a rule. Quiet, and it can be closed for good.
class SameNumberLine extends ConsumerWidget {
  final SeriesDetail detail;
  const SameNumberLine(this.detail, {super.key});

  static String _key(SeriesDetail d, List<SeriesIssue> same) =>
      '${d.id}\n${([for (final i in same) i.id]..sort()).join('\n')}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = detail;
    final ok = ref.watch(sameNumberOkProvider);
    final all = [
      for (final same in sameNumbers(d))
        if (!ok.contains(_key(d, same))) same,
    ];
    if (all.isEmpty) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    final style = TextStyle(fontSize: 13, height: 1.35, color: c.tx);
    final first = all.first;
    final named = all.length == 1 && first.length == 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: ShopCard(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          Icon(Icons.file_copy_outlined, size: 16, color: c.t2),
          const SizedBox(width: 8),
          Expanded(
            child: named
                ? Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                        Text('Two files are ${first.first.displayName}: ',
                            style: style),
                        _FileName(d, first.first),
                        Text(' and ', style: style),
                        _FileName(d, first.last),
                      ])
                : Text(
                    all.length == 1
                        ? '${first.length} files are ${first.first.displayName}.'
                        : '${all.length} numbers have more than one file.',
                    style: style),
          ),
          if (!named) ...[
            const SizedBox(width: 12),
            ShopButton('Show Files…',
                onPressed: () => showShopPanel<void>(context,
                    width: 520, child: _SameNumbers(d, all))),
          ],
          IconButton(
            tooltip: 'Hide this line',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            icon: Icon(Icons.close_rounded, size: 15, color: c.t2),
            onPressed: () {
              final ok = ref.read(sameNumberOkProvider.notifier);
              for (final same in all) {
                ok.add(_key(d, same));
              }
            },
          ),
        ]),
      ),
    );
  }
}

/// A file's name, which shows it in Finder when it is on this Mac.
class _FileName extends ConsumerWidget {
  final SeriesDetail detail;
  final SeriesIssue issue;
  const _FileName(this.detail, this.issue);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final here = detail.folderPath.isNotEmpty &&
        // An annual's file can be in a folder this page doesn't know.
        issue.annualSeriesId == null &&
        ref.watch(activeSourceProvider).baseUrl.startsWith('http://127.0.0.1:');
    return here
        ? ShopLink(issue.name,
            tooltip: 'Show in Finder',
            onTap: () => ref
                .read(macServerClientProvider)
                .revealInFinder(issuePath(detail.folderPath, issue)))
        : Text(issue.name,
            style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: ShopColors.watch(ref, context).tx));
  }
}

class _SameNumbers extends ConsumerWidget {
  final SeriesDetail detail;
  final List<List<SeriesIssue>> all;
  const _SameNumbers(this.detail, this.all);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('More than one file', size: 20),
          const SizedBox(height: 6),
          Text(
              'An extra copy, or a file with a wrong number in its name. Click '
              'one to see it in Finder.',
              style: TextStyle(fontSize: 13, height: 1.35, color: c.t2)),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: all.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 92,
                        child: Text(all[i].first.displayName,
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                      ),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final f in all[i]) _FileName(detail, f),
                            ]),
                      ),
                    ]),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}
