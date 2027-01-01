import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../models/series.dart';
import '../providers/library_provider.dart';
import '../providers/mac_history_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_offline.dart';
import '../providers/mac_series_page.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../providers/source_provider.dart';
import '../screens/reader_screen.dart';
import '../screens/series_detail_screen.dart' show SeriesDetailScreen;
import '../services/api_error.dart';
import '../services/issue_gaps.dart';
import '../services/mirror/library_view.dart' show splitCreators;
import 'annual_sheets.dart';
import 'connect_device.dart';
import 'cover_flight_route.dart';
import 'cover_picture.dart';
import 'issue_details.dart';
import 'issue_preview.dart';
import 'issues_table.dart';
import 'joined_series.dart';
import 'mac_details_editor.dart';
import 'mark_with_undo.dart';
import 'match_picker.dart';
import 'missing_issue_slot.dart' show DashedFramePainter;
import 'page_ahead.dart';
import 'same_number.dart';
import 'say_found.dart';
import 'series_menu.dart';
import 'series_shelves.dart' show placeName;
import 'series_over_reader.dart';
import 'series_stars.dart';
import 'shelf_grid.dart';
import 'shop_parts.dart';

/// Opens [issue] in the reader with the rest of [detail] as its run.
Future<void> openSeriesIssue(BuildContext context, SeriesDetail detail, SeriesIssue issue,
    {int? page}) async {
  final folder = offlineFolderOfIssue(
      detail,
      issue,
      ProviderScope.containerOf(context, listen: false)
          .read(macFoldersProvider));
  if (folder != null) return tellOffline(context, folder);
  final nav = Navigator.of(context);
  final over = SeriesOverReader.of(context);
  // The comic this page is over: it is still there, at its page.
  if (over?.comicId == issue.id && page == null) return nav.pop();
  final run = detail.inReadingOrder;
  final i = run.indexWhere((r) => r.id == issue.id);
  final route = readerRoute<void>(
    context,
    comicId: issue.id,
    builder: (_) => ReaderScreen(
      comicId: issue.id,
      comicPath: issue.name,
      initialPage: page ?? issue.currentPage ?? 0,
      seriesIssues: run,
      currentIssueIndex: i >= 0 ? i : 0,
      seriesId: detail.id,
      seriesName: detail.name,
    ),
  );
  if (over == null) {
    await nav.push(route);
  } else {
    // Not a second reader on top of the first.
    nav.pop(SeriesDetailScreen.replacedResult);
    await nav.pushReplacement(route);
  }
}

/// The issue Read opens: in progress first, else the first unread, else
/// (all read) the first.
SeriesIssue? resumeIssueOf(SeriesDetail d) =>
    d.issues.where((i) => i.status == 'in_progress').firstOrNull ??
    d.nextUnread ??
    d.issues.firstOrNull;

/// "2016–2020": first year (start year, else year) and the latest issue cover
/// year; empty when neither is known.
String seriesYears(SeriesDetail d) {
  final first = d.startYear ?? d.year;
  final years = [
    for (final i in d.issues) int.tryParse((i.coverDate ?? '').split('-').first),
  ].whereType<int>();
  final last = years.isEmpty ? null : years.reduce((a, b) => a > b ? a : b);
  final span = first == null
      ? last?.toString()
      : last == null || last <= first
          ? '$first'
          : '$first–$last';
  return span ?? '';
}

/// The desktop Series page: it fills the content pane, with the series on the
/// left and its issues, as covers on shelves or as files, on the right. The
/// link at the top names the place someone came from, and it or Esc goes there.
/// [onBack] closes the series, over the shelves it was opened from.
class DesktopSeriesDetail extends ConsumerWidget {
  final String seriesId;
  final VoidCallback onBack;

  /// The comic this page was opened over, which [onBack] goes back to.
  final String? backTo;
  const DesktopSeriesDetail(
      {super.key, required this.seriesId, required this.onBack, this.backTo});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final files = ref.watch(seriesFilesProvider);
    ref.watch(macHistoryProvider); // for backTo
    final history = ref.read(macHistoryProvider.notifier);
    final from = history.backTo;
    final back =
        backTo ?? (from == null ? 'Series' : placeName(ref, from));
    // Another page or another series, not the shelves under this one.
    final away = backTo == null &&
        from != null &&
        (from.dest != NavDestination.library ||
            from.series != null ||
            shelvesOf(from) != shelvesOf(ref.watch(macPlaceProvider)));
    final leave = away ? history.back : onBack;
    void escape() {
      if (ref.read(seriesFindProvider).isEmpty) return leave();
      ref.read(seriesFindProvider.notifier).set('');
    }

