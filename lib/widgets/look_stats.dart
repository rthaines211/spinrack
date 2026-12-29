import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../config/source_urls.dart';
import '../models/reading_progress.dart';
import '../models/reading_session.dart';
import '../models/series.dart';
import '../models/stats_summary.dart';
import '../providers/accent_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/pro_provider.dart';
import '../providers/read_tab_provider.dart';
import '../providers/source_provider.dart';
import '../providers/stats_provider.dart';
import '../screens/read_screen.dart';
import '../screens/series_detail_screen.dart';
import '../services/reading_panels.dart';
import 'connectivity_overlay.dart';
import 'focus_tap.dart';
import 'look_controls.dart';
import 'look_cover_header.dart';
import 'look_library.dart' show lookMargin;
import 'look_parts.dart';
import 'missing_issue_slot.dart' show DashedFramePainter;
import 'pro_sheet.dart';
import 'spinrack_mark.dart';
import 'splash_cover.dart';
import 'stats_share_card.dart';
import 'this_week_card.dart';

enum _Tab { week, month, all }

/// Look D's Stats: a comic page with a panel for each day you read, cut from
/// that day's cover. `StatsScreen` hands over to it.
class LookStatsPage extends ConsumerStatefulWidget {
  const LookStatsPage({super.key});

  @override
  ConsumerState<LookStatsPage> createState() => _LookStatsPageState();
}

class _LookStatsPageState extends ConsumerState<LookStatsPage> {
  _Tab _tab = _Tab.week;
  int _what = 0;

