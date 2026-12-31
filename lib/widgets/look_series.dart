import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/creator_roles.dart';
import '../config/layout_breakpoint.dart';
import '../config/reading_estimate.dart';
import '../config/scheme.dart';
import '../config/source_urls.dart';
import '../config/string_utils.dart';
import '../models/download_item.dart';
import '../models/collection.dart';
import '../models/reading_queue.dart';
import '../models/series.dart';
import '../providers/accent_provider.dart';
import '../providers/collection_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/queue_provider.dart';
import '../providers/reading_pace_provider.dart';
import '../providers/source_provider.dart';
import '../services/issue_gaps.dart';
import '../services/series_people.dart';
import '../services/mirror/library_view.dart' show splitCreators;
import 'annual_sheets.dart';
import 'cover_flight_route.dart';
import 'creator_detail_panel.dart' show openCreator;
import 'download_button.dart';
import 'focus_tap.dart';
import 'issue_list_view.dart';
import 'look_controls.dart';
import 'look_cover_header.dart';
import 'look_library.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_shelf.dart';
import 'metadata_edit_sheet.dart';
import 'missing_issue_slot.dart';
import 'pro_sheet.dart' show ProTag;
import 'rename_preview_sheet.dart';
import 'riffle_entry.dart';
import 'series_action_sheet.dart';
import 'series_lock.dart';
import 'splash_cover.dart';
import '../models/reading_list.dart';
import '../providers/private_reading_provider.dart';
import '../providers/reading_list_provider.dart';
import 'look_reading_lists.dart' show comicCount;

/// Look D's series page, full screen or beside the Library: the cover of the
/// issue you're on, one button, then every issue. `SeriesDetailPanel` hands
/// over to it.
class LookSeriesPage extends ConsumerStatefulWidget {
  final SeriesDetail detail;

  /// [detail] is only what the Library knows: its issues come in a moment.
  final bool loading;

  /// The issue the button opens; null when nothing here can be opened.
  final SeriesIssue? resume;

  /// Set when the page is a panel: shows Close in place of Back.
  final VoidCallback? onClose;
  final void Function(SeriesIssue issue, {int? page}) onOpen;

  /// Opens an issue in private reading. Null where there is none.
  final void Function(SeriesIssue issue)? onOpenPrivately;
  final VoidCallback onDownload;