    // Not `when`: it calls Riverpod's own tries again loading, and the page
    // would be blank for half a minute before it said anything.
    final loaded = ref.watch(seriesDetailProvider(seriesId));
    final Widget body;
    if (loaded.hasError) {
      debugPrint('series $seriesId: ${loaded.error}');
      body = SeriesFailed(id: seriesId);
    } else if (loaded.value case final d?) {
      body = _Page(detail: d, files: files);
    } else {
      body = const SizedBox.shrink();
    }
    // Back sits outside the data state so loading and errors can leave too.
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): escape},
      child: _TakeFocus(
        child: ColoredBox(
          color: c.bg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 24, 12),
                child: Row(children: [
                  Expanded(child: Align(alignment: Alignment.centerLeft, child: Tooltip(
                    message: 'Back to $back',
                    child: TextButton.icon(
                      onPressed: leave,
                      style: TextButton.styleFrom(
                        foregroundColor: c.tx,
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: Theme.of(context)
                            .textTheme
                            .labelLarge!
                            .copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0),
                      ),
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 13),
                      label: Text(back,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ))),
                  const SizedBox(width: 12),
                  _HideRead(seriesId),
                  const SizedBox(width: 10),
                  SizedBox(width: 170, child: _Find(seriesId)),
                  const SizedBox(width: 10),
                  if (!files) ...[
                    const CoverSizeButton(),
                    const SizedBox(width: 4),
                  ],
                  _ViewSwitch(files: files),
                ]),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// Takes focus when the page opens, so Esc goes back. `autofocus` isn't
/// enough: it backs off when the scope remembers another node (the sidebar
/// row or the cover Return opened).
class _TakeFocus extends StatefulWidget {
  final Widget child;
  const _TakeFocus({required this.child});

  @override
  State<_TakeFocus> createState() => _TakeFocusState();
}

class _TakeFocusState extends State<_TakeFocus> {
  final _node = FocusNode(debugLabel: 'series page');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node.requestFocus();
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(focusNode: _node, child: widget.child);
}

/// Leaves out the comics that are read, or brings them back: then it says how
/// many there are.
class _HideRead extends ConsumerWidget {
  final String seriesId;
  const _HideRead(this.seriesId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(seriesDetailProvider(seriesId).select((d) =>
        d.value?.issues.where((i) => i.status == 'completed').length ?? 0));
    final hidden = ref.watch(hideReadProvider).contains(seriesId);
    // A search looks in all of them.
    final finding = ref.watch(seriesFindProvider).trim().isNotEmpty;
    return ShopButton(
      hidden && read > 0 ? 'Show $read Read' : hidden ? 'Show Read' : 'Hide Read',
      onPressed: finding || read == 0 && !hidden
          ? null
          : () => ref.read(hideReadProvider.notifier).toggle(seriesId),
    );
  }
}

/// The search inside the series.
class _Find extends ConsumerStatefulWidget {
  final String seriesId;
  const _Find(this.seriesId);

  @override
  ConsumerState<_Find> createState() => _FindState();
}

class _FindState extends ConsumerState<_Find> {
  late final _words =
      TextEditingController(text: ref.read(seriesFindProvider));

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Esc and Show All Issues empty it from outside.
    ref.listen(seriesFindProvider, (_, words) {
      if (_words.text != words) _words.text = words;
    });
    final words = ref.watch(seriesFindProvider);
    final found = ref.watch(seriesDetailProvider(widget.seriesId).select(
        (d) => d.value == null ? null : findIssues(d.value!.issues, words).length));
    return SizedBox(
      height: grown(context, 28),
      child: Row(children: [
        Expanded(
          child: ShopField(
            controller: _words,
            // That one is the page's under the comic.
            focusNode: SeriesOverReader.of(context) == null
                ? ref.watch(seriesFindFocusProvider)
                : null,
            hint: 'Find an issue',
            icon: Icons.search_rounded,
            onChanged: ref.read(seriesFindProvider.notifier).set,
          ),
        ),
        SayFound(what: words, count: found, one: 'issue', many: 'issues'),
      ]),
    );
  }
}

