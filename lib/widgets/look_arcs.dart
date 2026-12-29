import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/reading_estimate.dart';
import '../config/scheme.dart';
import '../config/source_urls.dart';
import '../models/arc.dart';
import '../models/series.dart';
import '../providers/arc_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/reading_pace_provider.dart';
import '../providers/source_provider.dart';
import '../providers/user_arc_provider.dart';
import '../screens/arc_common.dart' show openArcIssue;
import '../screens/arc_detail_screen.dart';
import '../screens/arc_editor_screen.dart';
import '../screens/series_detail_screen.dart';
import '../services/arc_shelves.dart';
import 'connectivity_overlay.dart' show offlineStripRoom;
import 'look_controls.dart';
import 'look_cover_header.dart';
import 'look_library.dart' show LookField, LookProgressFoot, lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_queues.dart' show LookEditRow, lookLifted;
import 'look_series.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;
import 'look_theme.dart' show lookBad;
import 'series_action_sheet.dart' show toggleIssueRead;
import 'splash_cover.dart';

/// Look D's Story arcs: the list, an arc's own page, and the reading order
/// editor. The screens of the same names hand over to it.

String _issues(int n) => n == 1 ? '1 issue' : '$n issues';

/// An arc's name as one line: '"Avengers" One World' is "Avengers: One World".
String lookArcName(String name) {
  final m = RegExp(r'^\s*"([^"]+)"\s*(.*)$').firstMatch(name);
  if (m == null) return name.trim();
  final rest = m.group(2)!.trim();
  return rest.isEmpty ? m.group(1)! : '${m.group(1)}: $rest';
}

/// "31 issues, all here", "22 of 24 issues here", "12 issues".
String _size(Arc a) => a.total <= 0
    ? _issues(a.present)
    : a.present >= a.total
        ? '${_issues(a.total)}, all here'
        : '${a.present} of ${_issues(a.total)} here';

String _years(Arc a) => a.startYear == 0
    ? ''
    : a.endYear <= a.startYear
        ? '${a.startYear}'
        : '${a.startYear} to ${a.endYear}';

/// An arc's cover: the first issue's, or the event's own art.
class _ArcPicture extends ConsumerWidget {
  final String url;
  const _ArcPicture(this.url);

  @override
  Widget build(BuildContext context, WidgetRef ref) => LookPicture(
      url.isEmpty || url.startsWith('http')
          ? url
          : '${ref.watch(activeSourceProvider.select((s) => s.baseUrl))}$url');
}

class LookArcsPage extends ConsumerStatefulWidget {
  const LookArcsPage({super.key});

  @override
  ConsumerState<LookArcsPage> createState() => _LookArcsPageState();
}

