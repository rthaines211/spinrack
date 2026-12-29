import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../models/free_shelf.dart';
import '../providers/free_shelf_provider.dart';
import '../screens/free_shelf_screen.dart' show showFreeBookSheet;
import 'look_controls.dart';
import 'look_library.dart' show LookGridDelegate, lookCoverShape, lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;

/// Look D's Free classics: `FreeShelfScreen` hands over to it and to
/// [LookFreeBookSheet], and keeps the download.
class LookFreeShelfPage extends ConsumerWidget {
  const LookFreeShelfPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feed = ref.watch(freeShelfProvider);
    final margin = lookMargin(context);
    final s = context.scheme;
    final text = MediaQuery.textScalerOf(context);
    final sections = feed.value?.sections ?? const <FreeShelfSection>[];
    return Scaffold(
      backgroundColor: s.bg,
      body: RefreshIndicator(
        color: s.tx,
        backgroundColor: s.bg,
        onRefresh: () {
          HapticFeedback.mediumImpact();
          return refreshFreeShelf(ref);
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
                child: LookPageHead(feed.value?.title ?? 'Free classics')),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 2, margin, 0),
              sliver: SliverToBoxAdapter(
                child: Text(
                    feed.value?.blurb ??
                        'Old comics anyone can keep. They download to this '
                            '${LayoutBreakpoint.deviceNoun}.',
                    style:
                        TextStyle(fontSize: 16.5, height: 1.35, color: s.t2)),
              ),
            ),
            if (sections.isEmpty)
              SliverToBoxAdapter(
                child: feed.isLoading
                    ? Padding(
                        padding: EdgeInsets.all(margin),
                        child: LookPulse(child: LookBlank(3, height: 170)))
                    : LookMessage(
                        title: "The shelf didn't load",
                        line: 'Check your connection and try again.',
                        actions: [
                            LookPlainButton('Try again',
                                onTap: () => refreshFreeShelf(ref)),
                          ]),
              ),
            for (final section in sections) ...[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 22, margin, 10),
                sliver: SliverToBoxAdapter(
                    child: LookHeading(section.title, fontSize: 27)),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                sliver: SliverGrid(
                  gridDelegate: LookGridDelegate(
                      minWidth: 104,
                      gap: 14,
                      rowGap: 16,
                      words: 10 + text.scale(14.5) * 2.5 + text.scale(13) * 1.4),
                  delegate: SliverChildBuilderDelegate(
                      (_, i) => _Book(section.books[i]),
                      childCount: section.books.length),
                ),
              ),
            ],
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 24, margin,
                  MediaQuery.paddingOf(context).bottom + 28),
              sliver: SliverToBoxAdapter(
                child: Text(
                    'Public domain in the US. Scans come from volunteers, '
                    'credited on each book.',
                    style: TextStyle(fontSize: 14, height: 1.35, color: s.t2)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Book extends StatelessWidget {
  final FreeBook book;
  const _Book(this.book);

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    void open() {
      HapticFeedback.selectionClick();
      showFreeBookSheet(context, book);
    }

    return Semantics(
      container: true,
      button: true,
      label: [book.title, if (book.year != null) '${book.year}'].join(', '),
      excludeSemantics: true,
      onTap: open,
      child: LookPress(
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
                aspectRatio: 1 / lookCoverShape,
                child: InkFrame(child: LookPicture(book.cover ?? ''))),
            const SizedBox(height: 7),
            Text(book.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14.5,
                    height: 1.22,
                    fontWeight: FontWeight.w600,
                    color: s.tx)),
            if (book.year != null)
              Text('${book.year}',
                  style: TextStyle(fontSize: 13, height: 1.3, color: s.t2)),
          ],
        ),
      ),
    );
  }
}

/// One book: its cover, what it is, who scanned it, and Download.
class LookFreeBookSheet extends ConsumerWidget {
  final FreeBook book;
  final bool busy;
  final VoidCallback onDownload;
  const LookFreeBookSheet(this.book,
      {super.key, required this.busy, required this.onDownload});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final about = [
      if (book.pages case final pages?) '$pages pages',
      if (book.sizeBytes case final bytes?)
        '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB',
    ].join(', ');
    final line = TextStyle(fontSize: 16, height: 1.35, color: s.t2);
    return LookSheet(
      title: book.title,
      subtitle: book.subtitle.isEmpty ? null : book.subtitle,
      footer: LookButton(
          label: busy ? 'Downloading…' : 'Download free',
          colors: highlightStripe(ref),
          busy: busy,
          onTap: onDownload),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 120,
                  height: 120 * lookCoverShape,
                  child: InkFrame(child: LookPicture(book.cover ?? ''))),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (about.isNotEmpty)
                      Text(about,
                          style: line.copyWith(
                              fontWeight: FontWeight.w600, color: s.tx)),
                    if (book.blurb case final blurb?) ...[
                      const SizedBox(height: 6),
                      Text(blurb, style: line),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (book.creditLine.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(book.creditLine,
                style: TextStyle(fontSize: 14, height: 1.35, color: s.t2)),
          ],
        ],
      ),
    );
  }
}