/// Covers or files.
class _ViewSwitch extends ConsumerWidget {
  final bool files;
  const _ViewSwitch({required this.files});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    Widget side(IconData icon, String label, bool value) => Tooltip(
          message: label,
          child: _PillSide(
            label: label,
            on: files == value,
            onTap: () => ref.read(seriesFilesProvider.notifier).show(value),
            child: SizedBox(
                width: 34,
                child:
                    Icon(icon, size: 15, color: files == value ? c.tx : c.t2)),
          ),
        );
    return _Pill(children: [
      side(Icons.grid_view_rounded, 'Covers', false),
      side(Icons.view_list_rounded, 'Files', true),
    ]);
  }
}

/// A few choices side by side, one of them on.
class _Pill extends ConsumerWidget {
  final List<Widget> children;
  const _Pill({required this.children});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
            color: ShopColors.watch(ref, context).well,
            borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      );
}

class _PillSide extends ConsumerWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Widget child;
  const _PillSide(
      {required this.label,
      required this.on,
      required this.onTap,
      required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      container: true,
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: on ? c.button : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: on ? BorderSide(color: c.buttonBorder) : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          focusColor: c.accent.withValues(alpha: 0.25),
          onTap: onTap,
          child: SizedBox(
              height: grown(context, 24),
              child: Center(widthFactor: 1, child: child)),
        ),
      ),
    );
  }
}

void _openMatch(BuildContext context, SeriesDetail d) => showMatchPanel(context,
    seriesId: d.id, name: d.name, issueCount: d.issueCount);

class _Page extends ConsumerWidget {
  final SeriesDetail detail;
  final bool files;
  const _Page({required this.detail, required this.files});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = detail;
    final unmatched =
        !ref.watch(hiddenDestinationsProvider).contains(NavDestination.review) &&
            (ref
                    .watch(reviewQueueProvider)
                    .value
                    ?.items
                    .any((i) => i.seriesId == d.id) ??
                false);
    final away = offlineFolderOf(d.folderPath, ref.watch(macFoldersProvider));
    // With the server closed, the bar over the page says it.
    final closed = ref.watch(macServerProvider
        .select((s) => s?.state == 'stopped' || s?.state == 'offline'));
    return Column(children: [
      if (away != null && !closed)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
          child: ShopCard(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded,
                  size: 16, color: AppTheme.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${offlineLine([away])} ${connectLine(1)}',
                    style: TextStyle(fontSize: 13, color: context.scheme.tx)),
              ),
            ]),
          ),
        ),
      if (unmatched)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
          child: ShopCard(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(children: [
              Icon(Icons.help_outline_rounded,
                  size: 16, color: context.scheme.t2),
              const SizedBox(width: 8),
              Expanded(
                child: Text("LCS isn't sure which series this is.",
                    style: TextStyle(fontSize: 13, color: context.scheme.tx)),
              ),
              ShopButton('Choose…', onPressed: () => _openMatch(context, d)),
            ]),
          ),
        ),
      _MatchName(d),
      SameNumberLine(d),
      AnnualSuggestion(d,
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
          onMoved: ref.read(desktopSeriesProvider.notifier).close),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          // Asked for in a narrow window, a file's details take the place of
          // the series' own.
          final about = !files ||
              ref.watch(detailsPanelProvider) != true ||
              box.maxWidth >= grown(context, IssueDetailsPanel.width) + 620;
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
                width: about ? 184 + 24 + 22 : 0,
                child: about ? _About(detail: d) : null),
            SizedBox(width: about ? 22 : 24),
            Expanded(
              child: _Issues(key: ValueKey(d.id), detail: d, files: files),
            ),
          ]);
        }),
      ),
    ]);
  }
}

/// Offers the match's own name for a series that goes by its folder's, once.
class _MatchName extends ConsumerWidget {
  final SeriesDetail detail;
  const _MatchName(this.detail);

  Future<void> _answer(BuildContext context, String name, bool take) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final id = detail.id, old = detail.name;
    Future<bool> send(String answer) async {
      try {
        await container.read(apiClientProvider).answerMatchName(id, answer);
      } catch (e) {
        sayDone(messenger, "Couldn't change the name. ${apiErrorText(e)}");
        return false;
      }
      container.invalidate(detailSourcesProvider(id));
      container.read(syncEngineProvider)?.sync().ignore();
      return true;
    }