  Future<void> _refresh() async {
    unawaited(HapticFeedback.mediumImpact());
    ref.invalidate(statsSummaryProvider);
    ref.invalidate(recentSessionsProvider);
    unawaited(ref.read(statsHistoryProvider.notifier).refresh());
    try {
      await ref.read(statsSummaryProvider.future);
    } catch (_) {} // the page says so
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: LayoutBuilder(builder: (context, box) {
        if (!ref.watch(proProvider)) return _locked(context, box);
        final summary = ref.watch(statsSummaryProvider);
        final sessions = ref.watch(recentSessionsProvider);
        return switch ((summary, sessions)) {
          (AsyncValue(:final value?), AsyncValue(value: final read?)) =>
            _page(context, box, value, read),
          (AsyncError(), _) || (_, AsyncError()) => _plain(context, [
              LookMessage(
                title: "Couldn't load your stats",
                line: 'Check the connection to your server, then try again.',
                actions: [
                  LookButton(
                      label: 'Try again',
                      colors: highlightStripe(ref),
                      onTap: _refresh),
                ],
              ),
            ]),
          _ => _plain(context, [
              Padding(
                padding:
                    EdgeInsets.symmetric(horizontal: lookMargin(context)),
                child: _BlankPage(height: _pageHeight(box, 4)),
              ),
            ]),
        };
      }),
    );
  }

  // -- Parts of the page ----------------------------------------------------

  Widget _head(BuildContext context, {VoidCallback? onShare}) => LookPageHead(
        'Stats',
        actions: [
          if (onShare != null)
            LookIconButton(Icons.ios_share_rounded,
                label: 'Share your week', onTap: onShare),
        ],
      );

  Widget _tabs() => LookSegments(
        options: const [
          (_Tab.week, 'Week'),
          (_Tab.month, 'Month'),
          (_Tab.all, 'All time'),
        ],
        value: _tab,
        onChanged: (t) => setState(() => _tab = t),
      );

  Widget _plain(BuildContext context, List<Widget> children) => ListView(
        padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 28),
        children: [_head(context), ...children],
      );

  /// The comic page, sized so the numbers under it show without scrolling.
  double _pageHeight(BoxConstraints box, int rows) {
    if (box.maxWidth >= 700) {
      return math.min(box.maxHeight * .62, rows * 230 + 40);
    }
    final pad = MediaQuery.paddingOf(context);
    final around = pad.top + pad.bottom + 250;
    return math.min(
        rows * 136.0 + 20, math.max(rows * 84.0, box.maxHeight - around));
  }

  Widget _page(BuildContext context, BoxConstraints box, StatsSummary summary,
      List<ReadingSession> read) {
    final now = DateTime.now();
    final week = weekPanels(read, now);
    final panels = _tab == _Tab.month ? monthPanels(read, now) : week;
    final blank = StatsShareCard.isEmpty(summary) && read.isEmpty;
    if (blank) return _empty(context, box);

    final share = week.isEmpty
        ? null
        : () => showLookSheet<void>(
            context,
            (_) => _ShareSheet(
                panels: week, streak: summary.streak.current, summary: summary));
    final numbers = _numbers(summary, read, panels, now);
    final wide = box.maxWidth >= 900 && box.maxWidth > box.maxHeight;
    if (wide) {
      return _wide(context, box, summary, panels, numbers, share);
    }
    final margin = lookMargin(context);
    final side = EdgeInsets.symmetric(horizontal: margin);
    return RefreshIndicator(
      color: context.scheme.tx,
      backgroundColor: context.scheme.s2,
      onRefresh: _refresh,
      child: ListView(
        padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 28),
        children: [
          _head(context, onShare: share),
          Padding(
            padding: side,
            child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: _tabs())),
          ),
          const SizedBox(height: 12),
          if (_tab == _Tab.all) ...[
            Padding(padding: side, child: _AllTime(summary)),
            Padding(padding: side, child: _more(context, summary)),
            Padding(padding: side, child: _Hours(summary.hourHistogram)),
          ] else ...[
            Padding(padding: side, child: _panelsOrNote(box, panels)),
            // The page ends in the cut, like a cover does.
            Padding(
              padding: const EdgeInsets.only(top: 26),
              child: CutPanel.below(
                cut: 34,
                color: highlightStripe(ref).fill,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(margin, 44, margin, 0),
                  child: _NumberPair(numbers),
                ),
              ),
            ),
          ],
          Padding(
            padding: side,
            child: _RecentHistory(onAll: () => _openHistory(context)),
          ),
          if (_tab != _Tab.all)
            Padding(padding: side, child: _more(context, summary)),
        ],
      ),
    );
  }

  Widget _panelsOrNote(BoxConstraints box, List<ReadingPanel> panels) {
    if (panels.isEmpty) {
      return Text(
          _tab == _Tab.month
              ? 'Nothing read this month yet.'
              : 'Nothing read in the last 7 days.',
          style: TextStyle(fontSize: 17, height: 1.35, color: context.scheme.t2));
    }
    return PanelPage(panels,
        height: _pageHeight(box, panelRows(panels.length).length),
        onOpen: _openSeries);
  }

  /// iPad on its side: the comic page fills the left, the rest scrolls beside
  /// the cut.
  Widget _wide(
      BuildContext context,
      BoxConstraints box,
      StatsSummary summary,
      List<ReadingPanel> panels,
      List<(String, String)> numbers,
      VoidCallback? share) {
    const cut = 60.0;
    final side = math.max(360.0, box.maxWidth * .34);
    final pad = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          right: side,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _head(context, onShare: share),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 44, 12),
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: _tabs())),
              ),
              Expanded(
                child: _tab == _Tab.all
                    ? ListView(
                        padding:
                            EdgeInsets.fromLTRB(28, 0, 44, pad.bottom + 20),
                        children: [
                          _AllTime(summary),
                          _Hours(summary.hourHistogram),
                        ],
                      )
                    : Padding(
                        padding:
                            EdgeInsets.fromLTRB(28, 0, 40, pad.bottom + 20),
                        child: panels.isEmpty
                            ? _panelsOrNote(box, panels)
                            : LayoutBuilder(
                                builder: (context, left) => PanelPage(
                                  panels,
                                  wide: true,
                                  height: math.min(
                                      left.maxHeight,
                                      panelRows(panels.length, wide: true)
                                              .length *
                                          300),
                                  onOpen: _openSeries,
                                ),
                              ),
                      ),
              ),
            ],
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: side,
          child: CutPanel.beside(
            cut: cut,
            band: 16,
            line: 4,
            color: highlightStripe(ref).fill,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                  cut + 12, pad.top + 24, 28, pad.bottom + 28),
              children: [
                for (final (big, small) in numbers) ...[
                  _Number(big, small, size: 50),
                  const SizedBox(height: 14),
                ],
                LookPlainButton('Reading history',
                    onTap: () => _openHistory(context)),
                _more(context, summary),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<(String, String)> _numbers(StatsSummary summary,
      List<ReadingSession> read, List<ReadingPanel> panels, DateTime now) {
    String n(int v, String one) => '${_grouped(v)} ${v == 1 ? one : '${one}s'}';
    if (_tab == _Tab.all) {
      final top = summary.hourHistogram.isEmpty
          ? null
          : summary.hourHistogram.reduce((a, b) => b.pages > a.pages ? b : a);
      return [
        if (top != null && top.pages > 0)
          (_hourLabel(context, top.hour), 'when you read most'),
      ];
    }
    final pages = panels.fold(0, (sum, p) => sum + p.pages);
    final time = formatReadFor(panels.fold(0, (sum, p) => sum + p.seconds));
    if (_tab == _Tab.month) {
      final first = DateTime(now.year, now.month);
      final comics = {
        for (final s in read)
          if (!s.startedAt.toLocal().isBefore(first)) s.comicId,
      }.length;
      return [
        (n(pages, 'page'), 'in ${monthName(now)}, $time'),
        ('$comics', comics == 1 ? 'comic opened' : 'comics opened'),
      ];
    }
    final streak = summary.streak;
    return [
      (n(pages, 'page'), 'in the last 7 days, $time'),
      if (streak.current > 0)
        (
          n(streak.current, 'day'),
          streak.longest > streak.current
              ? 'in a row, best is ${streak.longest}'
              : 'in a row, your best',
        )
      else if (streak.longest > 0)
        (n(streak.longest, 'day'), 'your longest streak'),
    ];
  }

  Widget _more(BuildContext context, StatsSummary summary) {
    final what = [
      ('Genres', summary.topGenres),
      ('Publishers', summary.topPublishers),
      ('Writers', summary.topWriters),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (summary.topSeries.isNotEmpty) ...[
          const _Heading('Most read'),
          _MostRead(summary.topSeries, onOpen: _openSeries),
        ],
        if (what.any((w) => w.$2.isNotEmpty)) ...[
          const _Heading('What you read'),
          LookSegments(
            options: [for (final (i, w) in what.indexed) (i, w.$1)],
            value: _what,
            onChanged: (i) => setState(() => _what = i),
          ),
          const SizedBox(height: 10),
          _Bars(what[_what].$2,
              none: 'Your comics list no ${what[_what].$1.toLowerCase()}.'),
        ],
      ],
    );
  }

  void _openSeries(String seriesId) {
    if (seriesId.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/series-detail'),
      builder: (_) => SeriesDetailScreen(seriesId: seriesId),
    ));
  }

  void _openHistory(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/reading-history'),
        builder: (_) => const LookHistoryScreen(),
      ));

  // -- Nothing read, and not Pro ----------------------------------------------

  Widget _empty(BuildContext context, BoxConstraints box) => _notice(
        context,
        box,
        art: (height) => _BlankPage(height: height),
        title: 'Your page is blank',
        line: 'Read a few pages and the first panel gets drawn.',
        button: 'Pick a comic',
        onTap: () {
          Navigator.of(context).popUntil((r) => r.isFirst);
          ref.read(navigationProvider.notifier).go(NavDestination.library);
        },
      );

  Widget _locked(BuildContext context, BoxConstraints box) {
    final data = ref.watch(readTabProvider).value;
    final covers = [
      for (final s in data?.recentSeries ?? const <Series>[])
        if (s.coverUrl.isNotEmpty) s,
    ];
    final week = data?.stats;
    return _notice(
      context,
      box,
      art: (height) => covers.length < 3
          ? _BlankPage(height: height)
          : _ExamplePage(covers, height: height),
      title: 'Draw your week',
      line: [
        if (week != null) '${ThisWeekCard.weekLine(week)}.',
        'Pro turns every day you read into a panel, cut from that comic’s '
            'cover, and adds streaks, hours and what you read most.',
      ].join(' '),
      button: 'See SpinRack Pro',
      onTap: () => showProSheet(context),
      under: 'One purchase. No subscription.',
    );
  }

  Widget _notice(BuildContext context, BoxConstraints box,
      {required Widget Function(double height) art,
      required String title,
      required String line,
      required String button,
      required VoidCallback onTap,
      String? under}) {
    final margin = lookMargin(context);
    final height = (box.maxHeight * .46).clamp(180.0, 520.0);
    return ListView(
      padding:
          EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 28),
      children: [
        _head(context),
        Padding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: art(height)),
        Padding(
          padding: const EdgeInsets.only(top: 26),
          child: CutPanel.below(
            cut: 46,
            color: highlightStripe(ref).fill,
            child: Padding(
              padding: EdgeInsets.fromLTRB(margin, 58, margin, 0),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.5,
                          child: LookHeading(title, fontSize: 42)),
                      const SizedBox(height: 6),
                      Text(line,
                          style: TextStyle(
                              fontSize: 16.5,
                              height: 1.38,
                              color: context.scheme.tx)),
                      const SizedBox(height: 16),
                      LookButton(
                          label: button,
                          colors: highlightStripe(ref),
                          onTap: onTap),
                      if (under != null) ...[
                        const SizedBox(height: 10),
                        Text(under,
                            style: TextStyle(
                                fontSize: 15, color: context.scheme.t2)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A look D page's top: Back when there is somewhere to go back to, its name,
/// and its buttons.
class LookPageHead extends ConsumerWidget {
  final String title;
  final List<Widget> actions;
  const LookPageHead(this.title, {super.key, this.actions = const []});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tablet = LayoutBreakpoint.isTablet(context);
    final back = Navigator.canPop(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          back ? 8 : lookMargin(context),
          MediaQuery.paddingOf(context).top +
              offlineStripRoom(context, ref) +
              (tablet ? 14 : 4),
          8,
          tablet ? 10 : 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            if (back) ...[
              LookIconButton(Icons.arrow_back_ios_new_rounded,
                  label: 'Back', size: 21, onTap: () => Navigator.pop(context)),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.35,
                child: LookHeading(title,
                    fontSize: tablet ? 50 : 38, maxLines: 1),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 26, bottom: 9),
        child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.5, child: LookHeading(text, fontSize: 27)),
      );
}

class _Number extends StatelessWidget {
  final String big, small;
  final double size;
  final bool end;
  const _Number(this.big, this.small, {this.size = 42, this.end = false});

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(
          crossAxisAlignment:
              end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(big,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.4),
                  style: lookDisplayStyle(big,
                      fontSize: size, color: context.scheme.tx)),
            ),
            Text(small,
                textAlign: end ? TextAlign.end : TextAlign.start,
                style: TextStyle(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: context.scheme.t2)),
          ],
        ),
      );
}