  const LookSeriesPage({
    super.key,
    required this.detail,
    this.loading = false,
    required this.resume,
    this.onClose,
    required this.onOpen,
    this.onOpenPrivately,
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

  /// The Annuals tab is picked.
  bool _annualsTab = false;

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
            loading: widget.loading,
            builder: (context, stripe) => Stack(
              children: [
                NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: CustomScrollView(
                      slivers: _slivers(context, box.maxWidth, stripe)),
                ),
                if (_past)
                  Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: LookEnter(
                          time: lookQuick,
                          from: const Offset(0, -10),
                          child: _bar(context))),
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

  Widget _bar(BuildContext context) => Container(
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
      );

  List<Widget> _slivers(
      BuildContext context, double width, StripeColors stripe) {
    final one =
        (widget.loading ? _detail.issueCount : _detail.issues.length) == 1;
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
          if (widget.loading)
            Container(
                height: 58,
                decoration: BoxDecoration(
                    border: Border.all(color: context.scheme.ink, width: 3)))
          else
            _mainButton(context, stripe),
          const SizedBox(height: 4),
          if (!widget.loading) _actions(context),
          AnnualSuggestion(_detail,
              padding: const EdgeInsets.only(top: 6, bottom: 8),
              onMoved: _leave),
          if (_about case final about?) LookSummary(about),
          LookSeriesFacts(detail: _detail, loading: widget.loading),
          if (one) SizedBox(height: MediaQuery.paddingOf(context).bottom + 28),
        ]),
      ),
      if (!one && !widget.loading) ...[
        SliverToBoxAdapter(child: _issuesHeader(context, margin)),
        SliverPadding(
          // Each tab's tiles are its own, so they riffle and pop by themselves.
          key: ValueKey(_onAnnuals),
          padding: EdgeInsets.fromLTRB(margin, _list ? 0 : 12, margin,
              MediaQuery.paddingOf(context).bottom + 28),
          sliver: _list
              ? _rows(context, _shown)
              : _covers(context, width, _shown),
        ),
      ],
    ];
  }

  // -- Header ---------------------------------------------------------------

  /// [landing] is how the page's cut crosses the cover, for the one flying in
  /// from the Library.
  Widget _cover(BuildContext context,
      {required ({Axis axis, double cut, double overlap}) landing}) {
    final cover = _picture(context);
    // Beside the Library there is no page to fly to.
    return _panel
        ? cover
        : LookSeriesHero(
            seriesId: _detail.id, landing: landing, child: cover);
  }

  Widget _picture(BuildContext context) {
    final faced = _faced;
    final source = ref.watch(activeSourceProvider);
    if (faced == null) {
      return LookSeriesPicture.of(_detail.id, _detail.coverUrl);
    }
    return ExcludeSemantics(
      child: SplashCover(
        comicId: faced.id,
        // The series' own cover is here already: no gray page meanwhile.
        meanwhile: _panel ? null : LookSeriesPicture.of(_detail.id, _detail.coverUrl),
        urls: [
          // The first page is the sharp one; /cover is a thumbnail.
          source.page(faced.id, 0),
          ref.watch(issueCoverUrlProvider(faced.id)),
        ],
      ),
    );
  }

  /// What it is about; a comic on its own may say so itself.
  String? get _about => [
        _detail.description,
        if (_detail.issues.length == 1) _detail.issues.first.summary,
      ].map((t) => (t ?? '').trim()).where((t) => t.isNotEmpty).firstOrNull;

  List<String> _facts() {
    final pace = ref.watch(readingPaceProvider);
    final known = [
      for (final i in _detail.counted)
        if ((i.totalPages ?? 0) > 0) i.totalPages!,
    ];
    final typical = known.isEmpty
        ? kTypicalIssuePages
        : known.reduce((a, b) => a + b) / known.length;
    var all = 0.0, left = 0.0;
    for (final i in _detail.counted) {
      final pages = (i.totalPages ?? 0) > 0 ? i.totalPages! : typical;
      all += pages;
      if (i.status == 'completed') continue;
      left += math.max(0, pages - (i.currentPage ?? 0));
    }
    String time(double pages) =>
        formatReadingTime(pages.round(), secondsPerPage: pace);
    final n = _detail.counted.length;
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

  Widget _header(BuildContext context, double width, StripeColors stripe) {
    _headerHeight = LookCoverHeader.heightFor(context, width, panel: _panel);
    return LookCoverHeader(
      width: width,
      panel: _panel,
      cover: _cover(context, landing: LookCoverHeader.landing),
      stripe: stripe,
      onCover: _mainAction(),
      leading: _panel ? null : _backOrClose(disc: true),
      trailing: Row(children: [_more(), if (_panel) _backOrClose()]),
      title: _detail.name,
      words: _factLines(context),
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
                GestureDetector(
                    onTap: _mainAction(),
                    // The button under it does the same, and has words.
                    excludeFromSemantics: true,
                    child: _cover(context,
                        landing: (axis: Axis.vertical, cut: cut, overlap: 24)))),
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
        const LookClockRoom(),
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
    final label = resumeLabel(_detail, widget.resume);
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
        LookAction(Icons.arrow_downward_rounded, 'Download',
            onTap: widget.onDownload),
      LookAction(read ? Icons.check_circle_outline_rounded : Icons.replay_rounded,
          read ? 'Mark read' : 'Mark unread',
          onTap: () => markSeriesWithUndo(context, _detail, read: read)),
    ];
    // Side by side until the text is too large for half the page.
    return MediaQuery.textScalerOf(context).scale(10) > 15
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: actions)
        : Row(children: [for (final a in actions) Expanded(child: a)]);
  }

  /// Leaves the page of a series that isn't one any more.
  void _leave() =>
      widget.onClose != null ? widget.onClose!() : Navigator.maybePop(context);

  void _openMenu(BuildContext context) => showLookSheet<void>(
        context,
        (_) => LookSeriesMenu(
          id: _detail.id,
          name: _detail.name,
          line: _facts().join(', '),
          read: _again,
          unread: _detail.issues.every((i) => i.status == 'unread'),
          onRead: (read) => markSeriesWithUndo(this.context, _detail, read: read),
          page: this.context,
          pageRef: ref,
          onMove: !_detail.isAnnual || !ref.read(connectivityProvider)
              ? null
              : () => chooseAnnualParent(this.context, _detail,
                  onMoved: _leave),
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

  /// A finished issue reopens at the start: its saved page is past the last.
  void _open(SeriesIssue issue) =>
      widget.onOpen(issue, page: issue.status == 'completed' ? 0 : null);

  void _openIssueMenu(SeriesIssue issue) {
    HapticFeedback.mediumImpact();
    showLookSheet<void>(
      context,
      (_) => LookIssueMenu(
          issue: issue,
          seriesId: _detail.id,
          seriesName: _detail.name,
          onPrivate: widget.onOpenPrivately == null
              ? null
              : () => widget.onOpenPrivately!(issue),
          detail: _detail,
          page: context),
    );
  }

  // -- Issues ---------------------------------------------------------------

  /// Issues and Annuals, one at a time: annuals under a long run of issues
  /// were a long way down.
  bool get _tabbed => _detail.annuals.isNotEmpty && _detail.regular.isNotEmpty;

  bool get _onAnnuals =>
      _detail.annuals.isNotEmpty && (_annualsTab || _detail.regular.isEmpty);

  Widget _issuesHeader(BuildContext context, double margin) {
    final onDevice = ref.watch(onDeviceProvider).comicIds;
    final annuals = _onAnnuals;
    final issues = _shown;
    final read = issues.where((i) => i.status == 'completed').length;
    final here = issues.where((i) => onDevice.contains(i.id)).length;
    final n = issues.length;
    final local = ref.watch(isLocalSourceProvider);
    final header = Padding(
      padding: EdgeInsets.fromLTRB(margin, _tabbed ? 0 : 18, margin - 10, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!_tabbed)
                  LookHeading(annuals ? 'Annuals' : 'Issues', fontSize: 24),
                Text(
                    [
                      if (annuals) ...[
                        n == 1 ? '1 annual' : '$n annuals',
                        if (read > 0) read == n ? 'read' : '$read read',
                        if (!_detail.countAnnuals) 'not counted',
                      ] else
                        n == 1 ? '1 issue' : '$n issues',
                      if (here > 0 && !local)
                        '$here on this ${LayoutBreakpoint.deviceNoun}',
                      if (_unreadFirst) 'unread first',
                    ].join(', '),
                    style: TextStyle(
                        fontSize: 15, height: 1.35, color: context.scheme.t2)),
              ],
            ),
          ),
          if (annuals &&
              _detail.annualSeries.isNotEmpty &&
              ref.watch(isCustomSourceProvider) &&
              ref.watch(connectivityProvider))
            LookIconButton(Icons.more_horiz_rounded,
                label: 'Change annuals',
                onTap: () => showAnnualSeries(this.context, _detail)),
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
    if (!_tabbed) return header;
    // The tabs have a row to themselves, so they stay put when a tab brings
    // a button of its own.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(margin, 18, margin, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: LookSegments<bool>(
              options: const [(false, 'Issues'), (true, 'Annuals')],
              value: annuals,
              onChanged: (v) => setState(() {
                if (v != _annualsTab) _riffleFrom = null;
                _annualsTab = v;
              }),
            ),
          ),
        ),
        header,
      ],
    );
  }

  /// What the open tab lists.
  List<SeriesIssue> get _shown {
    final issues = _onAnnuals ? _detail.annuals : _detail.regular;
    if (!_unreadFirst) return issues;
    const order = {'in_progress': 0, 'unread': 1, 'completed': 2};
    return [
      for (final status in [0, 1, 2])
        for (final i in issues)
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

  Widget _covers(
      BuildContext context, double width, List<SeriesIssue> issues) {
    final annuals = issues.firstOrNull?.annual ?? false;
    final missing = _unreadFirst || annuals
        ? const <int>[]
        : missingIssueNumbers(_detail.issues);
    final entries = withGaps(issues, missing);
    // Issues that filled a gap since the last build pop into place.
    final arrived = <String>{
      if (_lastMissing.isNotEmpty)
        for (final i in issues)
          if (!i.annual && _lastMissing.contains(int.tryParse(i.number?.trim() ?? '') ?? -1))
            i.id,
    };
    if (!annuals) _lastMissing = missing.toSet();
    final from = _riffleFrom ??= DateTime.now();
    final riffle =
        DateTime.now().difference(from) < const Duration(milliseconds: 600);
    final t = lookTileScaler(context);
    final titled = _detail.issues.any((i) => lookIssueTitle(i) != null);
    return SliverGrid(
      gridDelegate: LookGridDelegate(
        minWidth: annuals
            // "2024 Annual" needs more room than "#4".
            ? math.max(width >= 700 ? 112 : 0, t.scale(94))
            : width >= 700
            ? 112
            : math.max(entries.length, _detail.regular.length) < 4
                ? 100
                : 78,
        words: lookIssueWords(t, titled),
        rowGap: 12,
      ),
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final entry = entries[index], issue = entry.issue;
          return RiffleEntry(
            index: index,
            play: riffle,
            child: issue == null
                ? _MissingTile(entry.missingNumber!, titled: titled)
                : PopIn(
                    play: arrived.contains(issue.id),
                    child: _dimmed(
                      issue,
                      LookIssueTile(
                        issue: issue,
                        titled: titled,
                        onTap: () => _open(issue),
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

  Widget _rows(BuildContext context, List<SeriesIssue> issues) {
    return SliverList.builder(
      itemCount: issues.length,
      itemBuilder: (context, i) => _dimmed(
        issues[i],
        LookIssueRow(
          issue: issues[i],
          seriesId: _detail.id,
          seriesName: _detail.name,
          onTap: () => _open(issues[i]),
          onLongPress: () => _openIssueMenu(issues[i]),
        ),
      ),
    );
  }
}

/// A second action under the main button: an icon and a word.
class LookAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const LookAction(this.icon, this.label, {super.key, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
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
class LookSummary extends StatefulWidget {
  final String text;
  const LookSummary(this.text, {super.key});

  @override
  State<LookSummary> createState() => _LookSummaryState();
}

class _LookSummaryState extends State<LookSummary> {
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
        container: true,
        button: true,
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

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Sep 2011" for "2011-09-01", "2011" for a year alone, null for neither.
String? lookCoverDate(String? date) {
  final m = RegExp(r'^(\d{4})(?:-(\d{2}))?').firstMatch(date ?? '');
  if (m == null || int.parse(m[1]!) < 1800) return null;
  final month = int.tryParse(m[2] ?? '') ?? 0;
  if (month < 1 || month > 12) return m[1];
  return '${_months[month - 1]} ${m[1]}';
}

/// An issue's own title, when it says more than its number or file name.
String? lookIssueTitle(SeriesIssue i) {
  final title = (i.title ?? '').trim();
  if (title.isEmpty ||
      title == i.displayName ||
      title == stripComicExtension(i.name) ||
      RegExp(r'^(issue|chapter|volume|vol\.?|no\.?)?\s*#?\s*\d+$',
              caseSensitive: false)
          .hasMatch(title)) {
    return null;
  }
  return title;
}

/// A label and what it says, side by side; one over the other once the text
/// is large. A name in [who] with a tap opens that person.
class LookFact extends StatefulWidget {
  final String label;
  final List<(String, VoidCallback?)> who;
  LookFact(this.label, String words, {super.key}) : who = [(words, null)];
  const LookFact.people(this.label, this.who, {super.key});

  @override
  State<LookFact> createState() => _LookFactState();
}

class _LookFactState extends State<LookFact> {
  final _taps = <TapGestureRecognizer>[];

  void _drop() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _drop();
    final s = context.scheme;
    final linked = widget.who.any((w) => w.$2 != null);
    // Room for a finger between lines of names that open.
    final height = linked ? 1.75 : 1.35;
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;
    TapGestureRecognizer? tap(VoidCallback? open) {
      if (open == null) return null;
      final t = TapGestureRecognizer()..onTap = open;
      _taps.add(t);
      return t;
    }

    final name = Text(widget.label,
        style: TextStyle(fontSize: 15, height: height, color: s.t2));
    final value = Text.rich(
      TextSpan(children: [
        for (final (i, (words, open)) in widget.who.indexed) ...[
          if (i > 0) const TextSpan(text: ', '),
          TextSpan(
              text: words,
              recognizer: tap(open),
              style: open == null
                  ? null
                  : TextStyle(
                      decoration: TextDecoration.underline,
                      decorationColor: s.t3)),
        ],
      ]),
      style: TextStyle(
          fontSize: 15,
          height: height,
          fontWeight: FontWeight.w600,
          color: s.tx),
    );
    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: linked ? 0 : 3),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, value])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(98),
                    child: name),
                Expanded(child: value),
              ],
            ),
    );
    // Names that open are each their own to VoiceOver.
    return linked ? row : MergeSemantics(child: row);
  }
}

/// What the metadata says about a series, in the open: everyone who made it by
/// what they did, when it came out, and its genres. A line with nothing to say
/// is left out. A name opens that person where the source has a Creators page.
class LookSeriesFacts extends ConsumerWidget {
  final SeriesDetail detail;

  /// The issues aren't in yet: leaves out what comes from them.
  final bool loading;
  const LookSeriesFacts(
      {super.key, required this.detail, this.loading = false});

  /// When its issues came out, from their cover dates.
  String? _published() {
    final dates = [
      for (final i in detail.issues)
        if (lookCoverDate(i.coverDate) != null) i.coverDate!,
    ]..sort();
    if (dates.isEmpty) return null;
    final first = lookCoverDate(dates.first)!, last = lookCoverDate(dates.last)!;
    return first == last ? first : '$first to $last';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = detail;
    final credits = creditLines(seriesPeople(d.creators, d.writer, d.penciller));
    final linked = ref.watch(libraryFeaturesProvider) &&
        ref.watch(connectivityProvider);
    final one = d.issues.length == 1 ? d.issues.first : null;
    final title = one == null ? null : lookIssueTitle(one);
    final lines = [
      if (title != null && title != d.name) LookFact('Title', title),
      for (final MapEntry(key: label, value: who) in credits.entries)
        LookFact.people(label, [
          for (final p in who)
            (
              p.name,
              linked && p.roles.any((r) => roleGroup(r) != null)
                  ? () => openCreator(context, ref, id: p.id, name: p.name)
                  : null
            ),
        ]),
      if (!loading)
        if (_published() case final dates?) LookFact('Published', dates),
      if (one != null)
        if (lookFormat(one) case final format?) LookFact('Format', format),
      if (d.genres.isNotEmpty) LookFact('Genres', d.genres.join(', ')),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: lines),
    );
  }
}

/// "Single Issue", "Annual"; what the file says when it is none we know.
String? lookFormat(SeriesIssue i) {
  final format = (i.format ?? '').trim();
  return format.isEmpty ? null : kFormatLabels[format.toLowerCase()] ?? format;
}

/// "By Ines Calder, art by Tomas Reyk", or as much of it as is known.
String? _issueMakers(SeriesIssue i) {
  final by = splitCreators(i.writer).join(', ');
  final art = splitCreators(i.penciller).join(', ');
  if (by.isEmpty && art.isEmpty) return null;
  if (by == art) return 'By $by, story and art';
  return [
    if (by.isNotEmpty) 'By $by',
    if (art.isNotEmpty) '${by.isEmpty ? 'Art' : 'art'} by $art',
  ].join(', ');
}

/// Room under an issue's cover for its number and its state.
double lookIssueWords(TextScaler t, bool titled) => (5 +
        t.scale(14.5) * 1.2 +
        2 +
        t.scale(12.5) * 1.3 * (titled ? 2 : 1) +
        6)
    .ceilToDouble();

/// The words under an issue's cover, at one height so covers in a row match.
class _TileWords extends StatelessWidget {
  final List<Widget> children;

  /// Some issue in this grid has a title.
  final bool titled;
  const _TileWords(this.children, {required this.titled});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: lookIssueWords(lookTileScaler(context), titled),
        child: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children),
        ),
      );
}