    if (await send(take ? 'yes' : 'no') && take) {
      sayDone(messenger, '$old is now called $name.', undo: () => send('undo'));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(detailSourcesProvider(detail.id)).value;
    final name = sources?.offeredName ?? '';
    // Taken: the new name can be here before the offer is gone.
    if (name.isEmpty || name == detail.name) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: ShopCard(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: Text(
                'Its match${sources!.isMatched ? ' on ${matchSiteName(sources.url)}' : ''} '
                'is called $name. Your folder keeps its own name.',
                style: TextStyle(fontSize: 13, color: c.tx)),
          ),
          const SizedBox(width: 12),
          ShopButton('Use This Name',
              onPressed: () => _answer(context, name, true)),
          const SizedBox(width: 8),
          ShopButton('No Thanks',
              onPressed: () => _answer(context, name, false)),
        ]),
      ),
    );
  }
}

/// The series itself: cover, name, credits, progress, Read.
class _About extends ConsumerWidget {
  final SeriesDetail detail;
  const _About({required this.detail});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = detail;
    final c = ShopColors.watch(ref, context);
    final source = ref.watch(activeSourceProvider);
    final covers = ref.watch(coversDirProvider);
    // Each name opens every series by them, which Series' filter finds by
    // these same names.
    final writers = splitCreators(d.writer).toSet();
    final artists = splitCreators(d.penciller).toSet().difference(writers);
    final publisher = d.publisher ?? '';
    final years = seriesYears(d);
    final resume = resumeIssueOf(d);
    final sources = ref.watch(detailSourcesProvider(d.id)).value;
    final missing = missingFrom(d, sources);
    final quiet = TextStyle(fontSize: 13, height: 1.35, color: c.t2);
    final page = resume?.currentPage ?? 0;
    return PageAhead(
      seriesId: d.id,
      comicId: resume == null ||
              page >= (resume.totalPages ?? page + 1) ||
              offlineFolderOfIssue(d, resume, ref.watch(macFoldersProvider)) != null
          ? null
          : resume.id,
      page: page,
      child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 4, 22, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CoverDrop(
            of: (id: d.id, name: d.name, series: true),
            child: ShelfCover(
            width: 184,
            file: covers == null
                ? null
                : FileImage(File(p.join(covers, '${d.id}.jpg'))),
            url: d.coverUrl.isEmpty ? '' : '${source.baseUrl}${d.coverUrl}',
          )),
          const SizedBox(height: 16),
          ShopHeading(d.name, size: 21),
          if (publisher.isNotEmpty || years.isNotEmpty) ...[
            const SizedBox(height: 5),
            _Linked(style: quiet, end: years, links: [
              if (publisher.isNotEmpty)
                ShopLink(publisher,
                    tooltip: 'Series from $publisher',
                    onTap: () => showSeriesBy(ref, publisher: publisher)),
            ]),
          ],
          if (writers.isNotEmpty || artists.isNotEmpty) ...[
            const SizedBox(height: 2),
            _Linked(style: quiet, links: [
              for (final name in writers)
                ShopLink(name,
                    tooltip: 'Series written by $name',
                    onTap: () => showSeriesBy(ref, writer: name)),
              for (final name in artists)
                ShopLink(name,
                    tooltip: 'Series drawn by $name',
                    onTap: () => showSeriesBy(ref, penciller: name)),
            ]),
          ],
          if (d.genres.isNotEmpty) ...[
            const SizedBox(height: 2),
            _Linked(style: quiet, links: [
              for (final genre in d.genres)
                ShopLink(genre,
                    tooltip: '$genre series',
                    onTap: () => showSeriesBy(ref, genre: genre)),
            ]),
          ],
          const SizedBox(height: 14),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: d.issueCount > 0 ? d.readCount / d.issueCount : 0,
              minHeight: 4,
              color: c.accent,
              backgroundColor: c.well,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 6),
          Text('${d.readCount} of ${d.issueCount} read', style: quiet),
          SeriesStars(d.id),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(missingLineOf(missing), style: quiet),
            if (_framed(d, missing) && !ref.watch(seriesFilesProvider))
              Align(
                alignment: Alignment.centerLeft,
                child: ShopLink(
                    ref.watch(missingFramesProvider)
                        ? 'Hide empty frames'
                        : 'Show empty frames',
                    tooltip: 'The places of missing issues between the covers',
                    onTap: ref.read(missingFramesProvider.notifier).toggle),
              ),
          ],
          if (sources != null && sources.sameAs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('The same series as', style: quiet),
            _Linked(style: quiet, links: [
              for (final s in sources.sameAs)
                ShopLink(s.name,
                    tooltip: 'Another folder with the same match. Opens it',
                    onTap: () =>
                        ref.read(desktopSeriesProvider.notifier).open(s.id)),
            ]),
          ],
          if (d.joined.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('With the comics of ${d.joined.map((j) => j.name).join(', ')}',
                style: quiet),
            Align(
              alignment: Alignment.centerLeft,
              child: ShopLink('Take apart…',
                  tooltip: 'Make one of them its own series again',
                  onTap: () => chooseApart(context, d)),
            ),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: ShopButton(
                resume == null || !resume.isNumbered
                    ? 'Read'
                    : 'Read ${resume.displayName}',
                primary: true,
                height: 30,
                onPressed: resume == null
                    ? null
                    : () => openSeriesIssue(context, d, resume),
              ),
            ),
            const SizedBox(width: 8),
            _More(detail: d),
          ]),
          const SizedBox(height: 8),
          ShopButton(
            matchLabel(d.enrichmentStatus),
            height: 30,
            onPressed: () => _openMatch(context, d),
          ),
          const SizedBox(height: 8),
          ShopButton(
            'Edit Details…',
            height: 30,
            onPressed: () => showSeriesEditor(context, d),
          ),
          if (d.isAnnual) ...[
            const SizedBox(height: 8),
            ShopButton(
              'Put in Another Series…',
              height: 30,
              onPressed: () => chooseAnnualParent(context, d,
                  onMoved: ref.read(desktopSeriesProvider.notifier).close),
            ),
          ],
          if (d.folderPath.isNotEmpty &&
              source.baseUrl.startsWith('http://127.0.0.1:')) ...[
            const SizedBox(height: 8),
            ShopButton(
              'Show in Finder',
              height: 30,
              onPressed: () =>
                  ref.read(macServerClientProvider).revealInFinder(d.folderPath),
            ),
          ],
          const _OnIPad(),
          if ((d.description ?? '').trim() case final text
              when text.isNotEmpty) ...[
            const SizedBox(height: 16),
            _Description(text, key: ValueKey(d.id)),
          ],
          if (sources?.url case final url? when url.isNotEmpty) ...[
            const SizedBox(height: 14),
            MatchCredit(url),
          ],
        ],
      ),
    ));
  }
}