class _LookArcsPageState extends ConsumerState<LookArcsPage> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false;

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) _query.clear();
    });
    if (_searching) _focus.requestFocus();
  }

  void _new() => Navigator.push(
      context, MaterialPageRoute<void>(builder: (_) => const ArcEditorScreen()));

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(arcsProvider);
    final arcs = async.value;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: LayoutBuilder(
        builder: (context, box) => CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: LookPageHead('Story arcs', actions: [
              if (arcs?.isNotEmpty ?? false)
                LookIconButton(
                    _searching ? Icons.close_rounded : Icons.search_rounded,
                    label: _searching ? 'Close search' : 'Search arcs',
                    onTap: _toggleSearch),
              LookIconButton(Icons.add_rounded,
                  label: 'New reading order', size: 28, onTap: _new),
            ]),
          ),
          if (arcs == null)
            SliverToBoxAdapter(
              child: async.hasError
                  ? const LookMessage(
                      title: 'Couldn’t load your arcs',
                      line: 'Close SpinRack and open it again.')
                  : Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: lookMargin(context)),
                      child:
                          const LookPulse(child: LookBlank.stack(height: 320))),
            )
          else if (arcs.isEmpty)
            SliverToBoxAdapter(child: _empty(context))
          else
            ..._lists(context, arcs, two: box.maxWidth >= 700),
        ]),
      ),
    );
  }

  Widget _empty(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: lookMargin(context)),
            child: LookBlank(4, height: 150),
          ),
          LookMessage(
            title: 'No arcs yet',
            line: 'Arcs show up when your comics are matched. Or make your '
                'own order to read in.',
            actions: [
              LookButton(
                  label: 'New reading order',
                  colors: highlightStripe(ref),
                  onTap: _new),
            ],
          ),
        ],
      );

  List<Widget> _lists(BuildContext context, List<Arc> arcs,
      {required bool two}) {
    final margin = lookMargin(context);
    final q = _query.text.trim().toLowerCase();
    final List<(String, List<Arc>)> groups;
    if (q.isNotEmpty) {
      final hits = arcs.where((a) => a.name.toLowerCase().contains(q)).toList()
        ..sort((a, b) => b.present.compareTo(a.present));
      groups = [('${hits.length} found', hits)];
    } else {
      final s = buildArcShelves(arcs);
      groups = [
        ('In progress', s.inProgress),
        ('Biggest in your Library', s.featured),
        for (final shelf in s.shelves) (shelf.title, shelf.arcs),
      ];
    }
    return [
      if (_searching)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(margin, 2, margin, 4),
            child: LookEnter(
              from: const Offset(0, -8),
              child: LookField(
                  controller: _query,
                  focusNode: _focus,
                  hint: 'Search arcs',
                  onChanged: (_) => setState(() {})),
            ),
          ),
        ),
      for (final (title, list) in groups)
        if (list.isNotEmpty || q.isNotEmpty)
          SliverMainAxisGroup(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin, 14, margin, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.5,
                        child: LookHeading(title, fontSize: 24, maxLines: 2)),
                    const SizedBox(height: 5),
                    const LookRule(),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: margin),
              sliver: SliverList.builder(
                itemCount: two ? (list.length / 2).ceil() : list.length,
                itemBuilder: (context, i) => two
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _ArcRow(list[i * 2])),
                          const SizedBox(width: 28),
                          Expanded(
                              child: i * 2 + 1 < list.length
                                  ? _ArcRow(list[i * 2 + 1])
                                  : const SizedBox.shrink()),
                        ],
                      )
                    : _ArcRow(list[i]),
              ),
            ),
          ]),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              margin, 20, margin, MediaQuery.paddingOf(context).bottom + 28),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SizedBox(
                width: double.infinity,
                child: LookPlainButton('New reading order',
                    icon: Icons.add_rounded, onTap: _new),
              ),
            ),
          ),
        ),
      ),
    ];
  }
}

class _ArcRow extends ConsumerWidget {
  final Arc arc;
  const _ArcRow(this.arc);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final started = arc.read > 0 && arc.read < arc.present;
    var line = [
      _size(arc),
      if (_years(arc).isNotEmpty) _years(arc),
      if (arc.present > 0 && arc.read >= arc.present) 'read',
    ].join(', ');
    if (started) {
      final issues = ref.watch(arcIssuesProvider(arc.id)).value;
      final at = issues == null ? -1 : arcCurrentIndex(issues);
      if (at >= 0) line = 'Next: ${arcIssueHeading(issues![at])}';
    }
    final name = lookArcName(arc.name);
    void open() {
      HapticFeedback.selectionClick();
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/arc'),
          builder: (_) => ArcDetailScreen(arc: arc),
        ),
      );
    }

    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: [
        name,
        line,
        if (started) '${arc.read} of ${arc.present} read',
      ].join(', '),
      onTap: open,
      child: LookPress(
        scale: .985,
        onTap: open,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration:
              BoxDecoration(border: Border(bottom: BorderSide(color: s.hair))),
          child: Row(children: [
            SizedBox(
                width: 50,
                height: 76,
                child: InkFrame(child: _ArcPicture(arc.coverUrl))),
            const SizedBox(width: 14),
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
                          fontWeight: FontWeight.w600,
                          color: s.tx)),
                  Text(line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 14.5, height: 1.35, color: s.t2)),
                  if (started) ...[
                    const SizedBox(height: 7),
                    Row(children: [
                      Expanded(
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: LookBar(arc.read / arc.present)),
                      ),
                      const SizedBox(width: 10),
                      Text('${arc.read} of ${arc.present}',
                          style: TextStyle(fontSize: 13.5, color: s.t2)),
                    ]),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, size: 24, color: s.tx),
          ]),
        ),
      ),
    );
  }
}