class _NumberPair extends StatelessWidget {
  final List<(String, String)> numbers;
  const _NumberPair(this.numbers);

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, (big, small)) in numbers.indexed) ...[
            if (i > 0) const SizedBox(width: 14),
            Expanded(
                flex: i == 0 ? 5 : 4, child: _Number(big, small, end: i > 0)),
          ],
        ],
      );
}

// -- The comic page -----------------------------------------------------------

/// A panel's outline: its sides lean where another panel is beside it.
Path _panelPath(Size size, double inset, {double left = 0, double right = 0}) =>
    Path()
      ..moveTo(left + inset, inset)
      ..lineTo(size.width - inset, inset)
      ..lineTo(size.width - right - inset, size.height - inset)
      ..lineTo(inset, size.height - inset)
      ..close();

class _PanelClip extends CustomClipper<Path> {
  final double inset, left, right;
  const _PanelClip(this.inset, this.left, this.right);

  @override
  Path getClip(Size size) =>
      _panelPath(size, inset, left: left, right: right);

  @override
  bool shouldReclip(_PanelClip old) =>
      old.inset != inset || old.left != left || old.right != right;
}

/// Rows of leaning boxes [height] tall in all, each built by [builder] with
/// how far its sides lean.
class _PanelRows extends StatelessWidget {
  final List<int> pages;
  final double height;
  final bool wide;
  final Widget Function(int index, double left, double right) builder;

