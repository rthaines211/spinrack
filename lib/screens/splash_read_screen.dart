import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/reading_estimate.dart';
import '../config/scheme.dart';
import '../config/source_urls.dart';
import '../models/arc.dart';
import '../models/comic_info.dart';
import '../models/reading_progress.dart';
import '../models/series.dart';
import '../providers/accent_provider.dart';
import '../providers/arc_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/cover_color_provider.dart';
import '../providers/download_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/read_tab_provider.dart';
import '../providers/reading_pace_provider.dart';
import '../providers/scan_status_provider.dart';
import '../providers/source_provider.dart';
import '../services/arc_shelves.dart';
import '../widgets/cover_flight_route.dart';
import '../widgets/look_parts.dart';
import '../widgets/resume_hero_card.dart' show heroComicInfoProvider, heroTitle, trustedChapters;
import '../widgets/scan_banner.dart';
import '../widgets/splash_cover.dart';
import '../widgets/spinrack_mark.dart';
import '../widgets/sync_progress_view.dart';
import 'arc_common.dart';
import 'read_screen.dart';
import 'series_detail_screen.dart';

/// Look D's Read: the comic you're in, its cover as big as it goes, then one
/// button and what's up next. On iPhone and an upright iPad the cover is above
/// the cut; where the page is wider than it is tall, beside it.
class SplashReadScreen extends ConsumerWidget {
  const SplashReadScreen({super.key});

  /// Room under the page for the floating tab bar (phones; the iPad has the
  /// rail). ponytail: goes with the bar in step 3.
  static const _tabBarRoom = 86.0;