/// How far, as a framed bar in the same blue and white as on a cover.
class LookBar extends StatelessWidget {
  final double value;
  const LookBar(this.value, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
            border: Border.all(color: context.scheme.ink, width: 2)),
        // Its own line sits under the frame's.
        child: ClipRect(
            child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: .75,
                child: LookProgressFoot(value))),
      );
}

/// Longer orders show the issues around where you are, and the rest on a tap.
const _window = 20;

class LookArcPage extends ConsumerStatefulWidget {
  final Arc arc;
  const LookArcPage(this.arc, {super.key});

  @override
  ConsumerState<LookArcPage> createState() => _LookArcPageState();
}

class _LookArcPageState extends ConsumerState<LookArcPage> {
  bool _all = false;

  Arc get _arc => widget.arc;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(arcIssuesProvider(_arc.id));
    final issues = async.value;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: issues == null
          ? ListView(children: [
              LookPageHead(lookArcName(_arc.name)),
              if (async.hasError)
                const LookMessage(
                    title: 'Couldn’t load this arc',
                    line: 'Go back and open it again.')
              else
                Padding(
                    padding:
                        EdgeInsets.symmetric(horizontal: lookMargin(context)),
                    child: const LookPulse(child: LookBlank.page(height: 420))),
            ])
          : issues.isEmpty
              ? ListView(children: [
                  LookPageHead(lookArcName(_arc.name), actions: _menuButton()),
                  const LookMessage(
                      title: 'Nothing here yet',
                      line: 'None of this arc’s issues are in your Library.'),
                ])
              : LayoutBuilder(
                  builder: (context, box) =>
                      _page(context, box.maxWidth, issues)),
    );
  }

  List<Widget> _menuButton() => [
        if (_arc.source == 'user')
          LookIconButton(Icons.more_horiz_rounded, label: 'More', onTap: _menu),
      ];

  Widget _page(BuildContext context, double width, List<SeriesIssue> issues) {
    final s = context.scheme;
    final at = arcCurrentIndex(issues);
    final faced = issues[at < 0 ? 0 : at];
    final read = issues.where((i) => i.status == 'completed').length;
    final margin = width >= 600 ? 28.0 : 20.0;
    final part = !_all && issues.length > _window;
    final start = part ? arcWindowStart(issues.length, at, size: _window) : 0;
    final end = part ? start + _window : issues.length;
    final missing = _arc.total - _arc.present;
    final years = _years(_arc);
    final series = <String, (String, int)>{};
    for (final i in issues) {
      final id = i.seriesId;
      if (id == null) continue;
      final (name, n) = series[id] ?? (i.seriesName ?? 'Unknown series', 0);
      series[id] = (name, n + 1);
    }
    final label = at < 0
        ? 'Read again'
        : '${faced.status == 'in_progress' ? 'Continue' : 'Read'} '
            '${arcIssueHeading(faced)}';
    void open() => openArcIssue(context, _arc, issues, at < 0 ? 0 : at);
    final source = ref.watch(activeSourceProvider);
    return CoverStripe(
      comicId: faced.id,
      builder: (context, stripe) => CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: LookCoverHeader(
            width: width,
            stripe: stripe,
            onCover: open,
            leading: LookIconButton(Icons.arrow_back_ios_new_rounded,
                label: 'Back',
                size: 21,
                disc: true,
                onTap: () => Navigator.pop(context)),
            trailing: Row(children: _menuButton()),
            cover: ExcludeSemantics(
              child: SplashCover(comicId: faced.id, urls: [
                source.page(faced.id, 0),
                ref.watch(issueCoverUrlProvider(faced.id)),
              ]),
            ),
            title: lookArcName(_arc.name),
            words: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, line) in [
                  if (_arc.publisher.isNotEmpty || years.isNotEmpty)
                    [_arc.publisher, years]
                        .where((p) => p.isNotEmpty)
                        .join(', '),
                  read == issues.length
                      ? 'All ${issues.length} read'
                      : read == 0
                          ? _issues(issues.length)
                          : '$read of ${issues.length} read',
                  if (missing > 0)
                    '$missing ${missing == 1 ? 'is' : 'are'} missing',
                ].indexed)
                  Text(line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          fontWeight:
                              i == 0 ? FontWeight.w600 : FontWeight.w400,
                          color: i == 0 ? s.tx : s.t2)),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
          sliver: SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LookButton(label: label, colors: stripe, onTap: open),
                    if (read > 0 && read < issues.length) ...[
                      const SizedBox(height: 14),
                      LookBar(read / issues.length),
                    ],
                    if (_arc.description.trim().isNotEmpty)
                      LookSummary(_arc.description.trim()),
                    if (series.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IntrinsicWidth(
                          child: LookAction(
                              Icons.menu_book_rounded,
                              series.length == 1
                                  ? 'Open ${series.values.first.$1}'
                                  : 'From ${series.length} series',
                              onTap: () => series.length == 1
                                  ? _openSeries(series.keys.first)
                                  : _showSeries(series)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(margin, 10, margin, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.5,
                          child: const LookHeading('Reading order',
                              fontSize: 24, maxLines: 1)),
                    ),
                    if (part)
                      Text('${start + 1} to $end of ${issues.length}',
                          style: TextStyle(fontSize: 14.5, color: s.t2)),
                  ],
                ),
                const SizedBox(height: 5),
                const LookRule(),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          sliver: SliverList.builder(
            itemCount: end - start,
            itemBuilder: (context, n) {
              final i = start + n;
              return _OrderRow(
                issue: issues[i],
                position: i + 1,
                next: i == at,
                onTap: () => openArcIssue(context, _arc, issues, i),
                onLongPress: () => _issueMenu(issues[i]),
              );
            },
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(margin, part ? 16 : 0, margin,
              MediaQuery.paddingOf(context).bottom + 28),
          sliver: SliverToBoxAdapter(
            child: part
                ? LookPlainButton('Show all ${issues.length} issues',
                    onTap: () => setState(() => _all = true))
                : const SizedBox.shrink(),
          ),
        ),
      ]),
    );
  }

  void _openSeries(String id) => Navigator.push(context,
      MaterialPageRoute<void>(builder: (_) => SeriesDetailScreen(seriesId: id)));

  void _showSeries(Map<String, (String, int)> series) => showLookSheet<void>(
        context,
        (sheet) => LookSheet(
          title: 'Series in this arc',
          child: Column(children: [
            const LookRule(),
            for (final e in series.entries)
              LookRow(e.value.$1, subtitle: _issues(e.value.$2), onTap: () {
                Navigator.pop(sheet);
                _openSeries(e.key);
              }),
          ]),
        ),
      );

  void _issueMenu(SeriesIssue issue) {
    final id = issue.seriesId;
    if (id == null) return;
    HapticFeedback.mediumImpact();
    showLookSheet<void>(
      context,
      (_) => LookIssueMenu(
          issue: issue,
          seriesId: id,
          seriesName: issue.seriesName ?? '',
          page: context),
    );
  }

  void _menu() => showLookSheet<void>(
        context,
        (sheet) => LookSheet(
          title: lookArcName(_arc.name),
          subtitle: 'Your reading order',
          child: Column(children: [
            const LookRule(),
            LookRow('Edit reading order', icon: Icons.edit_outlined, onTap: () {
              Navigator.pop(sheet);
              _edit();
            }),
            LookRow('Delete', icon: Icons.delete_outline_rounded, onTap: () {
              Navigator.pop(sheet);
              _delete();
            }),
          ]),
        ),
      );

  Future<void> _edit() async {
    // The menu is only there once the issues are: an editor opened without
    // them would save an empty order.
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ArcEditorScreen(
          arcId: _arc.id,
          initialName: _arc.name,
          initialIssues: ref.read(arcIssuesProvider(_arc.id)).value ?? const [],
        ),
      ),
    );
    // This page holds the arc as it was; the list has the new one.
    if (saved == true && mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await confirmLook(context,
        title: 'Delete ${lookArcName(_arc.name)}?',
        body: 'The comics stay in your Library.',
        action: 'Delete');
    if (!ok || !mounted) return;
    await ref.read(userArcActionsProvider).delete(_arc.id);
    if (mounted) Navigator.pop(context);
  }
}

