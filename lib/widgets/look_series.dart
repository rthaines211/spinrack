import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/creator_roles.dart';
import '../config/layout_breakpoint.dart';
import '../config/reading_estimate.dart';
import '../config/scheme.dart';
import '../config/source_urls.dart';
import '../models/creator.dart';
import '../models/download_item.dart';
import '../models/reading_queue.dart';
import '../models/series.dart';
import '../providers/accent_provider.dart';
import '../providers/collection_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/queue_provider.dart';
import '../providers/reading_pace_provider.dart';
import '../providers/source_provider.dart';
import '../services/issue_gaps.dart';
import '../services/mirror/library_view.dart' show splitCreators;
import 'cover_flight_route.dart';
import 'creator_detail_panel.dart' show openCreator;
import 'download_button.dart';
import 'focus_tap.dart';
import 'issue_list_view.dart';
import 'look_controls.dart';
import 'look_library.dart';
import 'look_parts.dart';
import 'metadata_edit_sheet.dart';
import 'missing_issue_slot.dart';
import 'rename_preview_sheet.dart';
import 'riffle_entry.dart';
import 'series_action_sheet.dart';
import 'splash_cover.dart';

/// Look D's series page, full screen or beside the Library: the cover of the
/// issue you're on, one button, then every issue. `SeriesDetailPanel` hands
/// over to it.
class LookSeriesPage extends ConsumerStatefulWidget {
  final SeriesDetail detail;

  /// The issue the button opens; null when nothing here can be opened.
  final SeriesIssue? resume;

  /// Set when the page is a panel: shows Close in place of Back.
  final VoidCallback? onClose;
  final void Function(SeriesIssue issue, {int? page}) onOpen;
  final VoidCallback onDownload;

  const LookSeriesPage({
    super.key,
    required this.detail,
    required this.resume,
    this.onClose,
    required this.onOpen,
    required this.onDownload,
  });

  @override
  ConsumerState<LookSeriesPage> createState() => _LookSeriesPageState();
}

class _LookSeriesPageState extends ConsumerState<LookSeriesPage> {
  /// Covers or a list, kept for every series.
  static const _listPref = 'look_series_list';
  late bool _list = ref.read(sharedPrefsProvider).getBool(_listPref) ?? false;
  bool _unreadFirst = false;

  /// The header has scrolled away: the title moves to a bar at the top.
  bool _past = false;
  double _headerHeight = 0;

  /// When the covers first showed; tiles built just after it riffle.
  DateTime? _riffleFrom;

  /// The gaps on the last build, to spot issues that just arrived.
  Set<int> _lastMissing = const {};

  SeriesDetail get _detail => widget.detail;
  bool get _panel => widget.onClose != null;

  /// All read, so the button starts over.
  bool get _again =>
      _detail.issueCount > 0 && _detail.readCount >= _detail.issueCount;

  static bool _hasNumber(SeriesIssue i) => (i.number ?? '').isNotEmpty;