  /// How much of the row under the page an upright iPad shows: its title and
  /// the top of its covers.
  static const _peek = 96.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = !ref.watch(connectivityProvider);
    final page = ref.watch(readTabProvider).when(
          // A first sync can start before the page's first read lands.
          loading: () => FirstSyncCard.shows(ref.watch(syncProgressProvider))
              ? const SafeArea(bottom: false, child: FirstSyncCard())
              : _page(context, null, offline: offline),
          error: (err, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Failed to load: $err',
                  style: TextStyle(color: context.scheme.t2)),
            ),
          ),
          data: (data) {
            if (offline) data = data.onDevice(ref.watch(onDeviceProvider));
            if (data.heroProgress == null) {
              final scan = ref.watch(scanStatusProvider);
              if (data.recentSeries.isEmpty) {
                if (ref.watch(isCustomSourceProvider) &&
                    FirstScanProgress.shows(scan)) {
                  return SafeArea(
                      bottom: false, child: FirstScanProgress(scan: scan));
                }
                if (FirstSyncCard.shows(ref.watch(syncProgressProvider))) {
                  return const SafeArea(bottom: false, child: FirstSyncCard());
                }
              }
            }
            return _page(context, data, offline: offline);
          },
        );
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: RefreshIndicator(
        color: context.scheme.tx,
        backgroundColor: context.scheme.s2,
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () async {
          HapticFeedback.mediumImpact();
          final engine = ref.read(syncEngineProvider);
          if (engine != null) {
            try {
              await engine.sync(force: true);
            } catch (_) {}
          }
          return ref.refresh(readTabProvider.future);
        },
        child: page,
      ),
    );
  }

  /// The page for [data]; null while it loads.
  Widget _page(BuildContext context, ReadTabData? data,
      {required bool offline}) {
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth > box.maxHeight && box.maxWidth >= 640;
      final hero = data?.heroProgress;
      return CoverStripe(
        comicId: hero?.comicId,
        loading: data == null,
        builder: (context, stripe) {
          final Widget cover = data == null
              ? ColoredBox(color: context.scheme.s2)
              : hero == null
                  ? _RackCover(series: data.recentSeries.take(3).toList())
                  : _HeroCover(progress: hero);
          final Widget words = data == null
              ? const SizedBox(height: 230)
              : hero == null
                  ? _EmptyWords(data: data, offline: offline, stripe: stripe)
                  : _HeroWords(progress: hero, stripe: stripe, wide: wide);
          return wide
              ? _wide(context, box, cover, words, data, offline, stripe)
              : _tall(context, box, cover, words, data, offline, stripe);
        },
      );
    });
  }

  Widget _tall(BuildContext context, BoxConstraints box, Widget cover,
      Widget words, ReadTabData? data, bool offline, StripeColors stripe) {
    final big = box.maxWidth >= 560;
    final bottom = LayoutBreakpoint.isTablet(context)
        ? MediaQuery.paddingOf(context).bottom + 12
        : _tabBarRoom;
    final justAdded =
        big ? data?.justAdded ?? const <Series>[] : const <Series>[];
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CoverAbove(
            // Just added starts below the fold: its first row peeks in, so the
            // page shows that it scrolls.
            minHeight:
                box.maxHeight - bottom - (justAdded.isEmpty ? 0 : _peek),
            // Large text or a small screen: the page scrolls rather than
            // squeeze the cover away.
            minCover: math.min(260, box.maxHeight * .35),
            overlap: 64,
            cover: cover,
            panel: CutPanel.below(
              color: stripe.fill,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 76, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    words,
                    if (data != null && data.upNext.isNotEmpty)
                      _UpNext(
                          data.upNext, width: big ? 98 : 44, inline: true),
                  ],
                ),
              ),
            ),
          ),
          if (data != null)
            _ReadingOrders(
              offline: offline,
              width: big ? 98 : 72,
              padding: const EdgeInsets.symmetric(horizontal: 20),
            ),
          if (justAdded.isNotEmpty)
            _JustAdded(
              justAdded,
              width: 98,
              padding: const EdgeInsets.symmetric(horizontal: 20),
            ),
        ],
      ),
    );
  }

  Widget _wide(BuildContext context, BoxConstraints box, Widget cover,
      Widget words, ReadTabData? data, bool offline, StripeColors stripe) {
    const cut = 90.0;
    final panelLeft = box.maxWidth * .42;
    final pad = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: panelLeft + cut,
            child: cover),
        Positioned(
          left: panelLeft,
          top: 0,
          right: 0,
          bottom: 0,
          child: CutPanel.beside(
            cut: cut,
            color: stripe.fill,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  cut + 30, pad.top + 34, 0, pad.bottom + 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minHeight: math.max(
                        0, box.maxHeight - pad.top - pad.bottom - 54)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 24, bottom: 14),
                      child: words,
                    ),
                    if (data != null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (data.upNext.isNotEmpty)
                            _UpNext(data.upNext, width: 88),
                          _ReadingOrders(offline: offline, width: 88),
                          if (data.justAdded.isNotEmpty)
                            _JustAdded(data.justAdded, width: 88),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The hero's cover, under the status bar, opening the comic.
class _HeroCover extends ConsumerWidget {
  final ReadingProgress progress;
  const _HeroCover({required this.progress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    final id = progress.comicId;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
          statusBarBrightness: Brightness.dark,
          statusBarIconBrightness: Brightness.light),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The button says the same: one stop for VoiceOver.
          ExcludeSemantics(
            child: GestureDetector(
              onTap: () => ReadScreen.openReader(context, ref, progress),
              child: SplashCover(
                comicId: id,
                urls: [
                  // The first page is the sharp one; /cover is a thumbnail.
                  ref.watch(activeSourceProvider).page(id, 0),
                  ref.watch(issueCoverUrlProvider(id)),
                ],
              ),
            ),
          ),
          // The clock and battery read on any cover.
          if (top > 0)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: top + 24,
              child: const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x8C000000), Color(0x00000000)],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
              top: top + 8,
              left: 16,
              right: 16,
              child: const Align(
                  alignment: Alignment.topLeft, child: SyncIndicator())),
        ],
      ),
    );
  }
}