/// One step of a reading order: its number, cover, and a box to tick it read.
class _OrderRow extends ConsumerWidget {
  final SeriesIssue issue;
  final int position;
  final bool next;
  final VoidCallback onTap, onLongPress;
  const _OrderRow(
      {required this.issue,
      required this.position,
      required this.next,
      required this.onTap,
      required this.onLongPress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final read = issue.status == 'completed';
    final reading = issue.status == 'in_progress';
    final total = issue.totalPages ?? 0, page = issue.currentPage ?? 0;
    final left = formatMinutesLeft(total - page - 1,
        secondsPerPage: ref.watch(readingPaceProvider));
    final line = [
      if (read)
        'Read'
      else if (reading) ...[
        'Page ${page + 1}',
        if (left.isNotEmpty) left
      ] else if (next)
        'Next'
      else if (total > 0)
        '$total pages',
      if ((issue.title ?? '').isNotEmpty) issue.title!,
    ].join(', ');
    final name = arcIssueHeading(issue);
    void tick() => toggleIssueRead(context, ref, issue);
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: s.hair))),
      child: Row(children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            label: '$position, $name, $line',
            excludeSemantics: true,
            onTap: onTap,
            onLongPress: onLongPress,
            child: LookPress(
              scale: .985,
              onTap: onTap,
              onLongPress: onLongPress,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  SizedBox(
                    width: 40,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('$position',
                          textScaler: TextScaler.noScaling,
                          style: lookDisplayStyle('$position',
                              fontSize: 25, color: read ? s.t2 : s.tx)),
                    ),
                  ),
                  SizedBox(
                    width: 42,
                    height: 64,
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
                        Text(name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 16.5,
                                height: 1.25,
                                fontWeight:
                                    next ? FontWeight.w800 : FontWeight.w600,
                                color: s.tx)),
                        if (line.isNotEmpty)
                          Text(line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14.5,
                                  height: 1.35,
                                  fontWeight: next || reading
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: next || reading ? s.tx : s.t2)),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        Semantics(
          container: true,
          button: true,
          checked: read,
          label: 'Read',
          onTap: tick,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tick,
            child:
                SizedBox.square(dimension: 44, child: Center(child: LookTick(read))),
          ),
        ),
      ]),
    );
  }
}