  const _PanelRows(
      {required this.pages,
      required this.height,
      this.wide = false,
      required this.builder});

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    final lean = wide ? 26.0 : 18.0;
    final rows = panelRows(pages.length, wide: wide);
    final most = pages.isEmpty ? 1 : math.max(1, pages.reduce(math.max));
    var at = 0;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          for (final (r, n) in rows.indexed) ...[
            if (r > 0) const SizedBox(height: gap),
            Expanded(
              // A row with a day you read a lot is taller, up to double.
              flex: 100 +
                  100 *
                      pages.sublist(at, at + n).reduce(math.max) ~/
                      most,
              child: _row(at, at += n, lean, gap),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(int from, int to, double lean, double gap) =>
      LayoutBuilder(builder: (context, box) {
        final shares = panelShares(pages.sublist(from, to));
        var edge = 0.0;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (i, share) in shares.indexed)
              () {
                final first = i == 0, last = i == shares.length - 1;
                final start =
                    first ? 0.0 : edge * box.maxWidth - lean / 2 + gap / 2;
                edge += share;
                final end = last
                    ? box.maxWidth
                    : edge * box.maxWidth + lean / 2 - gap / 2;
                return Positioned(
                  left: start,
                  top: 0,
                  bottom: 0,
                  width: math.max(0, end - start),
                  child: builder(
                      from + i, first ? 0.0 : lean, last ? 0.0 : lean),
                );
              }(),
          ],
        );
      });
}

/// The page itself: a panel for each of [panels].
class PanelPage extends ConsumerWidget {
  final List<ReadingPanel> panels;
  final double height;
  final bool wide;
  final ValueChanged<String> onOpen;

  const PanelPage(this.panels,
      {super.key,
      required this.height,
      this.wide = false,
      required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(activeSourceProvider);
    final issues = ref
            .watch(sessionIssuesProvider(
                sessionIssuesKey([for (final p in panels) p.most])))
            .value ??
        const <String, SeriesIssue>{};
    return _PanelRows(
      pages: [for (final p in panels) p.pages],
      height: height,
      wide: wide,
      builder: (i, left, right) {
        final p = panels[i], id = p.most.comicId;
        return _Panel(
          label: p.label,
          short: p.short,
          pages: p.pages,
          left: left,
          right: right,
          big: wide,
          semantics: '${p.label}, ${p.pages} '
              '${p.pages == 1 ? 'page' : 'pages'}, '
              '${sessionName(p.most, issues[id])}',
          onTap: () => onOpen(p.most.seriesId),
          art: SplashCover(
            comicId: id,
            width: 900,
            // Past the logo's top edge, where the picture starts.
            alignment: const Alignment(0, -.55),
            urls: [source.page(id, 0), ref.watch(issueCoverUrlProvider(id))],
          ),
        );
      },
    );
  }
}

class _Panel extends ConsumerWidget {
  final String label, short, semantics;
  final int pages;
  final double left, right;
  final bool big;
  final Widget art;
  final VoidCallback? onTap;

  const _Panel(
      {required this.label,
      required this.short,
      required this.semantics,
      required this.pages,
      required this.left,
      required this.right,
      required this.big,
      required this.art,
      this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider), ink = context.scheme.ink;
    final panel = LayoutBuilder(builder: (context, box) {
      final number = math.min(big ? 60.0 : 46.0, box.maxHeight * .36);
      final text = box.maxWidth < 150 ? short : label;
      return Stack(
        fit: StackFit.expand,
        children: [
          ClipPath(
              clipper: _PanelClip(0, left, right),
              child: ColoredBox(color: ink)),
          ClipPath(clipper: _PanelClip(3, left, right), child: art),
          Positioned(
            left: left,
            top: 0,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: math.max(0, box.maxWidth - left - 6)),
              child: Container(
                padding: const EdgeInsets.fromLTRB(9, 4, 9, 2),
                decoration: BoxDecoration(
                    color: fill, border: Border.all(color: lookInk, width: 2)),
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textScaler: MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.3),
                    style: lookDisplayStyle(text,
                        fontSize: big ? 21 : 17,
                        color: Scheme.onAccent(fill))),
              ),
            ),
          ),
          Positioned(
            right: right,
            bottom: 0,
            child: CustomPaint(
              painter: const _NumberBox(),
              child: Padding(
                padding: EdgeInsets.fromLTRB(number * .42, 3, 9, 1),
                child: Text('$pages',
                    textScaler: TextScaler.noScaling,
                    style: lookDisplayStyle('$pages',
                        fontSize: number, color: lookInk)),
              ),
            ),
          ),
        ],
      );
    });
    final tap = onTap;
    if (tap == null) return panel;
    return Semantics(
      container: true,
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: tap,
      child: GestureDetector(
          behavior: HitTestBehavior.opaque, onTap: tap, child: panel),
    );
  }
}

/// White, its left side leaning, in a black line.
class _NumberBox extends CustomPainter {
  const _NumberBox();