class _HeroWords extends ConsumerWidget {
  final ReadingProgress progress;
  final StripeColors stripe;
  final bool wide;
  const _HeroWords(
      {required this.progress, required this.stripe, required this.wide});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(heroComicInfoProvider(progress.comicId)).value;
    final title = heroTitle(progress, info);
    final screen = MediaQuery.sizeOf(context);
    // A phone on its side is wide too, but not large.
    final large = screen.shortestSide >= 560;
    final page = progress.currentPage;
    final total = math.max(progress.totalPages, 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(title,
            sizes: !large
                ? const [44, 37, 30]
                : wide
                    ? const [88, 66, 50]
                    : const [76, 60, 46]),
        const SizedBox(height: 6),
        Text(
          _where(info, page, total, ref.watch(readingPaceProvider)),
          style: TextStyle(
              fontSize: wide && large ? 20 : 16,
              height: 1.25,
              fontWeight: FontWeight.w500,
              color: context.scheme.t2),
        ),
        SizedBox(height: wide ? 18 : 13),
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints:
                BoxConstraints(maxWidth: wide ? 420 : double.infinity),
            child: LookButton(
              label: page == 0 ? 'Start reading' : 'Turn the page',
              semanticLabel: '${page == 0 ? 'Start' : 'Resume'} $title, '
                  'page ${page + 1} of $total',
              colors: stripe,
              onTap: () => ReadScreen.openReader(context, ref, progress),
            ),
          ),
        ),
      ],
    );
  }

  /// "Page 3 of 28, 8 min left", after the issue you're in for a collection
  /// whose chapters name theirs.
  static String _where(ComicInfo? info, int page, int total, double pace) {
    final left = formatMinutesLeft((total - page - 1).clamp(0, total),
        secondsPerPage: pace);
    final time = left.isEmpty ? '' : ', $left';
    final chapters = trustedChapters(info?.chapters ?? const []);
    final at = chapters.isEmpty
        ? null
        : chapters[math.max(0, chapters.lastIndexWhere((c) => c.page <= page))];
    final where = 'Page ${page + 1} of $total$time';
    return at == null ? where : 'Now in ${at.issue}\n$where';
  }
}

/// A page title: the first of [sizes] for a short one, smaller for longer
/// ones, wrapping rather than cut off. It is display type already, so it grows
/// less with the system text size than the words around it.
class _Title extends StatelessWidget {
  final String text;
  final List<double> sizes;
  const _Title(this.text, {required this.sizes});

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.35,
        child: LookHeading(
          text,
          fontSize: sizes[text.length <= 21
              ? 0
              : text.length <= 44
                  ? 1
                  : 2],
          maxLines: 4,
        ),
      );
}