/// The reading order editor. `ArcEditorScreen` keeps the list and saves it.
class LookArcEditor extends ConsumerWidget {
  final String title;
  final TextEditingController name;
  final ValueChanged<String> onName;
  final List<SeriesIssue> issues;

  /// Pasted lines that match nothing in the Library.
  final List<String> missing;
  final ValueChanged<String> onDropMissing;
  final void Function(int from, int to) onMove;
  final ValueChanged<int> onRemove;
  final VoidCallback onAdd, onPaste;

  /// Null until there is a name and an issue.
  final VoidCallback? onSave;

  const LookArcEditor(
      {super.key,
      required this.title,
      required this.name,
      required this.onName,
      required this.issues,
      required this.missing,
      required this.onDropMissing,
      required this.onMove,
      required this.onRemove,
      required this.onAdd,
      required this.onPaste,
      required this.onSave});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final margin = lookMargin(context);
    final tablet = LayoutBreakpoint.isTablet(context);
    return Scaffold(
      backgroundColor: s.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                8,
                MediaQuery.paddingOf(context).top +
                    offlineStripRoom(context, ref) +
                    (tablet ? 14 : 4),
                margin - 8,
                6),
            child: Row(children: [
              LookIconButton(Icons.arrow_back_ios_new_rounded,
                  label: 'Back', size: 21, onTap: () => Navigator.pop(context)),
              const SizedBox(width: 4),
              Expanded(
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: LookHeading(title,
                      fontSize: tablet ? 40 : 29, maxLines: 1),
                ),
              ),
              Opacity(
                opacity: onSave == null ? .4 : 1,
                child: LookWord('Save', onTap: onSave ?? () {}),
              ),
            ]),
          ),
          Expanded(
            child: CustomScrollView(slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 6, margin, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Name',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: s.tx)),
                      const SizedBox(height: 5),
                      LookNameBox(
                          controller: name,
                          hint: 'Summer event',
                          autofocus: false,
                          onChanged: onName,
                          onSubmitted: () => FocusScope.of(context).unfocus()),
                      const SizedBox(height: 18),
                      LookHeading(
                          issues.isEmpty ? 'Issues' : _issues(issues.length),
                          fontSize: 24),
                      const SizedBox(height: 5),
                      const LookRule(),
                      for (final line in missing)
                        LookRow(line,
                            bold: false,
                            subtitle: 'Not in your Library',
                            color: lookBad(s),
                            trailing: LookIconButton(Icons.close_rounded,
                                label: 'Leave out $line',
                                size: 21,
                                onTap: () => onDropMissing(line)),
                            onTap: null),
                      if (issues.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Text(
                              'Add them one by one, or paste a list from a '
                              'website.',
                              style: TextStyle(
                                  fontSize: 16, height: 1.4, color: s.t2)),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 0, margin, 20),
                sliver: SliverReorderableList(
                  itemCount: issues.length,
                  onReorder: (from, to) {
                    HapticFeedback.mediumImpact();
                    onMove(from, to);
                  },
                  proxyDecorator: lookLifted,
                  itemBuilder: (context, i) => LookEditRow(
                    key: ValueKey(issues[i].id),
                    index: i,
                    name: '${i + 1}. ${issueLabel(issues[i])}',
                    onRemove: () => onRemove(i),
                  ),
                ),
              ),
            ]),
          ),
          // Always in reach, however long the order gets.
          Container(
            padding: EdgeInsets.fromLTRB(
                margin, 12, margin, MediaQuery.paddingOf(context).bottom + 12),
            decoration:
                BoxDecoration(border: Border(top: BorderSide(color: s.ink, width: 2))),
            child: Row(children: [
              Expanded(
                  child: LookPlainButton('Add issue',
                      icon: Icons.add_rounded, onTap: onAdd)),
              const SizedBox(width: 10),
              Expanded(
                  child: LookPlainButton('Paste list',
                      icon: Icons.content_paste_rounded, onTap: onPaste)),
            ]),
          ),
        ],
      ),
    );
  }
}

