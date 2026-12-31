import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../config/source_urls.dart';
import '../models/reading_list.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/reading_list_provider.dart';
import '../providers/source_provider.dart';
import '../screens/reader_screen.dart';
import 'cover_flight_route.dart';
import 'look_controls.dart';
import 'look_library.dart' show LookGridDelegate, lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;

/// Opens the comic at the bookmarked page. Its place stays what it was until
/// reading goes on from there ([ReaderScreen.jumpedFrom]).
Future<void> openBookmark(
    BuildContext context, WidgetRef ref, MarkedPage mark) async {
  final id = mark.comic.issue.id;
  final detail = await ref
      .read(mirrorDbProvider)
      .watchSeriesDetail(mark.comic.series.id)
      .first;
  if (!context.mounted) return;
  final run = detail?.inReadingOrder ?? [mark.comic.issue];
  final at = run.indexWhere((i) => i.id == id);
  final issue = at < 0 ? mark.comic.issue : run[at];
  unawaited(Navigator.of(context).push(readerRoute<void>(
    context,
    comicId: id,
    builder: (_) => ReaderScreen(
      comicId: id,
      comicPath: issue.name,
      initialPage: mark.bookmark.pageNum,
      jumpedFrom: issue.status == 'unread' ? null : issue.currentPage,
      seriesIssues: at < 0 ? null : run,
      currentIssueIndex: at < 0 ? null : at,
      seriesId: mark.comic.series.id,
      seriesName: mark.comic.series.name,
    ),
  )));
}

/// Every bookmarked page in the library, newest first, as the page itself.
class LookBookmarksPage extends ConsumerWidget {
  const LookBookmarksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bookmarksProvider);
    final marks = async.value;
    final margin = lookMargin(context);
    final tablet = LayoutBreakpoint.isTablet(context);
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: marks == null || marks.isEmpty
          ? ListView(children: [
              const LookPageHead('Bookmarks'),
              if (async.hasError)
                const LookMessage(
                    title: "Couldn't load your bookmarks",
                    line: 'Close SpinRack and open it again.')
              else if (marks != null) ...[
                Padding(
                    padding: EdgeInsets.symmetric(horizontal: margin),
                    child: const LookBlank.page(height: 300)),
                const LookMessage(
                    title: 'No pages marked yet',
                    line: 'While you read, open the controls and tap the '
                        'bookmark. The page is kept here.'),
              ],
            ])
          : CustomScrollView(slivers: [
              const SliverToBoxAdapter(child: LookPageHead('Bookmarks')),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 6, margin,
                    MediaQuery.paddingOf(context).bottom + 28),
                sliver: SliverGrid.builder(
                  gridDelegate: LookGridDelegate(
                      minWidth: tablet ? 170 : 140,
                      gap: tablet ? 20 : 14,
                      rowGap: 18,
                      // Two lines of words and a note, as large as they are.
                      words: 8 +
                          MediaQuery.textScalerOf(context).scale(16) * 1.25 +
                          MediaQuery.textScalerOf(context).scale(14) * 1.3 * 2),
                  itemCount: marks.length,
                  itemBuilder: (context, i) => _MarkTile(marks[i],
                      key: ValueKey((
                        marks[i].bookmark.comicId,
                        marks[i].bookmark.pageNum
                      ))),
                ),
              ),
            ]),
    );
  }
}

class _MarkTile extends ConsumerWidget {
  final MarkedPage mark;
  const _MarkTile(this.mark, {super.key});

  void _remove(BuildContext context, WidgetRef ref) {
    unawaited(HapticFeedback.mediumImpact());
    final actions = ref.read(readingListActionsProvider);
    unawaited(actions.unmark(mark.bookmark));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Removed the bookmark'),
        action: SnackBarAction(
            label: 'Undo', onPressed: () => actions.markAgain(mark.bookmark)),
      ));
  }

  void _menu(BuildContext context, WidgetRef ref) {
    HapticFeedback.mediumImpact();
    final actions = ref.read(readingListActionsProvider);
    final note = mark.bookmark.note;
    showLookSheet<void>(
      context,
      (sheet) => LookSheet(
        title: mark.comic.title,
        subtitle: 'Page ${mark.bookmark.pageNum + 1}',
        child: Column(children: [
          const LookRule(),
          LookRow(note == null ? 'Add a note' : 'Change the note',
              icon: Icons.edit_outlined, subtitle: note, onTap: () async {
            Navigator.pop(sheet);
            final text = await askLookName(context,
                title: 'Note',
                action: 'Save',
                hint: 'Why you marked it',
                value: note ?? '',
                canBeEmpty: true);
            if (text != null) await actions.note(mark.bookmark, text);
          }),
          LookRow('Remove the bookmark',
              icon: Icons.bookmark_remove_outlined, onTap: () {
            Navigator.pop(sheet);
            _remove(context, ref);
          }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final page = mark.bookmark.pageNum, id = mark.bookmark.comicId;
    final opens = ref.watch(connectivityProvider) ||
        ref.watch(onDeviceProvider).comicIds.contains(id);
    final line = opens
        ? 'Page ${page + 1}'
        : 'Not on this ${LayoutBreakpoint.deviceNoun}';
    final note = mark.bookmark.note;
    void open() {
      if (opens) openBookmark(context, ref, mark);
    }

    return Semantics(
      container: true,
      button: true,
      label: [mark.comic.title, line, ?note].join(', '),
      excludeSemantics: true,
      onTap: open,
      onLongPress: () => _menu(context, ref),
      child: LookPress(
        onTap: open,
        onLongPress: () => _menu(context, ref),
        child: Opacity(
          opacity: opens ? 1 : .5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: InkFrame(
                  width: 3,
                  child: SizedBox.expand(
                    child: LookPicture(
                        ref.watch(activeSourceProvider).pageThumbnail(id, page),
                        // Most sources have no small pages, only whole ones.
                        width: 600),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(mark.comic.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: s.tx)),
              Text(line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, height: 1.3, color: s.t2)),
              // Its line is there without one too, so the pictures line up.
              Text(note ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 14,
                      height: 1.3,
                      fontStyle: FontStyle.italic,
                      color: s.tx)),
            ],
          ),
        ),
      ),
    );
  }
}