  /// The issue whose cover the page wears: the one the button opens.
  SeriesIssue? get _faced => _again
      ? _detail.issues.firstOrNull
      : widget.resume ?? _detail.nextUnread ?? _detail.issues.firstOrNull;

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final past = n.metrics.pixels > _headerHeight - _barHeight(context);
    if (past != _past) setState(() => _past = past);
    return false;
  }

  static double _barHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + 56;

  @override
  Widget build(BuildContext context) {
    final faced = _faced;
    return Material(
        color: context.scheme.bg,
        child: LayoutBuilder(
          builder: (context, box) => CoverStripe(
            comicId: faced?.id,
            builder: (context, stripe) => Stack(
              children: [
                NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: CustomScrollView(
                      slivers: _slivers(context, box.maxWidth, stripe)),
                ),
                if (_past) _bar(context),
              ],
            ),
          ),
        ),
    );
  }

  Widget _backOrClose({bool disc = false}) => _panel
      ? LookIconButton(Icons.close_rounded,
          label: 'Close', onTap: widget.onClose)
      : LookIconButton(Icons.arrow_back_ios_new_rounded,
          label: 'Back',
          size: 21,
          disc: disc,
          onTap: () => Navigator.pop(context));

  Widget _more() => LookIconButton(Icons.more_horiz_rounded,
      label: 'More', onTap: () => _openMenu(context));

  Widget _bar(BuildContext context) => Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: Container(
          height: _barHeight(context),
          padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top,
              left: _panel ? 20 : 6,
              right: 8),
          decoration: BoxDecoration(
            color: context.scheme.bg,
            border:
                Border(bottom: BorderSide(color: context.scheme.ink, width: 3)),
          ),
          child: Row(
            children: [
              if (!_panel) ...[_backOrClose(), const SizedBox(width: 4)],
              Expanded(
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: LookHeading(_detail.name, fontSize: 25, maxLines: 1),
                ),
              ),
              _more(),
              if (_panel) _backOrClose(),
            ],
          ),
        ),
      );

  List<Widget> _slivers(
      BuildContext context, double width, StripeColors stripe) {
    final one = _detail.issues.length == 1;
    final splash = one && width < 600;
    final margin = width >= 600 ? 28.0 : 20.0;
    // Lines and buttons stop short of an iPad's full width.
    Widget column(List<Widget> children) => Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children),
            ),
          ),
        );
    return [
      SliverToBoxAdapter(
          child: splash
              ? _splashHeader(context, width, stripe)
              : _header(context, width, stripe)),
      SliverToBoxAdapter(
        child: column([
          SizedBox(height: splash ? 14 : 16),
          _mainButton(context, stripe),
          const SizedBox(height: 4),
          _actions(context),
          if ((_detail.description ?? '').trim().isNotEmpty)
            _Summary(_detail.description!.trim()),
          _Credits(detail: _detail),
          if (one) SizedBox(height: MediaQuery.paddingOf(context).bottom + 28),
        ]),
      ),
      if (!one) ...[
        SliverToBoxAdapter(child: _issuesHeader(context, margin)),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(margin, _list ? 0 : 12, margin,
              MediaQuery.paddingOf(context).bottom + 28),
          sliver: _list ? _rows(context) : _covers(context, width),
        ),
      ],
    ];
  }

  // -- Header ---------------------------------------------------------------

  Widget _cover(BuildContext context) {
    final faced = _faced;
    final source = ref.watch(activeSourceProvider);
    if (faced == null) return ColoredBox(color: context.scheme.s2);
    return ExcludeSemantics(
      child: SplashCover(
        comicId: faced.id,
        urls: [
          // The first page is the sharp one; /cover is a thumbnail.
          source.page(faced.id, 0),
          ref.watch(issueCoverUrlProvider(faced.id)),
        ],
      ),
    );
  }

  /// The clock reads on any cover: the page's own color fades in behind it.
  Widget _clockRoom(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bg = context.scheme.bg;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: top == 0 ? 0 : top + 12,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .6, 1],
              colors: [
                bg.withValues(alpha: .85),
                bg.withValues(alpha: .7),
                bg.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<String> _facts() {
    final pace = ref.watch(readingPaceProvider);
    final known = [
      for (final i in _detail.issues)
        if ((i.totalPages ?? 0) > 0) i.totalPages!,
    ];
    final typical = known.isEmpty
        ? kTypicalIssuePages
        : known.reduce((a, b) => a + b) / known.length;
    var all = 0.0, left = 0.0;
    for (final i in _detail.issues) {
      final pages = (i.totalPages ?? 0) > 0 ? i.totalPages! : typical;
      all += pages;
      if (i.status == 'completed') continue;
      left += math.max(0, pages - (i.currentPage ?? 0));
    }
    String time(double pages) =>
        formatReadingTime(pages.round(), secondsPerPage: pace);
    final n = _detail.issues.length;
    final year = _detail.startYear ?? _detail.year;
    final from = [
      if ((_detail.publisher ?? '').isNotEmpty) _detail.publisher!,
      if (year != null) '$year',
    ].join(', ');
    return [
      if (from.isNotEmpty) from,
      if (n == 1)
        _again
            ? 'Read'
            : known.isEmpty
                ? '1 issue'
                : '${known.first} pages'
      else if (_again)
        'All $n read'
      else if (_detail.readCount == 0)
        '$n issues'
      else
        '${_detail.readCount} of $n read',
      if (n == 1) ...[
        if (!_again && left > 0)
          left < all
              ? formatMinutesLeft(left.round(), secondsPerPage: pace)
              : time(left),
      ] else if (_again && all > 0)
        '${time(all)} in total'
      else if (left > 0)
        '${time(left)} to finish',
    ];
  }

  Widget _factLines(BuildContext context, {int maxLines = 2}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, line) in _facts().indexed)
            Text(line,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 15,
                    height: 1.35,
                    fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                    color: i == 0 ? context.scheme.tx : context.scheme.t2)),
        ],
      );

  /// The cover on the left, the cut leaning over it, the name on the right.
  Widget _header(BuildContext context, double width, StripeColors stripe) {
    const cut = 34.0;
    final wide = width >= 600;
    final top = MediaQuery.paddingOf(context).top;
    final scale =
        MediaQuery.textScalerOf(context).scale(100).clamp(100, 140) / 100;
    final height = top + (wide ? 380 : _panel ? 296 : 330) * scale;
    _headerHeight = height;
    final left = width * (wide ? .4 : .5);
    final words = width - left - cut - (wide ? 28 : 14);
    const buttons = 52.0;
    // What the facts under the name take: two lines for the first, usually.
    final room = height - top - buttons - 4 * 15 * scale * 1.35 - 22;
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: left + cut,
              child: GestureDetector(
                  onTap: _mainAction(), child: _cover(context))),
          Positioned.fill(
            left: left,
            child: CutPanel.beside(
              cut: cut,
              band: 16,
              line: 4,
              color: stripe.fill,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    cut, top + buttons, wide ? 28 : 14, 0),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Builder(
                    builder: (context) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FitHeading(_detail.name,
                            width: words,
                            height: room,
                            sizes: wide
                                ? const [68, 58, 48, 40, 34, 28, 22]
                                : const [42, 37, 32, 28, 24, 20]),
                        const SizedBox(height: 8),
                        // Rarely more than the room left; cut, not striped.
                        Expanded(
                          child: SingleChildScrollView(
                              physics: const NeverScrollableScrollPhysics(),
                              child: _factLines(context)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          _clockRoom(context),
          if (!_panel)
            Positioned(left: 8, top: top + 4, child: _backOrClose(disc: true)),
          Positioned(
            right: 8,
            top: top + 4,
            child: Row(children: [_more(), if (_panel) _backOrClose()]),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 4,
            child: ColoredBox(color: context.scheme.ink),
          ),
        ],
      ),
    );
  }

  /// A comic on its own: its whole cover on top, the cut under it.
  Widget _splashHeader(
      BuildContext context, double width, StripeColors stripe) {
    const cut = 46.0;
    final top = MediaQuery.paddingOf(context).top;
    final cover = top +
        math.min(width * 1.1, MediaQuery.sizeOf(context).height * .48);
    _headerHeight = cover;
    return Stack(
      children: [
        Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: cover,
            child:
                GestureDetector(onTap: _mainAction(), child: _cover(context))),
        Padding(
          padding: EdgeInsets.only(top: cover - cut),
          child: CutPanel.below(
            cut: cut,
            band: 16,
            line: 4,
            color: stripe.fill,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, cut + 8, 20, 0),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FitHeading(_detail.name,
                        width: width - 40,
                        height: 180,
                        sizes: const [44, 37, 32, 28, 24]),
                    const SizedBox(height: 6),
                    Text(_facts().join(', '),
                        style: TextStyle(
                            fontSize: 15.5,
                            height: 1.35,
                            color: context.scheme.t2)),
                  ],
                ),
              ),
            ),
          ),
        ),
        _clockRoom(context),
        if (!_panel)
          Positioned(left: 8, top: top + 4, child: _backOrClose(disc: true)),
        Positioned(
          right: 8,
          top: top + 4,
          child: Row(children: [
            LookIconButton(Icons.more_horiz_rounded,
                label: 'More', disc: true, onTap: () => _openMenu(context)),
            if (_panel) ...[
              const SizedBox(width: 6),
              LookIconButton(Icons.close_rounded,
                  label: 'Close', disc: true, onTap: widget.onClose),
            ],
          ]),
        ),
      ],
    );
  }

  // -- Actions --------------------------------------------------------------

  VoidCallback? _mainAction() {
    final online = ref.watch(connectivityProvider);
    if (_again && online) {
      final first = _detail.issues.first;
      return () => widget.onOpen(first, page: 0);
    }
    final issue = widget.resume;
    return issue == null ? null : () => widget.onOpen(issue);
  }

  Widget _mainButton(BuildContext context, StripeColors stripe) {
    final tap = _mainAction();
    if (tap == null) {
      return LookTag(
          _detail.issues.isEmpty
              ? 'This series has no issues.'
              : 'Offline. No issue of this is on your '
                  '${LayoutBreakpoint.deviceNoun}.',
          icon: Icons.cloud_off_rounded);
    }
    final issue = widget.resume;
    final reading = issue?.status == 'in_progress';
    final String label;
    if (_again || issue == null || issue.status == 'completed') {
      label = 'Read again';
    } else if (_detail.issues.length == 1 || !_hasNumber(issue)) {
      label = reading ? 'Keep reading' : 'Start reading';
    } else {
      final first = _detail.readCount == 0 && !reading;
      label = '${first ? 'Start' : 'Read'} #${issue.number}';
    }
    return LookButton(
        label: label,
        semanticLabel: '$label, ${_detail.name}',
        colors: stripe,
        onTap: tap);
  }

  Widget _actions(BuildContext context) {
    final read = !_again;
    final actions = [
      if (!ref.watch(isLocalSourceProvider) && ref.watch(connectivityProvider))
        _Action(Icons.arrow_downward_rounded, 'Download',
            onTap: widget.onDownload),
      _Action(read ? Icons.check_circle_outline_rounded : Icons.replay_rounded,
          read ? 'Mark read' : 'Mark unread',
          onTap: () => markSeriesWithUndo(context, _detail, read: read)),
    ];
    // Side by side until the text is too large for half the page.
    return MediaQuery.textScalerOf(context).scale(10) > 15
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: actions)
        : Row(children: [for (final a in actions) Expanded(child: a)]);
  }

  void _openMenu(BuildContext context) => showLookSheet<void>(
        context,
        (_) => LookSeriesMenu(
          id: _detail.id,
          name: _detail.name,
          line: _facts().join(', '),
          read: _again,
          unread: _detail.issues.every((i) => i.status == 'unread'),
          onRead: (read) => markSeriesWithUndo(this.context, _detail, read: read),
          edit: !ref.read(isCustomSourceProvider)
              ? null
              : (
                  page: this.context,
                  ref: ref,
                  detail: _detail,
                  onRenamed: widget.onClose,
                ),
        ),
      );

  void _openIssueMenu(SeriesIssue issue) {
    HapticFeedback.mediumImpact();
    showLookSheet<void>(
      context,
      (_) => LookIssueMenu(
          issue: issue,
          seriesId: _detail.id,
          seriesName: _detail.name,
          page: context),
    );
  }

  // -- Issues ---------------------------------------------------------------

  Widget _issuesHeader(BuildContext context, double margin) {
    final onDevice = ref.watch(onDeviceProvider).comicIds;
    final here = _detail.issues.where((i) => onDevice.contains(i.id)).length;
    final n = _detail.issues.length;
    final local = ref.watch(isLocalSourceProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 18, margin - 10, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LookHeading('Issues', fontSize: 24),
                Text(
                    [
                      '$n issues',
                      if (here > 0 && !local)
                        '$here on this ${LayoutBreakpoint.deviceNoun}',
                      if (_unreadFirst) 'unread first',
                    ].join(', '),
                    style: TextStyle(
                        fontSize: 15, height: 1.35, color: context.scheme.t2)),
              ],
            ),
          ),
          LookIconButton(Icons.sort_rounded,
              label: _unreadFirst ? 'Sort by number' : 'Show unread first',
              onTap: () => setState(() => _unreadFirst = !_unreadFirst)),
          LookIconButton(
              _list ? Icons.grid_view_rounded : Icons.view_list_rounded,
              label: _list ? 'Show covers' : 'Show a list',
              onTap: () {
                setState(() {
                  _list = !_list;
                  _riffleFrom = null;
                });
                ref.read(sharedPrefsProvider).setBool(_listPref, _list);
              }),
        ],
      ),
    );
  }

  List<SeriesIssue> get _sorted {
    if (!_unreadFirst) return _detail.issues;
    const order = {'in_progress': 0, 'unread': 1, 'completed': 2};
    return [
      for (final status in [0, 1, 2])
        for (final i in _detail.issues)
          if ((order[i.status] ?? 1) == status) i,
    ];
  }

  /// Offline, an issue that isn't here can't be opened.
  Widget _dimmed(SeriesIssue issue, Widget child) {
    if (ref.watch(connectivityProvider) ||
        ref.watch(onDeviceProvider).comicIds.contains(issue.id)) {
      return child;
    }
    return Opacity(opacity: .4, child: AbsorbPointer(child: child));
  }

  Widget _covers(BuildContext context, double width) {
    final missing =
        _unreadFirst ? const <int>[] : missingIssueNumbers(_detail.issues);
    final entries = withGaps(_sorted, missing);
    // Issues that filled a gap since the last build pop into place.
    final arrived = <String>{
      if (_lastMissing.isNotEmpty)
        for (final i in _detail.issues)
          if (_lastMissing.contains(int.tryParse(i.number?.trim() ?? '') ?? -1))
            i.id,
    };
    _lastMissing = missing.toSet();
    final from = _riffleFrom ??= DateTime.now();
    final riffle =
        DateTime.now().difference(from) < const Duration(milliseconds: 600);
    final t = lookTileScaler(context);
    return SliverGrid(
      gridDelegate: LookGridDelegate(
        minWidth: width >= 700
            ? 112
            : entries.length < 4
                ? 100
                : 78,
        words: _issueWords(t),
        rowGap: 12,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final entry = entries[index], issue = entry.issue;
          return RiffleEntry(
            index: index,
            play: riffle,
            child: issue == null
                ? _MissingTile(entry.missingNumber!)
                : PopIn(
                    play: arrived.contains(issue.id),
                    child: _dimmed(
                      issue,
                      LookIssueTile(
                        issue: issue,
                        onTap: () => widget.onOpen(issue),
                        onLongPress: () => _openIssueMenu(issue),
                      ),
                    ),
                  ),
          );
        },
        childCount: entries.length,
      ),
    );
  }

  Widget _rows(BuildContext context) {
    final issues = _sorted;
    return SliverList.builder(
      itemCount: issues.length,
      itemBuilder: (context, i) => _dimmed(
        issues[i],
        LookIssueRow(
          issue: issues[i],
          seriesId: _detail.id,
          seriesName: _detail.name,
          onTap: () => widget.onOpen(issues[i]),
          onLongPress: () => _openIssueMenu(issues[i]),
        ),
      ),
    );
  }
}