/// Nothing in progress.
class _EmptyWords extends ConsumerWidget {
  final ReadTabData data;
  final bool offline;
  final StripeColors stripe;
  const _EmptyWords(
      {required this.data, required this.offline, required this.stripe});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, line) = offline && data.recentSeries.isEmpty
        ? (
            'Nothing to read offline',
            'Download comics to this ${LayoutBreakpoint.deviceNoun} to read '
                'them without a connection.'
          )
        : (
            data.recentSeries.any((s) => !s.isUnread)
                ? 'Pick your next comic'
                : 'Pick your first comic',
            'No comics in progress. Start reading from the Library tab.'
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(title, sizes: const [44, 44, 37]),
        const SizedBox(height: 8),
        Text(line,
            style: TextStyle(
                fontSize: 16, height: 1.35, color: context.scheme.t2)),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: LookButton(
              label: 'Open Library',
              colors: stripe,
              onTap: () => ref
                  .read(navigationProvider.notifier)
                  .go(NavDestination.library),
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

/// The empty page's picture: the three newest series on yellow, tilted like
/// comics on a counter; the rack while there are none.
class _RackCover extends ConsumerWidget {
  final List<Series> series;
  const _RackCover({required this.series});

  static const _tilts = [-.12, .03, .14];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    final baseUrl = ref.watch(activeSourceProvider.select((s) => s.baseUrl));
    return ColoredBox(
      color: fill,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 72),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: series.isEmpty
                  ? SpinRackMark(
                      size: 220,
                      accent: Scheme.onAccent(fill),
                      rackColor: Scheme.onAccent(fill))
                  : Row(
                      children: [
                        for (final (i, s) in series.indexed)
                          Transform.rotate(
                            angle: _tilts[i],
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: _SmallCover(
                                url: s.coverUrl.isEmpty
                                    ? null
                                    : '$baseUrl${s.coverUrl}',
                                label: 'Open ${s.name}',
                                width: 124,
                                onTap: () => _openSeries(context, s),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

void _openSeries(BuildContext context, Series s) {
  HapticFeedback.selectionClick();
  Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/series-detail'),
        builder: (_) => SeriesDetailScreen(seriesId: s.id),
      ));
}

/// A cover in an ink frame that opens something.
class _SmallCover extends ConsumerWidget {
  final String? url;
  final String label;
  final double width;
  final VoidCallback onTap;

  /// The issue it shows, for the flight into the reader.
  final String? comicId;

  const _SmallCover({
    required this.url,
    required this.label,
    required this.width,
    required this.onTap,
    this.comicId,
  });

  /// Comic covers' own shape.
  static double heightFor(double width) => width * 1.54;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = this.url;
    final blank = ColoredBox(color: context.scheme.s2);
    Widget cover = url == null
        ? blank
        : Image(
            image: ResizeImage(ref.watch(coverImageProvider(url)), width: 360),
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            gaplessPlayback: true,
            frameBuilder: (_, child, frame, _) => frame == null ? blank : child,
            errorBuilder: (_, _, _) => blank,
          );
    if (comicId != null && url != null) {
      cover = CoverAnchor(
          comicId: comicId!, imageUrl: url, radius: 0, child: cover);
    }
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: heightFor(width),
          child: InkFrame(width: width < 60 ? 1.5 : 2, child: cover),
        ),
      ),
    );
  }
}

/// A row of covers that scrolls sideways.
class _CoverRow extends StatelessWidget {
  final int count;
  final double width;
  final EdgeInsets padding;
  final Widget Function(BuildContext context, int i) builder;

  const _CoverRow({
    required this.count,
    required this.width,
    required this.builder,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: _SmallCover.heightFor(width),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: padding,
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: 9),
          itemBuilder: builder,
        ),
      );
}

class _RowTitle extends StatelessWidget {
  final String text;
  final String? trailing;
  const _RowTitle(this.text, {this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 9),
        // The count drops under the title when both don't fit on a line.
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 10,
          children: [
            Semantics(
              header: true,
              child: Text(text,
                  style: TextStyle(
                      fontSize: 18,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: context.scheme.tx)),
            ),
            if (trailing != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(trailing!,
                    style: TextStyle(fontSize: 14, color: context.scheme.t2)),
              ),
          ],
        ),
      );
}

/// The other comics in progress. [inline] puts the words beside small covers,
/// as on iPhone, unless the text is too large for that.
class _UpNext extends ConsumerWidget {
  final List<ReadingProgress> comics;
  final double width;
  final bool inline;
  const _UpNext(this.comics, {required this.width, this.inline = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = _CoverRow(
      count: comics.length,
      width: width,
      builder: (context, i) => Consumer(builder: (context, ref, _) {
        final p = comics[i];
        return _SmallCover(
          comicId: p.comicId,
          url: ref.watch(issueCoverUrlProvider(p.comicId)),
          label: 'Read ${heroTitle(p, null)}, '
              'page ${p.currentPage + 1} of ${p.totalPages}',
          width: width,
          onTap: () => ReadScreen.openReader(context, ref, p),
        );
      }),
    );
    if (!inline || MediaQuery.textScalerOf(context).scale(15) > 20) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [const _RowTitle('Up next'), row],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          SizedBox(
            width: 68,
            child: Text('Up next',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.scheme.tx)),
          ),
          Expanded(child: row),
        ],
      ),
    );
  }
}

class _JustAdded extends ConsumerWidget {
  final List<Series> series;
  final double width;
  final EdgeInsets padding;
  const _JustAdded(this.series,
      {required this.width, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baseUrl = ref.watch(activeSourceProvider.select((s) => s.baseUrl));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: padding, child: const _RowTitle('Just added')),
        _CoverRow(
          count: series.length,
          width: width,
          padding: padding,
          builder: (context, i) {
            final s = series[i];
            return _SmallCover(
              url: s.coverUrl.isEmpty ? null : '$baseUrl${s.coverUrl}',
              label: 'Open ${s.name}',
              width: width,
              onTap: () => _openSeries(context, s),
            );
          },
        ),
      ],
    );
  }
}