  @override
  void paint(Canvas canvas, Size size) {
    final lean = size.height * .22;
    final path = Path()
      ..moveTo(lean, 1.5)
      ..lineTo(size.width - 1.5, 1.5)
      ..lineTo(size.width - 1.5, size.height - 1.5)
      ..lineTo(1, size.height - 1.5)
      ..close();
    canvas
      ..drawPath(path, Paint()..color = Colors.white)
      ..drawPath(
          path,
          Paint()
            ..color = lookInk
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_NumberBox old) => false;
}

/// Empty frames where panels will be.
class _BlankPage extends StatelessWidget {
  final double height;
  const _BlankPage({required this.height});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: Column(children: [
            for (final (i, row) in const [
              [4, 6],
              [1],
              [6, 4],
            ].indexed) ...[
              if (i > 0) const SizedBox(height: 9),
              Expanded(
                flex: i == 1 ? 4 : 3,
                child: Row(children: [
                  for (final (j, flex) in row.indexed) ...[
                    if (j > 0) const SizedBox(width: 9),
                    Expanded(
                      flex: flex,
                      child: CustomPaint(
                          painter: DashedFramePainter(color: context.scheme.t3),
                          child: const SizedBox.expand()),
                    ),
                  ],
                ]),
              ),
            ],
          ]),
        ),
      );
}

/// What Pro draws, from covers in the reader's own Library. The numbers are
/// made up, so it says Example.
class _ExamplePage extends ConsumerWidget {
  final List<Series> covers;
  final double height;
  const _ExamplePage(this.covers, {required this.height});

  static const _days = [
    ('Thursday', 'Thu', 28),
    ('Friday', 'Fri', 61),
    ('Saturday', 'Sat', 54),
    ('Today', 'Today', 22),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = ref.watch(activeSourceProvider.select((s) => s.baseUrl));
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          children: [
            _PanelRows(
              pages: [for (final d in _days) d.$3],
              height: height,
              builder: (i, left, right) {
                final (label, short, pages) = _days[i];
                return _Panel(
                  label: label,
                  short: short,
                  semantics: '',
                  pages: pages,
                  left: left,
                  right: right,
                  big: false,
                  art: _SeriesCover('$base${covers[i % covers.length].coverUrl}'),
                );
              },
            ),
            Positioned(
              right: 14,
              top: height * .4,
              child: Transform.rotate(
                angle: -.1,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                  decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: lookInk, width: 2)),
                  child: Text('Example',
                      textScaler: TextScaler.noScaling,
                      style: lookDisplayStyle('Example',
                          fontSize: 23, color: const Color(0xFFB3261E))),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeriesCover extends StatelessWidget {
  final String url;
  const _SeriesCover(this.url);

  @override
  Widget build(BuildContext context) {
    final blank = ColoredBox(
      color: context.scheme.s2,
      child: Center(
          child: Icon(Icons.menu_book_rounded,
              size: 24, color: context.scheme.t4)),
    );
    if (Uri.tryParse(url)?.path.isEmpty ?? true) return blank;
    return CachedNetworkImage(
      imageUrl: url,
      httpHeaders: imageHeadersOf(context, url),
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      placeholder: (_, _) => ColoredBox(color: context.scheme.s2),
      errorWidget: (_, _, _) => blank,
    );
  }
}

// -- All time -----------------------------------------------------------------

class _AllTime extends ConsumerWidget {
  final StatsSummary summary;
  const _AllTime(this.summary);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider), on = Scheme.onAccent(fill);
    final all = summary.allTime;
    Widget cell(String big, String small) => Expanded(
          child: MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(big,
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.4),
                        style:
                            lookDisplayStyle(big, fontSize: 40, color: on)),
                  ),
                  Text(small,
                      style: TextStyle(
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: on)),
                ],
              ),
            ),
          ),
        );
    String s(int n, String one, String many) => n == 1 ? one : many;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
          color: fill, border: Border.all(color: context.scheme.ink, width: 3)),
      child: Column(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          cell(_grouped(all.pagesRead), s(all.pagesRead, 'page', 'pages')),
          const SizedBox(width: 12),
          cell(_grouped(all.issuesFinished),
              s(all.issuesFinished, 'issue finished', 'issues finished')),
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          cell(formatReadFor(all.timeReadS), 'reading'),
          const SizedBox(width: 12),
          cell(_grouped(all.seriesCompleted), 'series finished'),
        ]),
        if (summary.streak.longest > 0)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            cell(
                '${summary.streak.longest} '
                    '${s(summary.streak.longest, 'day', 'days')}',
                'longest streak'),
            const SizedBox(width: 12),
            cell(formatReadFor(summary.avgSessionS), 'at a time'),
          ]),
      ]),
    );
  }
}