/// A heading as big as its box takes: the largest of [sizes] at which no word
/// is broken and the whole name fits [height]; past the smallest it ends in an
/// ellipsis.
class FitHeading extends StatelessWidget {
  final String text;
  final double width, height;
  final List<double> sizes;

  const FitHeading(this.text,
      {super.key,
      required this.width,
      required this.height,
      required this.sizes});

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
        textDirection: Directionality.of(context), textScaler: scaler);
    double measure(String s, double size, double max) {
      painter
        ..text = TextSpan(text: s, style: lookDisplayStyle(s, fontSize: size))
        ..layout(maxWidth: max);
      return painter.height;
    }

    final words = text.split(RegExp(r'\s+'));
    var size = sizes.last;
    for (final s in sizes) {
      final broken = words.any((w) {
        measure(w, s, double.infinity);
        return painter.width > width;
      });
      if (!broken && measure(text, s, width) <= height) {
        size = s;
        break;
      }
    }
    final line = measure('A', size, double.infinity);
    painter.dispose();
    return LookHeading(text,
        fontSize: size, maxLines: math.max(1, (height / line).floor()));
  }
}

/// A second action under the main button: an icon and a word.
class _Action extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Action(this.icon, this.label, {required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: FocusTap(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          ring: context.scheme.tx,
          radius: 0,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 21, color: context.scheme.tx),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 16,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: context.scheme.tx)),
                ),
              ],
            ),
          ),
        ),
      );
}

