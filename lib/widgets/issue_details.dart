import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/creator.dart';
import '../models/series.dart';
import '../providers/creator_provider.dart';
import '../providers/mirror_provider.dart';
import '../services/series_people.dart';
import 'issues_table.dart' show issuePages, issueStatusLabel;
import 'shop_parts.dart';

String issueHeading(SeriesIssue i) => i.enrichedDisplayTitle ?? i.displayName;

/// "24 pages", "Unread", "2016-07-06": what is known of them.
List<String> issueFacts(SeriesIssue i) => [
      if (issuePages(i) case final n?) n == 1 ? '1 page' : '$n pages',
      issueStatusLabel(i),
      if (i.coverDate?.isNotEmpty ?? false) i.coverDate!,
    ];

/// What a comic is about: its story, who made it, and who is in it. What LCS
/// doesn't know is left out.
class IssueStory extends ConsumerWidget {
  final SeriesIssue issue;
  const IssueStory(this.issue, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final i = issue;
    final story = (i.summary ?? '').trim();
    // The file's own people show at once; the match can know more of them.
    final credits = ref.watch(issueCreditsProvider(i.id)).value;
    final people =
        seriesPeople(credits ?? const <Creator>[], i.writer, i.penciller);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(story.isEmpty ? 'No story text for this one.' : story,
            style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: story.isEmpty ? c.t2 : c.tx)),
        for (final (label, names) in [
          for (final MapEntry(:key, :value) in creditLines(people).entries)
            (key, [for (final p in value) p.name]),
          ('Characters:', i.characters),
          ('Teams:', i.teams),
        ])
          if (names.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('$label ${names.join(', ')}',
                  style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
            ),
      ],
    );
  }
}

/// The details of the file chosen in a series' list, beside it.
class IssueDetailsPanel extends ConsumerWidget {
  /// Null while none is chosen.
  final SeriesIssue? issue;
  const IssueDetailsPanel(this.issue, {super.key});

  static const width = 250.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final i = issue;
    return Semantics(
      container: true,
      label: 'Details',
      explicitChildNodes: true,
      child: ShopCard(
        padding: const EdgeInsets.all(14),
        child: i == null
            ? Center(
                child: Text('Choose a file to see its details.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)))
            : SingleChildScrollView(
                key: ValueKey('details-${i.id}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      image: true,
                      label: 'Cover of ${issueHeading(i)}',
                      child: Center(
                        child: ShelfCover(
                            width: 130,
                            url: ref.watch(issueCoverUrlProvider(i.id))),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ShopHeading(issueHeading(i), size: 16),
                    const SizedBox(height: 4),
                    Text(issueFacts(i).join(' · '),
                        style: TextStyle(fontSize: 13, color: c.t2)),
                    const SizedBox(height: 10),
                    IssueStory(i),
                  ],
                ),
              ),
      ),
    );
  }
}