/// The five series read most, the covers smaller as the pages get fewer.
class _MostRead extends ConsumerWidget {
  final List<SeriesPages> series;
  final ValueChanged<String> onOpen;
  const _MostRead(this.series, {required this.onOpen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = ref.watch(activeSourceProvider.select((s) => s.baseUrl));
    final top = series.take(5).toList();
    return LayoutBuilder(builder: (context, box) {
      const gap = 9.0;
      // Each cover is 9/10 as wide as the one before, all of them in the row.
      var share = 0.0;
      for (var i = 0; i < top.length; i++) {
        share += math.pow(.88, i);
      }
      final first = math.min(
          120.0, (box.maxWidth - gap * (top.length - 1)) / math.max(share, 3));
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, s) in top.indexed) ...[
            if (i > 0) const SizedBox(width: gap),
            Semantics(
              container: true,
              button: true,
              label: '${s.name}, ${s.pages} pages',
              excludeSemantics: true,
              onTap: () => onOpen(s.seriesId),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onOpen(s.seriesId),
                child: SizedBox(
                  width: first * math.pow(.88, i),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AspectRatio(
                        aspectRatio: 1 / 1.54,
                        child: InkFrame(
                            child: SizedBox.expand(
                                child: _SeriesCover('$base${s.coverUrl}'))),
                      ),
                      const SizedBox(height: 4),
                      Text(_grouped(s.pages),
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                          textScaler: MediaQuery.textScalerOf(context)
                              .clamp(maxScaleFactor: 1.5),
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: context.scheme.tx)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    });
  }
}

class _Bars extends ConsumerWidget {
  final List<NameCount> items;
  final String none;
  const _Bars(this.items, {required this.none});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    if (items.isEmpty) {
      return Text(none, style: TextStyle(fontSize: 16, color: s.t2));
    }
    final fill = ref.watch(highlightProvider);
    final most = items.map((i) => i.count).reduce(math.max);
    return Column(
      children: [
        for (final (i, item) in items.indexed)
          MergeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 38),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: s.ink, width: 2),
                  right: BorderSide(color: s.ink, width: 2),
                  bottom: BorderSide(color: s.ink, width: 2),
                  top: i == 0
                      ? BorderSide(color: s.ink, width: 2)
                      : BorderSide.none,
                ),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.passthrough,
                        children: [
                          Positioned.fill(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor:
                                  most == 0 ? 0 : (item.count / most).clamp(0, 1),
                              child: ColoredBox(color: fill),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _OnBar(item.name),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 92,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                            '${_grouped(item.count)} '
                            '${item.count == 1 ? 'page' : 'pages'}',
                            style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: s.tx)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A name that starts on its bar and may run past the end of it. In dark mode
/// the bar is light and the page isn't, so it carries its own ground.
class _OnBar extends ConsumerWidget {
  final String name;
  const _OnBar(this.name);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    final dark = context.scheme.dark;
    return Container(
      color: dark ? fill : null,
      padding: dark ? const EdgeInsets.symmetric(horizontal: 3) : null,
      child: Text(name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: 15.5,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: dark ? Scheme.onAccent(fill) : lookInk)),
    );
  }
}

/// Pages by hour of the day.
class _Hours extends ConsumerWidget {
  final List<HourPages> hours;
  const _Hours(this.hours);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final by = List.filled(24, 0);
    for (final h in hours) {
      if (h.hour >= 0 && h.hour < 24) by[h.hour] = h.pages;
    }
    final most = by.reduce(math.max);
    if (most == 0) return const SizedBox.shrink();
    final s = context.scheme;
    final fill = ref.watch(highlightProvider);
    final top = 'Mostly around ${_hourLabel(context, by.indexOf(most))}';
    final small = TextStyle(fontSize: 14, height: 1.3, color: s.t2);
    return Semantics(
      label: 'When you read. $top.',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Heading('When you read'),
          Text(top, style: small.copyWith(fontSize: 15.5)),
          const SizedBox(height: 8),
          Container(
            height: 84,
            decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: s.ink, width: 2))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, n) in by.indexed) ...[
                  if (i > 0) const SizedBox(width: 3),
                  Expanded(
                    child: Container(
                      height: math.max(3, 80 * n / most),
                      decoration: BoxDecoration(
                        color: n == 0 ? null : fill,
                        border: n == 0
                            ? Border(bottom: BorderSide(color: s.hair, width: 2))
                            : Border.all(color: s.ink, width: 1.5),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 3),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.4,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Midnight', style: small),
                Text('Noon', style: small),
                Text('Night', style: small),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// -- History ------------------------------------------------------------------

/// "Moth Season #4", from the mirror when it has the issue.
String sessionName(ReadingSession s, SeriesIssue? issue) {
  final number = issue?.number?.trim() ?? '';
  if (number.isNotEmpty && s.seriesName.isNotEmpty) {
    return '${s.seriesName} #$number';
  }
  if (s.comicName.isNotEmpty) return s.comicName;
  if (issue != null) return issue.displayName;
  return s.seriesName.isEmpty ? 'A comic no longer in your Library' : s.seriesName;
}

/// The newest days, under the week's page.
class _RecentHistory extends ConsumerWidget {
  final VoidCallback onAll;
  const _RecentHistory({required this.onAll});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(statsHistoryProvider);
    if (state.sessions.isEmpty) return const SizedBox.shrink();
    final newest = state.sessions.take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading('Reading history'),
        _Days(newest, more: state.total > newest.length),
        const SizedBox(height: 14),
        LookPlainButton('See all of it', onTap: onAll),
      ],
    );
  }
}

/// [sessions] under a caption for each day. With [more] to come, the last
/// day's total isn't known, so it isn't given.
class _Days extends ConsumerWidget {
  final List<ReadingSession> sessions;
  final bool more;
  const _Days(this.sessions, {required this.more});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues =
        ref.watch(sessionIssuesProvider(sessionIssuesKey(sessions))).value ??
            const <String, SeriesIssue>{};
    final days = historyDays(sessions, DateTime.now());
    final most = math.max(
        1, sessions.fold(0, (m, s) => math.max(m, s.pagesRead)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, d) in days.indexed)
          _Day(d,
              issues: issues,
              most: most,
              total: i < days.length - 1 || !more
                  ? d.sessions.fold<int>(0, (n, s) => n + s.pagesRead)
                  : null),
      ],
    );
  }
}