/// A quiet line for people who read here and don't know of SpinRack. The panel
/// it opens has the code to connect, and the App Store's.
class _OnIPad extends ConsumerWidget {
  const _OnIPad();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(iPadLineProvider)) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(children: [
        Icon(Icons.tablet_mac_rounded, size: 15, color: c.t2),
        const SizedBox(width: 7),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: ShopLink('Read on your iPad or iPhone',
                tooltip: 'Get SpinRack, or show the code to connect',
                onTap: () => showScanCode(context)),
          ),
        ),
        IconButton(
          tooltip: 'Hide this line',
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 24, height: 24),
          icon: Icon(Icons.close_rounded, size: 14, color: c.t2),
          onPressed: ref.read(iPadLineProvider.notifier).hide,
        ),
      ]),
    );
  }
}

/// What the series is about: a few lines of it, and More for the rest.
class _Description extends ConsumerStatefulWidget {
  final String text;
  const _Description(this.text, {super.key});

  @override
  ConsumerState<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends ConsumerState<_Description> {
  static const _lines = 7;
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontSize: 13,
        height: 1.4,
        color: ShopColors.watch(ref, context).tx);
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(
            text: widget.text, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: _lines,
      )..layout(maxWidth: box.maxWidth);
      final long = painter.didExceedMaxLines;
      painter.dispose();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.text,
            style: style,
            maxLines: _open ? null : _lines,
            overflow: _open ? null : TextOverflow.ellipsis),
        if (long) ...[
          const SizedBox(height: 4),
          ShopLink(_open ? 'Less' : 'More',
              tooltip: _open ? null : 'The whole description',
              onTap: () => setState(() => _open = !_open)),
        ],
      ]);
    });
  }
}

/// [links], with commas between, then [end] in plain words.
class _Linked extends StatelessWidget {
  final List<Widget> links;
  final String end;
  final TextStyle style;
  const _Linked({required this.links, required this.style, this.end = ''});