/// What the series is about: two lines, and the rest on a tap.
class _Summary extends StatefulWidget {
  final String text;
  const _Summary(this.text);

  @override
  State<_Summary> createState() => _SummaryState();
}

class _SummaryState extends State<_Summary> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final style = TextStyle(fontSize: 16, height: 1.42, color: s.tx);
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(
            text: widget.text, style: DefaultTextStyle.of(context).style.merge(style)),
        maxLines: 2,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final more = painter.didExceedMaxLines;
      painter.dispose();
      final text = Text(widget.text,
          maxLines: _open ? null : 2,
          overflow: _open ? null : TextOverflow.ellipsis,
          style: style);
      if (!more) {
        return Padding(padding: const EdgeInsets.only(top: 8), child: text);
      }
      void toggle() => setState(() => _open = !_open);
      return Semantics(
        button: true,
        onTap: toggle,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: toggle,
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                const SizedBox(height: 4),
                Text(_open ? 'Less' : 'More',
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: s.tx)),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// Who made it: one line with the first two names, so the issues stay near the
/// top, and everyone with what they did (and the genres) on a tap. A name in
/// there opens that person where the source has a Creators page.
class _Credits extends ConsumerStatefulWidget {
  final SeriesDetail detail;
  const _Credits({required this.detail});