/// A list to paste, one issue to a line. Pops with the text.
class LookPasteSheet extends ConsumerStatefulWidget {
  const LookPasteSheet({super.key});

  @override
  ConsumerState<LookPasteSheet> createState() => _LookPasteSheetState();
}

class _LookPasteSheetState extends ConsumerState<LookPasteSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n =
        _text.text.split('\n').where((line) => line.trim().isNotEmpty).length;
    return LookSheet(
      title: 'Paste a reading order',
      subtitle: 'One issue to a line, like Ultimates #19.',
      footer: LookButton(
          label: n == 0 ? 'Add' : 'Add ${_issues(n)}',
          colors: highlightStripe(ref),
          icon: Icons.check_rounded,
          onTap: n == 0 ? null : () => Navigator.pop(context, _text.text)),
      child: TextField(
        controller: _text,
        autofocus: true,
        autocorrect: false,
        minLines: 6,
        maxLines: 10,
        cursorColor: context.scheme.tx,
        style: TextStyle(fontSize: 16.5, height: 1.4, color: context.scheme.tx),
        onChanged: (_) => setState(() {}),
      ),
    );
  }
}

/// Finds an issue in the Library by "series number". Pops with it.
class LookIssuePicker extends StatefulWidget {
  final List<SeriesIssue> library;
  const LookIssuePicker(this.library, {super.key});

  @override
  State<LookIssuePicker> createState() => _LookIssuePickerState();
}

class _LookIssuePickerState extends State<LookIssuePicker> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  late final _labels = [
    for (final i in widget.library) issueLabel(i).toLowerCase()
  ];

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final words = _query.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty);
    final hits = words.isEmpty
        ? const <SeriesIssue>[]
        : [
            for (var k = 0; k < _labels.length; k++)
              if (words.every(_labels[k].contains)) widget.library[k],
          ].take(100).toList();
    return LookSheet(
      title: 'Add an issue',
      scrolls: true,
      child: SizedBox(
        height: math.max(260, MediaQuery.sizeOf(context).height * .5),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: LookField(
                controller: _query,
                focusNode: _focus,
                hint: 'Ultimates 19',
                onChanged: (_) => setState(() {})),
          ),
          Expanded(
            child: hits.isEmpty && words.isNotEmpty
                ? const LookMessage(
                    title: 'Nothing found', line: 'Try the series and a number.')
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                        20, 0, 20, MediaQuery.paddingOf(context).bottom + 14),
                    itemCount: hits.length,
                    itemBuilder: (context, i) => LookRow(issueLabel(hits[i]),
                        onTap: () => Navigator.pop(context, hits[i])),
                  ),
          ),
        ]),
      ),
    );
  }
}