  @override
  Widget build(BuildContext context) => Wrap(children: [
        for (final (i, link) in links.indexed)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: link),
            if (i < links.length - 1 || end.isNotEmpty) Text(', ', style: style),
          ]),
        if (end.isNotEmpty) Text(end, style: style),
      ]);
}

/// The series' menu, for those who don't think to right-click its cover.
class _More extends ConsumerWidget {
  final SeriesDetail detail;
  const _More({required this.detail});

  void _open(BuildContext context, WidgetRef ref) {
    final d = detail;
    final box = context.findRenderObject()! as RenderBox;
    showSeriesMenu(
      context,
      ref,
      box.localToGlobal(box.size.bottomLeft(const Offset(0, 4))),
      id: d.id,
      name: d.name,
      issueCount: d.issueCount,
      enrichmentStatus: d.enrichmentStatus,
      folderPath: d.folderPath,
      detail: d,
      completed: d.issueCount > 0 && d.readCount >= d.issueCount,
      unread: d.readCount == 0 && !d.issues.any((i) => i.status == 'in_progress'),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Tooltip(
      message: 'More for ${detail.name}',
      waitDuration: const Duration(milliseconds: 700),
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        label: 'More for ${detail.name}',
        excludeSemantics: true,
        onTap: () => _open(context, ref),
        child: Material(
          color: c.button,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: c.buttonBorder)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            focusColor: c.accent.withValues(alpha: 0.25),
            onTap: () => _open(context, ref),
            child: SizedBox(
                width: 34,
                height: grown(context, 30),
                child: Icon(Icons.more_horiz_rounded, size: 17, color: c.tx)),
          ),
        ),
      ),
    );
  }
}

/// Whether [missing] issues get a frame each. Not when more are missing than are
/// there: that is a few of a long run, not a run with holes.
bool _framed(SeriesDetail d, List<int> missing) =>
    missing.isNotEmpty && missing.length <= d.regular.length;

/// The issues, as covers or files. Annuals have a tab of their own, so they
/// aren't at the bottom of a long run.
class _Issues extends ConsumerStatefulWidget {
  final SeriesDetail detail;
  final bool files;
  const _Issues({super.key, required this.detail, required this.files});

  @override
  ConsumerState<_Issues> createState() => _IssuesState();
}

class _IssuesState extends ConsumerState<_Issues> {
  bool _annualsTab = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.detail;
    final annuals = d.annuals, regular = d.regular;
    final onAnnuals = annuals.isNotEmpty && (_annualsTab || regular.isEmpty);
    final words = ref.watch(seriesFindProvider).trim();
    final finding = words.isNotEmpty;
    final hideRead = !finding && ref.watch(hideReadProvider).contains(d.id);
    // A search looks in both tabs.
    final all = finding ? d.issues : onAnnuals ? annuals : regular;
    final issues = finding
        ? findIssues(all, words)
        : hideRead
            ? [for (final i in all) if (i.status != 'completed') i]
            : all;
    final missing = finding || onAnnuals || !ref.watch(missingFramesProvider)
        ? const <int>[]
        : missingFrom(d, ref.watch(detailSourcesProvider(d.id)).value);
    // Its own scroll position and selection for each tab.
    final key = ValueKey((onAnnuals, finding));
    final list = issues.isEmpty && all.isNotEmpty
        ? _NoIssues(
            seriesId: d.id, words: words, hidden: all.length, key: key)
        : widget.files
            ? _Files(key: key, detail: d, issues: issues)
            : _IssueShelves(
                key: key,
                detail: d,
                entries: withGaps(
                    issues, _framed(d, missing) ? missing : const []));
    if (annuals.isEmpty || finding) return list;
    final c = ShopColors.watch(ref, context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 24, 12),
          child: Row(children: [
            _Pill(children: [
              for (final (label, value) in const [
                ('Issues', false),
                ('Annuals', true),
              ])
                if (value || regular.isNotEmpty)
                  _PillSide(
                    label: label,
                    on: onAnnuals == value,
                    onTap: () => setState(() => _annualsTab = value),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(label,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: onAnnuals == value ? c.tx : c.t2)),
                    ),
                  ),
            ]),
            if (onAnnuals && !d.countAnnuals) ...[
              const SizedBox(width: 12),
              Flexible(
                child: Text('Not counted',
                    style: TextStyle(fontSize: 13, color: c.t2)),
              ),
            ],
            if (onAnnuals && d.annualSeries.isNotEmpty) ...[
              const SizedBox(width: 12),
              ShopButton('Change…',
                  onPressed: () => showAnnualSeries(context, d)),
            ],
          ]),
        ),
        Expanded(child: list),
      ],
    );
  }
}