  @override
  ConsumerState<_Credits> createState() => _CreditsState();
}

typedef _Person = ({int id, String name, List<String> roles});

class _CreditsState extends ConsumerState<_Credits> {
  bool _open = false;

  List<_Person> _people() {
    final d = widget.detail;
    final creators = d.creators.isNotEmpty
        ? d.creators
        : [
            if ((d.writer ?? '').isNotEmpty)
              Creator(name: d.writer!, role: 'writer'),
            if ((d.penciller ?? '').isNotEmpty)
              Creator(name: d.penciller!, role: 'artist'),
          ];
    final people = <String, _Person>{};
    for (final c in creators) {
      // Older metadata puts several people in one entry.
      final names = splitCreators(c.name);
      for (final name in names.isEmpty ? [c.name] : names) {
        if (name.trim().isEmpty) continue;
        final p = people.putIfAbsent(
            name.toLowerCase(), () => (id: c.id, name: name, roles: []));
        for (final r in c.role.split(',')) {
          final role = r.trim().toLowerCase();
          if (role.isNotEmpty && !p.roles.contains(role)) p.roles.add(role);
        }
      }
    }
    return people.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    final people = _people(), genres = widget.detail.genres;
    if (people.isEmpty && genres.isEmpty) return const SizedBox.shrink();
    final s = context.scheme;
    final linked = ref.watch(libraryFeaturesProvider) &&
        ref.watch(connectivityProvider);
    final names = people.take(2).map((p) => p.name).join(', ');
    final rest = people.length - 2;
    final line = people.isEmpty
        ? genres.join(', ')
        : 'By $names${rest > 0 ? ' and $rest more' : ''}';
    void toggle() => setState(() => _open = !_open);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            onTap: toggle,
            child: FocusTap(
              onTap: toggle,
              ring: s.tx,
              radius: 0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    Expanded(
                      child: _open
                          ? const LookHeading('Made by', fontSize: 21)
                          : Text(line,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 15.5, height: 1.3, color: s.t2)),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                        _open
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 23,
                        color: s.tx),
                  ],
                ),
              ),
            ),
          ),
          if (_open) ...[
            const LookRule(),
            LayoutBuilder(builder: (context, box) {
              final columns =
                  MediaQuery.textScalerOf(context).scale(10) > 14 ? 1 : 2;
              final width = (box.maxWidth - 16 * (columns - 1)) / columns;
              return Wrap(
                spacing: 16,
                children: [
                  for (final p in people)
                    SizedBox(width: width, child: _person(context, p, linked)),
                ],
              );
            }),
            if (genres.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(genres.join(', '),
                    style:
                        TextStyle(fontSize: 15, height: 1.35, color: s.t2)),
              ),
          ],
        ],
      ),
    );
  }

  Widget _person(BuildContext context, _Person p, bool linked) {
    final s = context.scheme;
    final roles = p.roles.join(', ');
    final words = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.only(top: 7, bottom: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 15.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: s.tx)),
            if (roles.isNotEmpty)
              Text(roles[0].toUpperCase() + roles.substring(1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, height: 1.3, color: s.t2)),
          ],
        ),
      ),
    );
    if (!linked || !p.roles.any((r) => roleGroup(r) != null)) return words;
    void open() => openCreator(context, ref, id: p.id, name: p.name);
    return Semantics(
        button: true,
        onTap: open,
        child: FocusTap(onTap: open, ring: s.tx, radius: 0, child: words));
  }
}

/// Room under an issue's cover for its number and its state.
double _issueWords(TextScaler t) =>
    (5 + t.scale(14.5) * 1.2 + 2 + t.scale(12.5) * 1.3 + 6).ceilToDouble();

/// The words under an issue's cover, at one height so covers in a row match.
class _TileWords extends StatelessWidget {
  final List<Widget> children;
  const _TileWords(this.children);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: _issueWords(lookTileScaler(context)),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children),
        ),
      );
}

/// An issue's cover, however big its box.
class _IssueCover extends ConsumerWidget {
  final SeriesIssue issue;
  const _IssueCover(this.issue);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(issueCoverUrlProvider(issue.id));
    return CoverAnchor(
      comicId: issue.id,
      imageUrl: url,
      child: CachedNetworkImage(
        imageUrl: url,
        httpHeaders: imageHeadersOf(context, url),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        placeholder: (_, _) => ColoredBox(color: context.scheme.s2),
        errorWidget: (_, _, _) => ColoredBox(
          color: context.scheme.s2,
          child: Center(
            child: Icon(Icons.menu_book_rounded,
                size: 24, color: context.scheme.t4),
          ),
        ),
      ),
    );
  }
}

/// This issue's download, while there is one.
DownloadItem? _download(WidgetRef ref, String comicId) {
  final sourceId = ref.watch(activeSourceIdProvider);
  return ref.watch(downloadStateProvider.select((s) => s.value?.all
      .where((i) => i.comicId == comicId && i.sourceId == sourceId)
      .firstOrNull));
}

String? _downloadLine(DownloadItem? d) => switch (d?.status) {
      DownloadStatus.queued => 'Waiting',
      DownloadStatus.downloading => 'Downloading',
      DownloadStatus.failed => 'Failed',
      _ => null,
    };

double? _pageProgress(SeriesIssue i) =>
    i.status != 'in_progress' || (i.totalPages ?? 0) <= 0
        ? null
        : ((i.currentPage ?? 0) + 1) / i.totalPages!;

/// One issue as a cover: a tap reads it, a hold opens its menu.
class LookIssueTile extends ConsumerWidget {
  final SeriesIssue issue;
  final VoidCallback onTap, onLongPress;