/// The user's own reading orders, one row each from the next unread issue on;
/// finished ones drop off. A tap reads on through the whole order.
class _ReadingOrders extends ConsumerWidget {
  final bool offline;
  final double width;
  final EdgeInsets padding;
  const _ReadingOrders(
      {required this.offline,
      required this.width,
      this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = (ref.watch(arcsProvider).value ?? const <Arc>[])
        .where((a) => a.source == 'user');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final arc in mine) _order(context, ref, arc)],
    );
  }

  Widget _order(BuildContext context, WidgetRef ref, Arc arc) {
    final issues = ref.watch(arcIssuesProvider(arc.id)).value ?? const [];
    final start = arcCurrentIndex(issues);
    if (issues.isEmpty || start < 0) return const SizedBox.shrink();
    final onDevice = offline ? ref.watch(onDeviceProvider).comicIds : null;
    final shown = [
      for (var i = start; i < issues.length; i++)
        if (onDevice == null || onDevice.contains(issues[i].id)) i,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    final read = issues.where((i) => i.status == 'completed').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: padding,
          child: _RowTitle(arc.name, trailing: '$read of ${issues.length} read'),
        ),
        _CoverRow(
          count: shown.length,
          width: width,
          padding: padding,
          builder: (context, n) => Consumer(builder: (context, ref, _) {
            final issue = issues[shown[n]];
            return _SmallCover(
              comicId: issue.id,
              url: ref.watch(issueCoverUrlProvider(issue.id)),
              label: 'Read ${issueLabel(issue)}',
              width: width,
              onTap: () => openArcIssue(context, arc, issues, shown[n]),
            );
          }),
        ),
      ],
    );
  }
}

/// Stacks [cover] over [panel], at least [minHeight] tall together: the panel
/// takes the height it needs and the cover the rest, never less than
/// [minCover]. The cover reaches [overlap] further down, behind the panel's
/// angled edge.
class _CoverAbove extends SlottedMultiChildRenderObjectWidget<bool, RenderBox> {
  final double minHeight, minCover, overlap;
  final Widget cover, panel;

  const _CoverAbove({
    required this.minHeight,
    required this.minCover,
    required this.overlap,
    required this.cover,
    required this.panel,
  });

  /// true: the cover, painted first.
  @override
  Iterable<bool> get slots => const [true, false];

  @override
  Widget? childForSlot(bool slot) => slot ? cover : panel;

  @override
  _RenderCoverAbove createRenderObject(BuildContext context) =>
      _RenderCoverAbove(minHeight, minCover, overlap);

  @override
  void updateRenderObject(BuildContext context, _RenderCoverAbove r) {
    if (r.minHeight == minHeight &&
        r.minCover == minCover &&
        r.overlap == overlap) {
      return;
    }
    r
      ..minHeight = minHeight
      ..minCover = minCover
      ..overlap = overlap
      ..markNeedsLayout();
  }
}

class _RenderCoverAbove extends RenderBox
    with SlottedContainerRenderObjectMixin<bool, RenderBox> {
  double minHeight, minCover, overlap;
  _RenderCoverAbove(this.minHeight, this.minCover, this.overlap);

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final cover = childForSlot(true)!, panel = childForSlot(false)!;
    panel.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final coverHeight = math.max(minCover, minHeight - panel.size.height);
    cover.layout(BoxConstraints.tight(Size(width, coverHeight + overlap)));
    (panel.parentData! as BoxParentData).offset = Offset(0, coverHeight);
    size = constraints.constrain(Size(width, coverHeight + panel.size.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in [childForSlot(true)!, childForSlot(false)!]) {
      context.paintChild(
          child, offset + (child.parentData! as BoxParentData).offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in [childForSlot(false)!, childForSlot(true)!]) {
      final hit = result.addWithPaintOffset(
        offset: (child.parentData! as BoxParentData).offset,
        position: position,
        hitTest: (result, at) => child.hitTest(result, position: at),
      );
      if (hit) return true;
    }
    return false;
  }
}