/// No issue to list: the search found none, or all are read and hidden.
class _NoIssues extends ConsumerWidget {
  final String seriesId, words;
  final int hidden;
  const _NoIssues(
      {super.key,
      required this.seriesId,
      required this.words,
      required this.hidden});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final finding = words.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ShopHeading(finding ? 'Nothing matches' : 'All read', size: 18),
          const SizedBox(height: 8),
          Text(
              finding
                  ? 'No issue of this series has “$words” in its number, title '
                      'or file name.'
                  : hidden == 1
                      ? '1 read issue is hidden.'
                      : '$hidden read issues are hidden.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, height: 1.4, color: c.t2)),
          const SizedBox(height: 14),
          ShopButton(finding ? 'Show All Issues' : 'Show Read Issues',
              primary: true,
              onPressed: () => finding
                  ? ref.read(seriesFindProvider.notifier).set('')
                  : ref.read(hideReadProvider.notifier).toggle(seriesId)),
        ]),
      ),
    );
  }
}

/// The issues standing on shelves, in the order the server lists them, with an
/// empty frame for each one missing.
class _IssueShelves extends StatefulWidget {
  final SeriesDetail detail;
  final List<IssueGridEntry> entries;
  const _IssueShelves(
      {super.key, required this.detail, required this.entries});

  @override
  State<_IssueShelves> createState() => _IssueShelvesState();
}

class _IssueShelvesState extends State<_IssueShelves> {
  final _grid = GlobalKey<ShelfGridState>();
  final _focus = <String, FocusNode>{};

  @override
  void dispose() {
    for (final f in _focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  FocusNode _focusOf(String id) =>
      _focus.putIfAbsent(id, () => FocusNode(debugLabel: 'issue $id'));

  Future<void> _preview(SeriesIssue issue) async {
    final issues = [for (final e in widget.entries) ?e.issue];
    final at = issues.indexWhere((i) => i.id == issue.id);
    if (at < 0) return;
    var last = issue;
    await showIssuePreview(context, issues, at,
        across: _grid.currentState?.columns ?? 1,
        onShow: (i) {
          last = i;
          _grid.currentState
              ?.reveal(widget.entries.indexWhere((e) => e.issue?.id == i.id));
        },
        onOpen: (i) => openSeriesIssue(context, widget.detail, i));
    if (!mounted) return;
    // On from the one that was looked at last.
    final node = _focusOf(last.id);
    if (node.context != null) node.requestFocus();
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(0, 4, 24, 28),
          sliver: ShelfGrid(
            key: _grid,
            target: 98,
            sized: true,
            gap: 20,
            rowGap: 18,
            itemCount: widget.entries.length,
            itemBuilder: (_, i) => switch (widget.entries[i]) {
              IssueGridEntry(:final issue?) => _IssueOnShelf(
                  key: ValueKey('issue-${issue.id}'),
                  detail: widget.detail,
                  issue: issue,
                  focusNode: _focusOf(issue.id),
                  onPreview: () => _preview(issue)),
              final gap => _MissingOnShelf(gap.missingNumber!),
            },
          ),
        ),
      ]);
}

/// The empty place of issue [number].
class _MissingOnShelf extends ConsumerWidget {
  final int number;
  const _MissingOnShelf(this.number);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      container: true,
      label: 'Issue $number, missing',
      excludeSemantics: true,
      child: Column(children: [
        Expanded(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: AspectRatio(
              aspectRatio: 1 / shelfCoverHeight(1),
              child: CustomPaint(
                painter: DashedFramePainter(color: c.t2),
                child: Center(
                  child: Text('#$number',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: c.t2)),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: ShelfItem.labelGap),
        SizedBox(
          height: ShelfItem.labelHeight(context),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Missing',
                style: TextStyle(fontSize: 11.5, height: 1.3, color: c.t2)),
          ),
        ),
      ]),
    );
  }
}