  const LookIssueTile(
      {super.key,
      required this.issue,
      required this.onTap,
      required this.onLongPress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme, t = lookTileScaler(context);
    final download = _download(ref, issue.id);
    final here = download?.status == DownloadStatus.completed &&
        !ref.watch(isLocalSourceProvider);
    final read = issue.status == 'completed';
    final reading = issue.status == 'in_progress';
    final line = _downloadLine(download) ??
        (read
            ? 'Read'
            : reading
                ? 'Page ${(issue.currentPage ?? 0) + 1}'
                : 'Unread');
    final fill = ref.watch(highlightProvider);
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: [issue.displayName, line, if (here) 'downloaded'].join(', '),
      onTap: onTap,
      onLongPress: onLongPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                width: double.infinity,
                child: LookCover(
                  image: _IssueCover(issue),
                  read: read,
                  downloaded: here,
                  progress: _pageProgress(issue),
                  corner: issue.writebackStatus == 'error'
                      ? WritebackBadge(issue: issue)
                      : null,
                ),
              ),
            ),
            _TileWords([
            Text(issue.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: t,
                style: TextStyle(
                    fontSize: 14.5,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: s.tx)),
            const SizedBox(height: 2),
            Container(
              padding: reading
                  ? const EdgeInsets.symmetric(horizontal: 4, vertical: 1)
                  : null,
              color: reading ? fill : null,
              child: Text(line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: t,
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      fontWeight: reading ? FontWeight.w700 : FontWeight.w400,
                      color: reading ? Scheme.onAccent(fill) : s.t2)),
            ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// A number the series skips.
class _MissingTile extends StatelessWidget {
  final int number;
  const _MissingTile(this.number);

  @override
  Widget build(BuildContext context) {
    final s = context.scheme, t = lookTileScaler(context);
    return Semantics(
      label: 'Issue $number, missing',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SizedBox(
              width: double.infinity,
              child: CustomPaint(painter: DashedFramePainter(color: s.t3)),
            ),
          ),
          _TileWords([
          Text('#$number',
              maxLines: 1,
              textScaler: t,
              style: TextStyle(
                  fontSize: 14.5,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: s.t2)),
          const SizedBox(height: 2),
          Text('Missing',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textScaler: t,
              style: TextStyle(fontSize: 12.5, height: 1.3, color: s.t2)),
          ]),
        ],
      ),
    );
  }
}

/// One issue in the list: its state in words, a box to tick it read, and its
/// download.
class LookIssueRow extends ConsumerWidget {
  final SeriesIssue issue;
  final String seriesId, seriesName;
  final VoidCallback onTap, onLongPress;

  const LookIssueRow(
      {super.key,
      required this.issue,
      required this.seriesId,
      required this.seriesName,
      required this.onTap,
      required this.onLongPress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final read = issue.status == 'completed';
    final reading = issue.status == 'in_progress';
    final total = issue.totalPages ?? 0;
    final page = issue.currentPage ?? 0;
    final left = formatMinutesLeft(total - page - 1,
        secondsPerPage: ref.watch(readingPaceProvider));
    final line = read
        ? 'Read'
        : reading
            ? ['Page ${page + 1}', if (left.isNotEmpty) left].join(', ')
            : ['Unread', if (total > 0) '$total pages'].join(', ');
    final title = [
      issue.displayName,
      if ((issue.title ?? '').isNotEmpty) issue.title!,
    ].join(' ');
    return DecoratedBox(
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: s.hair))),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '$title, $line',
              excludeSemantics: true,
              onTap: onTap,
              onLongPress: onLongPress,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                onLongPress: onLongPress,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 38,
                        height: 58,
                        child: InkFrame(
                          child: read
                              ? Opacity(opacity: .6, child: _IssueCover(issue))
                              : _IssueCover(issue),
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 16.5,
                                    height: 1.25,
                                    fontWeight: FontWeight.w600,
                                    color: s.tx)),
                            Text(line,
                                style: TextStyle(
                                    fontSize: 14.5,
                                    height: 1.35,
                                    fontWeight: reading
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: reading ? s.tx : s.t2)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          WritebackBadge(issue: issue),
          Semantics(
            button: true,
            checked: read,
            label: 'Read',
            onTap: () => toggleIssueRead(context, ref, issue),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => toggleIssueRead(context, ref, issue),
              child: SizedBox.square(
                  dimension: 44, child: Center(child: LookTick(read))),
            ),
          ),
          if (ref.watch(isLocalSourceProvider))
            LookIconButton(Icons.delete_outline_rounded,
                label: 'Delete',
                size: 22,
                onTap: () => confirmDeleteImported(context, ref, issue))
          else
            DownloadButton(
              comicId: issue.id,
              sourceId: ref.watch(activeSourceIdProvider),
              onTap: () => downloadIssue(context, ref, issue,
                  seriesId: seriesId, seriesName: seriesName),
            ),
        ],
      ),
    );
  }
}