/// An issue's cover, however big its box.
class LookIssueCover extends ConsumerWidget {
  final SeriesIssue issue;
  const LookIssueCover(this.issue, {super.key});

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

  /// With room for a title, so tiles in a row match.
  final bool titled;
  final VoidCallback onTap, onLongPress;

  const LookIssueTile(
      {super.key,
      required this.issue,
      this.titled = false,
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
    final title = lookIssueTitle(issue);
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: [issue.displayName, ?title, line, if (here) 'downloaded']
          .join(', '),
      onTap: onTap,
      onLongPress: onLongPress,
      child: LookPress(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                width: double.infinity,
                child: LookCover(
                  image: LookIssueCover(issue),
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
            if (title != null)
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: t,
                  style:
                      TextStyle(fontSize: 12.5, height: 1.3, color: s.tx)),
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
            ], titled: titled),
          ],
        ),
      ),
    );
  }
}

/// A number the series skips.
class _MissingTile extends StatelessWidget {
  final int number;
  final bool titled;
  const _MissingTile(this.number, {required this.titled});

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
          ], titled: titled),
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
    final about = [
      [?lookCoverDate(issue.coverDate), ?lookFormat(issue)].join(', '),
      ?_issueMakers(issue),
    ].where((l) => l.isNotEmpty);
    final title = [issue.displayName, ?lookIssueTitle(issue)].join(' ');
    return DecoratedBox(
      decoration:
          BoxDecoration(border: Border(bottom: BorderSide(color: s.hair))),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              label: [title, line, ...about].join(', '),
              excludeSemantics: true,
              onTap: onTap,
              onLongPress: onLongPress,
              child: LookPress(
                scale: .985,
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
                          child: AnimatedOpacity(
                              duration: lookTime(context, lookMove),
                              opacity: read ? .6 : 1,
                              child: LookIssueCover(issue)),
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
                            for (final words in about)
                              Text(words,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      height: 1.35,
                                      color: s.t2)),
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
            container: true,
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

/// What the button that opens [issue] says: "Start #1", "Read #4", "Read
/// again", or "Keep reading" when there is no number to give.
String resumeLabel(SeriesDetail detail, SeriesIssue? issue) {
  final again =
      detail.issueCount > 0 && detail.readCount >= detail.issueCount;
  final reading = issue?.status == 'in_progress';
  if (again || issue == null || issue.status == 'completed') {
    return 'Read again';
  }
  if (detail.issues.length == 1 || !issue.isNumbered) {
    return reading ? 'Keep reading' : 'Start reading';
  }
  final first = detail.readCount == 0 && !reading;
  return '${first ? 'Start' : 'Read'} ${issue.displayName}';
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
      final ok = await confirmLook(
        context,
        title: 'Mark unread?',
        body: bookmarks == 1
            ? 'This also removes the bookmark you made in it.'
            : 'This also removes the $bookmarks bookmarks you made in it.',
        action: 'Mark unread and remove them',
      );
      if (!ok) return;
      await db.removeBookmarksIn([
        for (final i in detail.issues)
          if (i.status != 'unread') i.id,
      ]);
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

  /// Set for annuals shown by themselves: puts them in another series.
  final VoidCallback? onMove;
  final LookSeriesEdit? edit;

  /// The page under the menu.
  final BuildContext page;
  final WidgetRef pageRef;

  const LookSeriesMenu({
    super.key,
    required this.id,
    required this.name,
    required this.line,
    required this.read,
    required this.unread,
    required this.onRead,
    this.onMove,
    this.edit,
    required this.page,
    required this.pageRef,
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
          LookRow('Add to a reading list',
              icon: Icons.format_list_numbered_rounded,
              onTap: () async {
                final nav = Navigator.of(context);
                final db = ref.read(mirrorDbProvider);
                nav.pop();
                final detail = await db.watchSeriesDetail(id).first;
                if (detail == null || !nav.mounted) return;
                await showLookSheet<void>(
                    nav.context,
                    (_) => LookListSheet(comicIds: [
                          for (final i in detail.inReadingOrder) i.id,
                        ]));
              }),
          if (ref.watch(isCustomSourceProvider) &&
              ref.watch(connectivityProvider))
            LookRow('Add to a collection',
                icon: Icons.bookmark_add_outlined,
                onTap: () =>
                    _next(context, (_) => LookCollectionSheet(seriesId: id))),
          SeriesLockRow(
              seriesId: id, then: then, page: page, pageRef: pageRef),
          if (onMove case final move?)
            LookRow('Put in another series',
                subtitle: 'Shows them as that series’ annuals',
                icon: Icons.move_down_rounded,
                onTap: () => then(move)),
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

  /// Opens it in private reading. Null hides the row.
  final VoidCallback? onPrivate;
  /// The series this opened from, for what only an annual can do.
  final SeriesDetail? detail;

  /// The page under the menu.
  final BuildContext page;

  const LookIssueMenu(
      {super.key,
      required this.issue,
      required this.seriesId,
      required this.seriesName,
      this.onPrivate,
      this.detail,
      required this.page});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = issue.status == 'completed';
    final local = ref.watch(isLocalSourceProvider);
    final download = _download(ref, issue.id);
    final total = issue.totalPages ?? 0;
    final accent = ref.watch(highlightProvider);
    final reader = ProviderScope.containerOf(context, listen: false).read;
    void then(VoidCallback act) {
      Navigator.pop(context);
      if (page.mounted) act();
    }

    Future<void> mark(bool read) =>
        setIssueReadState(reader, issue, read: read, awaitServer: false);

    return LookSheet(
      title: issue.isNumbered ? issue.nameIn(seriesName) : issue.displayName,
      subtitle: [
        ?lookIssueTitle(issue),
        ?lookCoverDate(issue.coverDate),
        ?lookFormat(issue),
        if (total > 0) '$total pages',
        if (total > 0)
          formatReadingTime(total,
              secondsPerPage: ref.watch(readingPaceProvider)),
      ].join(', '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if ((issue.summary ?? '').trim().isNotEmpty)
            LookSummary(issue.summary!.trim()),
          for (final (label, names) in [
            ('Written by', issue.writer),
            ('Art by', issue.penciller),
          ])
            if ((names ?? '').trim().isNotEmpty)
              LookFact(label, splitCreators(names!).join(', ')),
          if (issue.characters.isNotEmpty)
            LookFact('Characters', issue.characters.join(', ')),
          const SizedBox(height: 8),
          const LookRule(),
          if (onPrivate case final open?)
            LookRow('Read privately',
                icon: Icons.visibility_off_outlined,
                subtitle: 'No history, no stats, not on Read',
                trailing: const ProTag(),
                onTap: () => then(open)),
          if (!read)
            LookRow('Mark as read',
                icon: Icons.check_rounded, onTap: () => then(() => mark(true))),
          if (issue.status != 'unread')
            LookRow('Mark as unread',
                icon: Icons.replay_rounded,
                onTap: () => then(() => mark(false))),
          LookRow('Add to a reading list',
              icon: Icons.playlist_add_rounded,
              onTap: () => then(() => showLookSheet<void>(
                  page, (_) => LookListSheet(comicIds: [issue.id])))),
          if (local)
            LookRow('Delete from this ${LayoutBreakpoint.deviceNoun}',
                icon: Icons.delete_outline_rounded,
                onTap: () =>
                    then(() => confirmDeleteImported(page, _pageRef(page), issue)))
          else if (download?.status == DownloadStatus.completed)
            LookRow('Remove the download',
                icon: Icons.delete_outline_rounded,
                onTap: () => then(() => reader(downloadManagerProvider)
                    ?.delete(download!.comicId, download.sourceId)))
          else if (download == null ||
              download.status == DownloadStatus.failed)
            LookRow('Download',
                icon: Icons.arrow_downward_rounded,
                onTap: () => then(() => downloadIssue(
                    page, _pageRef(page), issue,
                    seriesId: seriesId, seriesName: seriesName))),
          if (detail case final detail?
              when issue.movable && ref.watch(connectivityProvider)) ...[
            LookRow('Choose when to read it',
                subtitle: readAfterLabel(detail, issue),
                icon: Icons.low_priority_rounded,
                onTap: () =>
                    then(() => chooseReadAfter(page, detail, issue))),
            if (annualSeriesOf(detail, issue) case final own?)
              LookRow('Show as its own series',
                  subtitle: own.name,
                  icon: Icons.move_up_rounded,
                  onTap: () => then(() => takeAnnualOut(page, own, detail))),
          ],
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

/// The reading lists, ticked where these comics are in one: one comic, or a
/// whole series at once.
class LookListSheet extends ConsumerWidget {
  final List<String> comicIds;
  const LookListSheet({super.key, required this.comicIds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(readingListsProvider).value ?? const <ReadingList>[];
    final actions = ref.watch(readingListActionsProvider);
    // A comic read privately doesn't show in a list, so it can't be ticked.
    final private = ref.watch(privateReadingProvider).places;
    final shown = [
      for (final id in comicIds)
        if (!private.containsKey(id)) id,
    ];
    bool on(ReadingList l) {
      final inIt = {for (final c in l.comics) c.issue.id};
      return shown.isNotEmpty && shown.every(inIt.contains);
    }

    return _PickSheet(
      title: 'Add to a reading list',
      newLabel: 'New reading list',
      options: [
        for (final l in lists)
          (
            name: l.name,
            line: comicCount(l.comics.length),
            on: on(l),
            toggle: () => on(l)
                ? actions.removeAll(l.id, comicIds)
                : actions.addAll(l.id, comicIds),
          ),
      ],
      onNew: (name) async =>
          actions.addAll(await actions.create(name), comicIds),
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
        for (final c
            in ref.watch(shownCollectionsProvider).value ?? const <Collection>[])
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
            LookNameBox(
                controller: _name,
                hint: widget.newLabel,
                onSubmitted: _create),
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