class _IssueOnShelf extends ConsumerWidget {
  final SeriesDetail detail;
  final SeriesIssue issue;
  final FocusNode focusNode;
  final VoidCallback onPreview;
  const _IssueOnShelf(
      {super.key,
      required this.detail,
      required this.issue,
      required this.focusNode,
      required this.onPreview});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cover = ref.watch(issueCoverUrlProvider(issue.id));
    final away = offlineFolderOfIssue(
            detail, issue, ref.watch(macFoldersProvider)) !=
        null;
    final status = away ? 'Offline' : issueStatusLabel(issue);
    final title = issue.enrichedDisplayTitle ?? issue.displayName;
    return ShelfItem(
      title: title,
      line: status,
      semanticLabel: '$title, $status',
      focusNode: focusNode,
      onPreview: onPreview,
      onOpen: () => openSeriesIssue(context, detail, issue),
      onMenu: (at) => showIssuesMenu(context, ref, at, [issue],
          clicked: issue,
          seriesId: detail.id,
          folderPath: detail.folderPath,
          detail: detail,
          onPreview: onPreview),
      cover: CoverAnchor(
        comicId: issue.id,
        imageUrl: cover,
        radius: 2,
        child: CoverDrop(
          of: (id: issue.id, name: title, series: false),
          child: ShelfCover(url: cover, dimmed: away),
        ),
      ),
    );
  }
}

/// Where the series lives on disk, and each issue's file, with the details of
/// the chosen one beside them.
class _Files extends ConsumerStatefulWidget {
  final SeriesDetail detail;
  final List<SeriesIssue> issues;
  const _Files({super.key, required this.detail, required this.issues});

  @override
  ConsumerState<_Files> createState() => _FilesState();
}

class _FilesState extends ConsumerState<_Files> {
  String? _chosen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final beside = grown(context, IssueDetailsPanel.width) + 16;
        final open = ref.watch(detailsPanelProvider) ??
            box.maxWidth - 24 - beside >= 420;
        return _page(context, open, beside - 16);
      });

  Widget _page(BuildContext context, bool open, double panel) {
    final c = ShopColors.watch(ref, context);
    final detail = widget.detail;
    final path = detail.folderPath;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.folder_outlined, size: 17, color: c.t2),
            const SizedBox(width: 8),
            Expanded(
              child: path.isEmpty
                  ? Text("This source doesn't share file locations.",
                      style: TextStyle(fontSize: 13, color: c.t2))
                  : SelectableText(path,
                      style: TextStyle(fontSize: 13, color: c.tx)),
            ),
            if (path.isNotEmpty) ...[
              const SizedBox(width: 8),
              ShopButton('Copy',
                  onPressed: () => Clipboard.setData(ClipboardData(text: path))),
            ],
            const SizedBox(width: 8),
            ShopButton(open ? 'Hide Details' : 'Show Details',
                onPressed: () =>
                    ref.read(detailsPanelProvider.notifier).show(!open)),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: IssuesTable(
                  seriesId: detail.id,
                  issues: widget.issues,
                  folderPath: path,
                  detail: detail,
                  onOpen: (i) => openSeriesIssue(context, detail, i),
                  onChosen: (i) => setState(() => _chosen = i?.id),
                ),
              ),
              if (open)
                Padding(
                  padding: const EdgeInsets.only(left: 16, bottom: 24),
                  child: SizedBox(
                    width: panel,
                    // As it is by now, read since or with new details.
                    child: IssueDetailsPanel(widget.issues
                        .where((i) => i.id == _chosen)
                        .firstOrNull),
                  ),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}

/// A series' page that couldn't be shown, in a sentence, with what to do.
class SeriesFailed extends ConsumerWidget {
  final String id;
  const SeriesFailed({super.key, required this.id});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A scan can take a series away while its page is open.
    final gone = ref.watch(mirrorLibraryProvider
        .select((l) => l.value?.every((m) => m.series.id != id) ?? false));
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ShopHeading(
              gone
                  ? "This series isn't in your library any more"
                  : "Couldn't open this series",
              size: 20),
          const SizedBox(height: 10),
          Text(
              gone
                  ? 'Its folder was moved, renamed or removed. If the comics '
                      'are still in one of your folders, the next scan finds '
                      'them.'
                  : 'Your comics are safe. Try again.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: ShopColors.watch(ref, context).t2)),
          const SizedBox(height: 16),
          ShopButton('Try Again',
              primary: true,
              onPressed: () => ref.invalidate(seriesDetailProvider(id))),
        ]),
      ),
    );
  }
}