/// Marks a whole series and offers Undo, which puts each issue back where it
/// was. Unread also drops bookmarks for good, so that is asked first.
Future<void> markSeriesWithUndo(BuildContext context, SeriesDetail detail,
    {required bool read}) async {
  // Outlives the page this started on.
  final reader = ProviderScope.containerOf(context, listen: false).read;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final n = detail.issues.length;
  if (!read) {
    final db = reader(mirrorDbProvider);
    var bookmarks = 0;
    for (final i in detail.issues) {
      if (i.status != 'unread') {
        bookmarks += (await db.bookmarksFor(i.id)).length;
      }
    }
    if (bookmarks > 0) {
      if (!context.mounted) return;
      final ok = await showLookSheet<bool>(
        context,
        (sheet) => LookSheet(
          title: 'Mark unread?',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  bookmarks == 1
                      ? 'This also removes the bookmark you made in it.'
                      : 'This also removes the $bookmarks bookmarks you made '
                          'in it.',
                  style: TextStyle(
                      fontSize: 16.5, height: 1.35, color: sheet.scheme.tx)),
              const SizedBox(height: 18),
              LookPlainButton('Mark unread and remove them',
                  onTap: () => Navigator.pop(sheet, true)),
              const SizedBox(height: 10),
              LookPlainButton('Cancel', onTap: () => Navigator.pop(sheet)),
            ],
          ),
        ),
      );
      if (ok != true) return;
    }
  }
  unawaited(HapticFeedback.mediumImpact());
  await setSeriesReadState(reader, detail, read: read, awaitServer: false);
  final word = read ? 'read' : 'unread';
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(n == 1 ? 'Marked $word' : 'All $n issues marked $word'),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => restoreSeriesReadState(reader, detail, read: read),
      ),
    ));
}

/// What the server-only rows of [LookSeriesMenu] work on. [page] is the page
/// under the menu: their own sheets open over it once the menu is gone.
typedef LookSeriesEdit = ({
  BuildContext page,
  WidgetRef ref,
  SeriesDetail detail,
  VoidCallback? onRenamed,
});

/// What can be done with a series: from a hold in the Library, and from More
/// on its own page.
class LookSeriesMenu extends ConsumerWidget {
  final String id, name, line;
  final bool read, unread;
  final ValueChanged<bool> onRead;
  final LookSeriesEdit? edit;

  const LookSeriesMenu({
    super.key,
    required this.id,
    required this.name,
    required this.line,
    required this.read,
    required this.unread,
    required this.onRead,
    this.edit,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edit = this.edit;
    final accent = ref.watch(highlightProvider);
    void then(VoidCallback act) {
      Navigator.pop(context);
      act();
    }

    return LookSheet(
      title: name,
      subtitle: line,
      child: Column(
        children: [
          const LookRule(),
          if (!read)
            LookRow('Mark as read',
                icon: Icons.check_rounded,
                onTap: () => then(() => onRead(true))),
          if (!unread)
            LookRow('Mark as unread',
                icon: Icons.replay_rounded,
                onTap: () => then(() => onRead(false))),
          LookRow('Add to a queue',
              icon: Icons.playlist_add_rounded,
              onTap: () => _next(context, (_) => LookQueueSheet(seriesId: id))),
          if (ref.watch(isCustomSourceProvider) &&
              ref.watch(connectivityProvider))
            LookRow('Add to a collection',
                icon: Icons.bookmark_add_outlined,
                onTap: () =>
                    _next(context, (_) => LookCollectionSheet(seriesId: id))),
          if (edit != null) ...[
            LookRow('Edit details',
                icon: Icons.edit_outlined,
                onTap: () => then(() => showMetadataEditSheet(
                    context: edit.page,
                    ref: edit.ref,
                    series: edit.detail,
                    seriesId: id,
                    accent: accent))),
            LookRow('Rename files',
                icon: Icons.drive_file_rename_outline_rounded,
                onTap: () => then(() => showModalBottomSheet<void>(
                      context: edit.page,
                      backgroundColor: edit.page.scheme.s2,
                      isScrollControlled: true,
                      builder: (_) =>
                          RenamePreviewSheet(seriesId: id, accent: accent),
                    ))),
            LookRow('Rename the folder',
                icon: Icons.folder_outlined,
                onTap: () => then(() => showRenameFolderDialog(
                    context: edit.page,
                    ref: edit.ref,
                    seriesId: id,
                    seriesName: name,
                    accent: accent,
                    onRenamed: edit.onRenamed))),
          ],
        ],
      ),
    );
  }

  /// Swaps this menu for another sheet.
  static void _next(BuildContext context, WidgetBuilder builder) {
    final nav = Navigator.of(context);
    nav.pop();
    showLookSheet<void>(nav.context, builder);
  }
}

/// What can be done with one issue, from a hold on it.
class LookIssueMenu extends ConsumerWidget {
  final SeriesIssue issue;
  final String seriesId, seriesName;

  /// The page under the menu.
  final BuildContext page;

  const LookIssueMenu(
      {super.key,
      required this.issue,
      required this.seriesId,
      required this.seriesName,
      required this.page});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = issue.status == 'completed';
    final local = ref.watch(isLocalSourceProvider);
    final download = _download(ref, issue.id);
    final total = issue.totalPages ?? 0;
    final accent = ref.watch(highlightProvider);
    final reader = ProviderScope.containerOf(context, listen: false).read;
    final number = (issue.number ?? '').isNotEmpty;
    void then(VoidCallback act) {
      Navigator.pop(context);
      if (page.mounted) act();
    }

    Future<void> mark(bool read) =>
        setIssueReadState(reader, issue, read: read, awaitServer: false);