class _Day extends ConsumerWidget {
  final HistoryDay day;
  final Map<String, SeriesIssue> issues;
  final int most;
  final int? total;
  const _Day(this.day,
      {required this.issues, required this.most, required this.total});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final fill = ref.watch(highlightProvider);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
          border: Border(left: BorderSide(color: s.ink, width: 3))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 5, 10, 3),
                  decoration: BoxDecoration(
                      color: fill,
                      border: Border.all(color: lookInk, width: 2)),
                  child: Semantics(
                    container: true,
                    header: true,
                    child: Text(day.label,
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.5),
                        style: lookDisplayStyle(day.label,
                            fontSize: 20, color: Scheme.onAccent(fill))),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              if (total != null)
                Text('$total ${total == 1 ? 'page' : 'pages'}',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: s.t2)),
            ],
          ),
          for (final r in day.sessions)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: _SessionRow(r, issue: issues[r.comicId], most: most),
            ),
        ],
      ),
    );
  }
}

class _SessionRow extends ConsumerWidget {
  final ReadingSession session;
  final SeriesIssue? issue;
  final int most;
  const _SessionRow(this.session, {required this.issue, required this.most});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final fill = ref.watch(highlightProvider);
    final url = ref.watch(issueCoverUrlProvider(session.comicId));
    final name = sessionName(session, issue);
    final at = TimeOfDay.fromDateTime(session.startedAt.toLocal())
        .format(context);
    final when = '$at, ${formatReadFor(session.durationS)}';
    final pages =
        '${session.pagesRead} ${session.pagesRead == 1 ? 'page' : 'pages'}';
    final tap = session.seriesId.isEmpty
        ? null
        : () => Navigator.of(context).push(MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/series-detail'),
              builder: (_) => SeriesDetailScreen(seriesId: session.seriesId),
            ));
    return Semantics(
      container: true,
      button: tap != null,
      label: '$name, $when, $pages',
      excludeSemantics: true,
      onTap: tap,
      child: FocusTap(
        onTap: tap ?? () {},
        ring: s.tx,
        radius: 0,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              SizedBox(
                  width: 54,
                  height: 82,
                  child: InkFrame(
                      child: SizedBox.expand(child: _SeriesCover(url)))),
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
                            fontWeight: FontWeight.w700,
                            color: s.tx)),
                    const SizedBox(height: 1),
                    Text(when,
                        style: TextStyle(
                            fontSize: 14.5, height: 1.35, color: s.t2)),
                    const SizedBox(height: 6),
                    Row(children: [
                      Flexible(
                        child: FractionallySizedBox(
                          widthFactor: (session.pagesRead / most)
                              .clamp(.04, 1)
                              .toDouble(),
                          child: Container(
                            height: 12,
                            decoration: BoxDecoration(
                                color: fill,
                                border: Border.all(color: s.ink, width: 2)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text(pages,
                          style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: s.tx)),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything read, by day, under the comic read last.
class LookHistoryScreen extends ConsumerWidget {
  const LookHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(statsHistoryProvider);
    final sessions = state.sessions;
    if (sessions.isEmpty) {
      return Scaffold(
        backgroundColor: context.scheme.bg,
        body: ListView(children: [
          const LookPageHead('Reading history'),
          if (!state.loading)
            LookMessage(
              title: state.error == null
                  ? 'No pages yet'
                  : "Couldn't load your history",
              line: state.error == null
                  ? 'Every comic you open lands here, with when and how long.'
                  : 'Check the connection to your server, then try again.',
              actions: [
                if (state.error != null)
                  LookButton(
                      label: 'Try again',
                      colors: highlightStripe(ref),
                      onTap: () =>
                          ref.read(statsHistoryProvider.notifier).refresh()),
              ],
            ),
        ]),
      );
    }
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: LayoutBuilder(builder: (context, box) {
        final margin = box.maxWidth >= 600 ? 28.0 : 20.0;
        final days = historyDays(sessions, DateTime.now());
        final most = math.max(
            1, sessions.fold(0, (m, s) => math.max(m, s.pagesRead)));
        final issues = ref
                .watch(sessionIssuesProvider(sessionIssuesKey(sessions)))
                .value ??
            const <String, SeriesIssue>{};
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
                child: _LastRead(sessions.first,
                    issue: issues[sessions.first.comicId],
                    width: box.maxWidth)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 20, margin,
                  MediaQuery.paddingOf(context).bottom + 28),
              sliver: SliverList.builder(
                itemCount: days.length + (state.hasMore ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == days.length) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (context.mounted) {
                        ref.read(statsHistoryProvider.notifier).loadMore();
                      }
                    });
                    return const SizedBox(height: 60);
                  }
                  final d = days[i];
                  return Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: _Day(d,
                          issues: issues,
                          most: most,
                          total: i < days.length - 1 || !state.hasMore
                              ? d.sessions
                                  .fold<int>(0, (n, s) => n + s.pagesRead)
                              : null),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// Where the last comic on the device stands, for Keep reading.
final _lastProgressProvider = StreamProvider.autoDispose
    .family<ReadingProgress?, String>((ref, comicId) =>
        ref.watch(mirrorDbProvider).watchComicProgress(comicId));

class _LastRead extends ConsumerWidget {
  final ReadingSession session;
  final SeriesIssue? issue;
  final double width;
  const _LastRead(this.session, {required this.issue, required this.width});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = session.comicId, s = context.scheme;
    final progress = ref.watch(_lastProgressProvider(id)).value;
    final reading = progress != null &&
        progress.currentPage > 0 &&
        progress.currentPage < progress.totalPages;
    final at = session.startedAt.toLocal();
    final day = historyDays([session], DateTime.now()).first.label;
    void open() => reading
        ? ReadScreen.openReader(context, ref, progress)
        : Navigator.of(context).push(MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/series-detail'),
            builder: (_) => SeriesDetailScreen(seriesId: session.seriesId),
          ));
    final canOpen = reading || session.seriesId.isNotEmpty;
    Text line(String text, {bool bold = false}) => Text(text,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 15,
            height: 1.35,
            fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            color: bold ? s.tx : s.t2));
    return CoverStripe(
      comicId: id,
      builder: (context, stripe) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LookCoverHeader(
            width: width,
            stripe: stripe,
            onCover: canOpen ? open : null,
            cover: ExcludeSemantics(
              child: SplashCover(comicId: id, urls: [
                ref.watch(activeSourceProvider).page(id, 0),
                ref.watch(issueCoverUrlProvider(id)),
              ]),
            ),
            leading: LookIconButton(Icons.arrow_back_ios_new_rounded,
                label: 'Back',
                size: 21,
                disc: true,
                onTap: () => Navigator.pop(context)),
            title: 'Reading history',
            words: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(sessionName(session, issue), bold: true),
                line(reading
                    ? 'Page ${progress.currentPage + 1} of '
                        '${progress.totalPages}'
                    : '$day, ${TimeOfDay.fromDateTime(at).format(context)}'),
              ],
            ),
          ),
          if (canOpen)
            Padding(
              padding: EdgeInsets.fromLTRB(
                  width >= 600 ? 28 : 20, 16, width >= 600 ? 28 : 20, 0),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: LookButton(
                      label: reading ? 'Keep reading' : 'Open the series',
                      colors: stripe,
                      onTap: open),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// -- Share --------------------------------------------------------------------

/// The picture to share: the week's page in flat colors. No covers and no
/// names, so it never shows what the person reads.
class LookShareCard extends StatelessWidget {
  final List<ReadingPanel> panels;
  final int streak;
  const LookShareCard({super.key, required this.panels, required this.streak});

  static const _colors = [
    Color(0xFF17443A), Color(0xFFC8401F), Color(0xFFF4EFE2), //
    Color(0xFF2B5C8A), Color(0xFFF0A58F), Color(0xFFE9B44C), Color(0xFF3B2C55),
  ];

  @override
  Widget build(BuildContext context) {
    final pages = panels.fold(0, (n, p) => n + p.pages);
    // Always the same picture, whatever the theme, text size or accent.
    return Theme(
      data: Theme.of(context)
          .copyWith(extensions: const [Scheme.whitePaper]),
      child: MediaQuery.withNoTextScaling(
        child: SizedBox.fromSize(
          size: StatsShareCard.size,
          child: Material(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('My week in comics',
                      style: lookDisplayStyle('My week in comics',
                          fontSize: 30, color: lookInk)),
                  const SizedBox(height: 10),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => _PanelRows(
                        pages: [for (final p in panels) p.pages],
                        height: box.maxHeight,
                        builder: (i, left, right) => _Panel(
                          label: panels[i].label,
                          short: panels[i].short,
                          semantics: '',
                          pages: panels[i].pages,
                          left: left,
                          right: right,
                          big: false,
                          art: ColoredBox(color: _colors[i % _colors.length]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const SpinRackMark(
                          size: 30,
                          accent: Color(0xFFF4F1E8),
                          background: lookInk),
                      const SizedBox(width: 8),
                      const Text('SpinRack',
                          style: TextStyle(
                              fontFamily: 'Sora',
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: lookInk)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                  '${_grouped(pages)} '
                                  '${pages == 1 ? 'page' : 'pages'}',
                                  style: lookDisplayStyle('$pages pages',
                                      fontSize: 25, color: lookInk)),
                            ),
                            if (streak > 1)
                              Text('$streak days in a row',
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF55555A))),
                          ],
                        ),
                      ),
                    ],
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

class _ShareSheet extends ConsumerWidget {
  final List<ReadingPanel> panels;
  final int streak;
  final StatsSummary summary;
  const _ShareSheet(
      {required this.panels, required this.streak, required this.summary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final card = LookShareCard(panels: panels, streak: streak);
    return LookSheet(
      title: 'Share your week',
      subtitle: 'Numbers only. It never shows what you read.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: Semantics(
                image: true,
                label: 'A picture of your week in comics',
                excludeSemantics: true,
                child: FittedBox(child: InkFrame(child: card)),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Builder(
            builder: (button) => LookButton(
              label: 'Share',
              colors: highlightStripe(ref),
              onTap: () => shareStatsCard(
                  button, summary, ref.read(highlightProvider),
                  card: card),
            ),
          ),
        ],
      ),
    );
  }
}

String _grouped(int n) => n
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

String _hourLabel(BuildContext context, int hour) {
  final twelve =
      !MediaQuery.alwaysUse24HourFormatOf(context);
  if (!twelve) return '${hour.toString().padLeft(2, '0')}:00';
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h ${hour < 12 ? 'AM' : 'PM'}';
}