    return LookSheet(
      title: number ? '$seriesName #${issue.number}' : issue.displayName,
      subtitle: [
        if ((issue.title ?? '').isNotEmpty) issue.title!,
        if (total > 0) '$total pages',
        if (total > 0)
          formatReadingTime(total,
              secondsPerPage: ref.watch(readingPaceProvider)),
      ].join(', '),
      child: Column(
        children: [
          const LookRule(),
          if (!read)
            LookRow('Mark as read',
                icon: Icons.check_rounded, onTap: () => then(() => mark(true))),
          if (issue.status != 'unread')
            LookRow('Mark as unread',
                icon: Icons.replay_rounded,
                onTap: () => then(() => mark(false))),
          if (local)
            LookRow('Delete from this ${LayoutBreakpoint.deviceNoun}',
                icon: Icons.delete_outline_rounded,
                onTap: () =>
                    then(() => confirmDeleteImported(page, _pageRef(page), issue)))
          else if (download == null ||
              download.status == DownloadStatus.failed)
            LookRow('Download',
                icon: Icons.arrow_downward_rounded,
                onTap: () => then(() => downloadIssue(
                    page, _pageRef(page), issue,
                    seriesId: seriesId, seriesName: seriesName))),
          if (ref.watch(isCustomSourceProvider)) ...[
            LookRow('Edit details',
                icon: Icons.edit_outlined,
                onTap: () => then(() => showMetadataEditSheet(
                    context: page,
                    ref: _pageRef(page),
                    issue: issue,
                    seriesId: seriesId,
                    accent: accent))),
            LookRow('Rename the file',
                icon: Icons.drive_file_rename_outline_rounded,
                onTap: () => then(() => showRenameDialog(
                    context: page,
                    ref: _pageRef(page),
                    issue: issue,
                    seriesId: seriesId,
                    accent: accent))),
          ],
        ],
      ),
    );
  }

  /// The ref of the page's own state: this menu's is gone once it closes.
  static WidgetRef _pageRef(BuildContext page) => page as WidgetRef;
}

/// The queues, ticked where this series is in one, and a way to start another.
class LookQueueSheet extends ConsumerWidget {
  final String seriesId;
  const LookQueueSheet({super.key, required this.seriesId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queues = ref.watch(queuesProvider).value ?? const <ReadingQueue>[];
    final actions = ref.watch(queueActionsProvider);
    return _PickSheet(
      title: 'Add to a queue',
      newLabel: 'New queue',
      options: [
        for (final q in queues)
          (
            name: q.name,
            line: q.seriesIds.length == 1
                ? '1 series'
                : '${q.seriesIds.length} series',
            on: q.seriesIds.contains(seriesId),
            toggle: () => q.seriesIds.contains(seriesId)
                ? actions.removeSeries(q, seriesId)
                : actions.addSeries(q, seriesId),
          ),
      ],
      onNew: (name) async =>
          actions.addSeries(await actions.create(name), seriesId),
    );
  }
}

/// The same for a Gutter server's collections.
class LookCollectionSheet extends ConsumerWidget {
  final String seriesId;
  const LookCollectionSheet({super.key, required this.seriesId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.watch(collectionsProvider.notifier);
    return _PickSheet(
      title: 'Add to a collection',
      newLabel: 'New collection',
      options: [
        for (final c in ref.watch(collectionsProvider).value ?? const [])
          (
            name: c.name,
            line: c.seriesIds.length == 1
                ? '1 series'
                : '${c.seriesIds.length} series',
            on: c.seriesIds.contains(seriesId),
            toggle: () => c.seriesIds.contains(seriesId)
                ? notifier.removeSeries(c.id, seriesId)
                : notifier.addSeries(c.id, seriesId),
          ),
      ],
      onNew: (name) async {
        final before = {
          for (final c in ref.read(collectionsProvider).value ?? const []) c.id,
        };
        await notifier.create(name: name);
        final now = await ref.read(collectionsProvider.future);
        for (final c in now) {
          if (!before.contains(c.id)) await notifier.addSeries(c.id, seriesId);
        }
      },
    );
  }
}

typedef _PickOption = ({
  String name,
  String line,
  bool on,
  Future<void> Function() toggle,
});

class _PickSheet extends StatefulWidget {
  final String title, newLabel;
  final List<_PickOption> options;
  final Future<void> Function(String name) onNew;

  const _PickSheet(
      {required this.title,
      required this.newLabel,
      required this.options,
      required this.onNew});

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  final _name = TextEditingController();
  late bool _naming = widget.options.isEmpty;
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _try(Future<void> Function() act) async {
    setState(() => _problem = null);
    try {
      await act();
    } catch (_) {
      if (mounted) {
        setState(() => _problem = "That didn't save. Check the connection to "
            'your server, then try again.');
      }
    }
  }

  void _create() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    _name.clear();
    setState(() => _naming = false);
    _try(() => widget.onNew(name));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    return LookSheet(
      title: widget.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LookRule(),
          for (final o in widget.options)
            LookRow(o.name,
                subtitle: o.line,
                leading: LookTick(o.on),
                selected: o.on,
                onTap: () => _try(o.toggle)),
          if (!_naming)
            LookRow(widget.newLabel,
                icon: Icons.add_rounded,
                onTap: () => setState(() => _naming = true))
          else ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration:
                  BoxDecoration(border: Border.all(color: s.ink, width: 2)),
              child: TextField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                cursorColor: s.tx,
                style: TextStyle(fontSize: 17, color: s.tx),
                decoration: InputDecoration(
                    hintText: widget.newLabel,
                    hintStyle: TextStyle(fontSize: 17, color: s.t2),
                    border: InputBorder.none),
                onSubmitted: (_) => _create(),
              ),
            ),
            const SizedBox(height: 10),
            LookPlainButton('Create and add', onTap: _create),
          ],
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_problem!,
                  style: TextStyle(fontSize: 15, height: 1.35, color: s.tx)),
            ),
        ],
      ),
    );
  }
}
