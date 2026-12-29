import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/creator_roles.dart';
import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../models/creator_profile.dart';
import '../providers/accent_provider.dart';
import '../providers/creator_provider.dart';
import '../providers/mirror_provider.dart';
import '../screens/series_detail_screen.dart';
import '../services/creator_view.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import 'connectivity_overlay.dart' show offlineStripRoom;
import 'creator_detail_panel.dart';
import 'look_controls.dart';
import 'look_cover_header.dart' show FitHeading;
import 'look_library.dart';
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;
import 'missing_issue_slot.dart' show DashedFramePainter;
import 'volume_info_sheet.dart';

/// Look D's Creators: who you read most, then everyone, and a creator's own
/// page of covers. `CreatorsScreen` and `CreatorDetailPanel` hand over to it.

String _series(int n) => '$n series';
String _issues(int n) => n == 1 ? '1 issue' : '$n issues';

/// "Writer, cover": what [roles] come to, once each.
String _roles(List<String> roles) {
  final seen = <String>{for (final r in roles) r.trim().toLowerCase()}
    ..remove('');
  return creatorRole(seen.join(', '));
}

/// A creator's initials in a framed square, in a color of their own.
class LookInitials extends StatelessWidget {
  final String name;
  final double size;
  const LookInitials(this.name, {super.key, this.size = 46});

  static const _colors = [
    Color(0xFF17423B),
    Color(0xFF7C2236),
    Color(0xFF24528A),
    Color(0xFFB23A1B),
    Color(0xFF4A2A5E),
    Color(0xFF17233F),
  ];

  static String of(String name) {
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return '?';
    final first = words.first.characters.first;
    return (words.length == 1 ? first : first + words.last.characters.first)
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final letters = of(name);
    // Not hashCode: a name keeps its color from one launch to the next.
    final at = name.codeUnits.fold(0, (a, b) => a + b) % _colors.length;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: InkFrame(
          color: _colors[at],
          child: Center(
            child: Text(letters,
                textScaler: TextScaler.noScaling,
                style: lookDisplayStyle(letters,
                    fontSize: size * .5, color: Colors.white)),
          ),
        ),
      ),
    );
  }
}

class LookCreatorsPage extends ConsumerStatefulWidget {
  const LookCreatorsPage({super.key});

  @override
  ConsumerState<LookCreatorsPage> createState() => _LookCreatorsPageState();
}

class _LookCreatorsPageState extends ConsumerState<LookCreatorsPage> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false;
  var _filter = CreatorFilter.all;
  var _sort = CreatorSort.mostSeries;
  ({int id, String name})? _open;

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _show(CreatorSummary c) {
    if (LayoutBreakpoint.isTablet(context)) {
      setState(() => _open = (id: c.id, name: c.name));
    } else {
      openCreator(context, ref, id: c.id, name: c.name);
    }
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) _query.clear();
    });
    if (_searching) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final list = RefreshIndicator(
      color: context.scheme.tx,
      backgroundColor: context.scheme.bg,
      onRefresh: () async {
        HapticFeedback.mediumImpact();
        ref.invalidate(creatorsProvider);
        await ref.read(creatorsProvider.future);
      },
      child: LayoutBuilder(
          builder: (context, box) => CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: _slivers(context, box.maxWidth))),
    );
    final open = _open;
    if (open == null || !LayoutBreakpoint.isTablet(context)) {
      return Scaffold(backgroundColor: context.scheme.bg, body: list);
    }
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: LayoutBuilder(builder: (context, box) {
        final panel =
            box.maxWidth * LayoutBreakpoint.splitPanelFraction(context);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: box.maxWidth - panel - 3, child: list),
            ColoredBox(
                color: context.scheme.ink, child: const SizedBox(width: 3)),
            SizedBox(
              width: panel,
              child: LookEnter(
                key: ValueKey(open),
                from: const Offset(16, 0),
                child: LookCreatorPage(
                  creatorId: open.id,
                  name: open.name,
                  onClose: () => setState(() => _open = null),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  List<Widget> _slivers(BuildContext context, double width) {
    final async = ref.watch(creatorsProvider);
    final creators = async.value;
    final margin = lookMargin(context);
    final head = SliverToBoxAdapter(
      child: LookPageHead('Creators', actions: [
        if (creators != null)
          LookIconButton(
              _searching ? Icons.close_rounded : Icons.search_rounded,
              label: _searching ? 'Close search' : 'Search creators',
              onTap: _toggleSearch),
      ]),
    );
    if (creators == null) {
      return [
        head,
        SliverToBoxAdapter(
          child: async.hasError
              ? const LookMessage(
                  title: 'No answer',
                  line: 'Creators need the server. Pull down to try again.')
              : Padding(
                  padding: EdgeInsets.symmetric(horizontal: margin),
                  child: const LookPulse(child: LookBlank.stack(height: 320))),
        ),
      ];
    }
    final all = ref.watch(mirrorLibraryProvider).value ?? const <MirrorSeries>[];
    final star = pickSpotlight(creators, all);
    final searching = _query.text.trim().isNotEmpty;
    // While searching, the one on top is one of the answers like any other.
    final rows = visibleCreators(
        creators, searching ? null : star, _query.text, _filter, _sort);
    final two = width >= 700;
    return [
      head,
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_searching)
              Padding(
                padding: EdgeInsets.fromLTRB(margin, 2, margin, 8),
                child: LookEnter(
                  from: const Offset(0, -8),
                  child: LookField(
                      controller: _query,
                      focusNode: _focus,
                      hint: 'Search creators',
                      onChanged: (_) => setState(() {})),
                ),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: margin - 11),
              child: Row(children: [
                for (final (value, label) in const [
                  (CreatorFilter.all, 'All'),
                  (CreatorFilter.writers, 'Writers'),
                  (CreatorFilter.artists, 'Artists'),
                ])
                  LookChip(label,
                      on: _filter == value,
                      onTap: () => setState(() => _filter = value)),
                LookChip(_sort == CreatorSort.mostSeries ? 'Most series' : 'A to Z',
                    icon: Icons.swap_vert_rounded,
                    on: false,
                    onTap: () => setState(() => _sort =
                        _sort == CreatorSort.mostSeries
                            ? CreatorSort.aToZ
                            : CreatorSort.mostSeries)),
              ]),
            ),
            if (star != null && !searching)
              Padding(
                padding: EdgeInsets.fromLTRB(margin, 10, margin, 0),
                child: _Star(star, all, onTap: () => _show(star)),
              ),
            const SizedBox(height: 14),
            Padding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                child: const LookRule()),
          ],
        ),
      ),
      if (rows.isEmpty)
        SliverToBoxAdapter(
          child: LookMessage(
              title: searching ? 'Nobody by that name' : 'Nobody yet',
              line: searching
                  ? 'Try another spelling, or All.'
                  : 'Creators come from the credits of your comics.'),
        )
      else
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
              margin, 0, margin, MediaQuery.paddingOf(context).bottom + 28),
          sliver: SliverList.builder(
            itemCount: two ? (rows.length / 2).ceil() : rows.length,
            itemBuilder: (context, i) => two
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _row(rows[i * 2])),
                      const SizedBox(width: 28),
                      Expanded(
                          child: i * 2 + 1 < rows.length
                              ? _row(rows[i * 2 + 1])
                              : const SizedBox.shrink()),
                    ],
                  )
                : _row(rows[i]),
          ),
        ),
    ];
  }

  Widget _row(CreatorSummary c) {
    final roles = _roles(c.roles);
    return LookRow(
      c.name,
      subtitle: roles.isEmpty ? null : roles,
      leading: LookInitials(c.name),
      selected: _open?.id == c.id && _open?.name == c.name,
      trailing: Text(_series(c.seriesIds.length),
          textScaler: lookTileScaler(context),
          style: TextStyle(fontSize: 14.5, color: context.scheme.t2)),
      onTap: () => _show(c),
    );
  }
}

/// The one you read most, on the highlight color: their covers, and what's
/// next by them.
class _Star extends ConsumerWidget {
  final CreatorSummary creator;
  final List<MirrorSeries> all;
  final VoidCallback onTap;
  const _Star(this.creator, this.all, {required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned = ownedByCreator(all, id: creator.id, name: creator.name);
    final reading = owned.any(isInProgress);
    final next = nextByCreator(creator, all)?.seriesId;
    final nextName = next == null
        ? null
        : all.where((m) => m.series.id == next).firstOrNull?.series.name;
    final fill = ref.watch(highlightProvider);
    final on = Scheme.onAccent(fill);
    final above = reading ? 'You’re reading' : 'Most read';
    final line =
        '${issuesRead(owned)} read, ${_series(owned.length)}';
    final wide = MediaQuery.sizeOf(context).width >= 700;
    // Larger text wants the room of the second cover.
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final covers = owned.take(wide ? 4 : large ? 1 : 2).toList();
    final height =
        MediaQuery.textScalerOf(context).scale(100).clamp(100, 150) * 1.42;
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: '$above ${creator.name}, $line',
      onTap: onTap,
      child: LookPress(
        scale: .985,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          height: height,
          decoration: BoxDecoration(
              color: fill, border: Border.all(color: lookInk, width: 3)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (covers.isNotEmpty)
                SizedBox(
                  width: covers.length * height * .5 + 18,
                  child: Stack(children: [
                    Positioned.fill(
                      child: ClipPath(
                        clipper: const LeanClip(0, 0, 20),
                        child: LookShelf(
                          height: height,
                          lean: 20,
                          weights: [for (final _ in covers) 1],
                          pictures: [
                            for (final m in covers) LookSeriesPicture(m.series)
                          ],
                        ),
                      ),
                    ),
                    const Positioned.fill(
                        child: CustomPaint(painter: _LeanLine(20))),
                  ]),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.5,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(above,
                            style: TextStyle(
                                fontSize: 14, height: 1.3, color: on)),
                        const SizedBox(height: 2),
                        Flexible(
                          child: Text(creator.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: lookDisplayStyle(creator.name,
                                  fontSize: 28, color: on)),
                        ),
                        const SizedBox(height: 3),
                        Text(line,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 14, height: 1.3, color: on)),
                        if (nextName != null)
                          Text('Next: $nextName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 14,
                                  height: 1.3,
                                  fontWeight: FontWeight.w700,
                                  color: on)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The ink along the leaning right side of a [LeanClip].
class _LeanLine extends CustomPainter {
  final double lean;
  const _LeanLine(this.lean);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawLine(
      Offset(size.width, 0),
      Offset(size.width - lean, size.height),
      Paint()
        ..color = lookInk
        ..strokeWidth = 3);

  @override
  bool shouldRepaint(_LeanLine old) => old.lean != lean;
}

/// Everything by one creator: what's in the Library as covers, the rest as
/// empty frames.
class LookCreatorPage extends ConsumerStatefulWidget {
  final int creatorId;
  final String name;

  /// Set beside the list: shows Close in place of Back.
  final VoidCallback? onClose;
  const LookCreatorPage(
      {super.key, required this.creatorId, required this.name, this.onClose});

  @override
  ConsumerState<LookCreatorPage> createState() => _LookCreatorPageState();
}

/// One comic of theirs, here or not.
typedef _Work = ({
  String name,
  int year,

  /// Null when it isn't in the Library.
  String? id,
  String coverUrl,

  /// Under the name: how much of it is here, or how much of it is theirs.
  String line,
  bool all,
  VoidCallback onTap,
});

class _LookCreatorPageState extends ConsumerState<LookCreatorPage> {
  /// Null for everything.
  CreatorRoleGroup? _group;

  static const _names = {
    CreatorRoleGroup.writer: 'Writer',
    CreatorRoleGroup.art: 'Art',
    CreatorRoleGroup.covers: 'Covers',
  };

  void _openSeries(String id) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => SeriesDetailScreen(seriesId: id)));

  List<_Work> _works(CreatorProfile profile, List<MirrorSeries> all,
      List<MirrorSeries> owned) {
    final list = profile.bibliography;
    if (list == null) {
      return [
        for (final m in owned)
          (
            name: m.series.name,
            year: m.series.startYear ?? m.series.year ?? 0,
            id: m.series.id,
            coverUrl: m.series.coverUrl,
            line: _issues(m.series.issueCount),
            all: false,
            onTap: () => _openSeries(m.series.id),
          ),
      ];
    }
    final byId = {for (final m in all) m.series.id: m.series};
    return [
      for (final v in list)
        if (_group == null || v.roles.any((r) => roleGroup(r) == _group))
          () {
            // Stale server data can call a volume owned and name no series.
            final id = v.owned == OwnedState.none ? null : v.seriesId;
            return (
              name: v.name,
              year: v.startYear,
              id: id,
              coverUrl: byId[id]?.coverUrl ?? v.coverUrl,
              line: id == null
                  ? '${_issues(v.personIssues)} by them'
                  : v.owned == OwnedState.owned
                      ? 'All here'
                      : '${v.ownedIssues} of ${v.totalIssues}',
              all: id != null && v.owned == OwnedState.owned,
              onTap: () {
                HapticFeedback.selectionClick();
                id != null
                    ? _openSeries(id)
                    : showLookSheet<void>(
                        context, (_) => VolumeInfoSheet(volumeId: v.volumeId));
              },
            );
          }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(
        creatorProfileProvider((id: widget.creatorId, name: widget.name)));
    final all = ref.watch(mirrorLibraryProvider).value ?? const <MirrorSeries>[];
    return Material(
      color: context.scheme.bg,
      child: LayoutBuilder(
        builder: (context, box) => CustomScrollView(slivers: [
          SliverToBoxAdapter(child: _top(context)),
          ...switch (profile) {
            AsyncData(:final value) when value != null =>
              _content(context, box.maxWidth, value.profile, value.offline, all),
            AsyncData() => [
                SliverToBoxAdapter(
                    child: LookMessage(
                        title: 'Nothing found',
                        line: 'No comics by ${widget.name}, here or on the '
                            'server.'))
              ],
            AsyncError() => [
                SliverToBoxAdapter(
                  child: LookMessage(
                    title: 'No answer',
                    line: 'This page needs the server.',
                    actions: [
                      LookPlainButton('Try again',
                          onTap: () => ref.invalidate(creatorProfileProvider((
                                id: widget.creatorId,
                                name: widget.name
                              )))),
                    ],
                  ),
                )
              ],
            _ => [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                    child: LookPulse(child: LookBlank(3, height: 170)),
                  ),
                )
              ],
          },
        ]),
      ),
    );
  }

  Widget _top(BuildContext context) => Padding(
        padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top +
                offlineStripRoom(context, ref) +
                4,
            left: 8,
            right: 8),
        child: Row(children: [
          if (widget.onClose == null)
            LookIconButton(Icons.arrow_back_ios_new_rounded,
                label: 'Back', size: 21, onTap: () => Navigator.pop(context)),
          const Spacer(),
          if (widget.onClose != null)
            LookIconButton(Icons.close_rounded,
                label: 'Close', onTap: widget.onClose),
        ]),
      );

  List<Widget> _content(BuildContext context, double width,
      CreatorProfile profile, bool offline, List<MirrorSeries> all) {
    final s = context.scheme;
    final margin = width >= 600 ? 28.0 : 20.0;
    final owned = ownedByCreator(all, id: widget.creatorId, name: widget.name);
    final list = profile.bibliography;
    final groups = [
      for (final g in CreatorRoleGroup.values)
        if (list?.any((v) => v.roles.any((r) => roleGroup(r) == g)) ?? false) g,
    ];
    final works = _works(profile, all, owned);
    // Newest first; the order within a year stays the server's.
    final sorted = [
      for (final (i, w) in works.indexed) (i, w),
    ]..sort((a, b) => b.$2.year != a.$2.year
        ? b.$2.year.compareTo(a.$2.year)
        : a.$1.compareTo(b.$1));
    final years = [
      for (final v in list ?? const <BibliographyVolume>[])
        if (v.startYear > 0) v.startYear,
    ];
    final first = years.isEmpty ? 0 : years.reduce(math.min);
    final last = years.isEmpty ? 0 : years.reduce(math.max);
    final line = [
      if (_roles(profile.roles).isNotEmpty) _roles(profile.roles),
      if (first > 0) first == last ? '$first' : '$first to $last',
    ].join(', ');
    final t = lookTileScaler(context);
    // Two volumes can be one series here, and a cover flies from one place.
    final flies = <int>{}, seen = <String>{};
    for (final (i, (_, w)) in sorted.indexed) {
      if (w.id != null && seen.add(w.id!)) flies.add(i);
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(margin, 4, margin, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                LookInitials(widget.name, size: 68),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.3,
                        child: FitHeading(widget.name,
                            width: width - margin * 2 - 82,
                            height: 84,
                            sizes: const [38, 33, 28, 24, 20]),
                      ),
                      if (line.isNotEmpty)
                        Text(line,
                            style: TextStyle(
                                fontSize: 15, height: 1.35, color: s.t2)),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 28, runSpacing: 8, children: [
                _Count(profile.volumesOwned, 'series here'),
                if (list != null) _Count(profile.volumesTotal, 'in all'),
                _Count(issuesRead(owned), 'issues read'),
              ]),
              if (offline || list == null) ...[
                const SizedBox(height: 14),
                const LookTag('Only what’s in your Library. The full list '
                    'needs the server.', icon: Icons.cloud_off_rounded),
              ],
              if (groups.length > 1) ...[
                const SizedBox(height: 16),
                LookSegments<CreatorRoleGroup?>(
                  options: [
                    (null, 'All'),
                    for (final g in groups) (g, _names[g]!),
                  ],
                  value: _group,
                  onChanged: (g) => setState(() => _group = g),
                ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
            margin, 0, margin, MediaQuery.paddingOf(context).bottom + 28),
        sliver: SliverGrid(
          gridDelegate: LookGridDelegate(
              minWidth: width >= 700 ? 124 : 96,
              words: _workWords(t)),
          delegate: SliverChildBuilderDelegate(
            childCount: sorted.length,
            (context, i) => _WorkTile(sorted[i].$2,
                flies: widget.onClose == null && flies.contains(i)),
          ),
        ),
      ),
    ];
  }
}

class _Count extends StatelessWidget {
  final int n;
  final String what;
  const _Count(this.n, this.what);

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$n',
                textScaler:
                    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                style: lookDisplayStyle('$n',
                    fontSize: 32, color: context.scheme.tx)),
            Text(what,
                style: TextStyle(
                    fontSize: 14, height: 1.3, color: context.scheme.t2)),
          ],
        ),
      );
}

/// Room under a cover for a name on two lines, its year and how much is here.
double _workWords(TextScaler t) => (8 +
        t.scale(13.5) * 1.22 * 2 +
        t.scale(13) * 1.3 +
        5 +
        t.scale(12) * 1.2 +
        8)
    .ceilToDouble();

class _WorkTile extends ConsumerWidget {
  final _Work work;
  final bool flies;
  const _WorkTile(this.work, {required this.flies});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme, t = lookTileScaler(context);
    final id = work.id, fill = ref.watch(highlightProvider);
    final cover = id == null
        ? CustomPaint(
            painter: DashedFramePainter(color: s.t3),
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: LayoutBuilder(
                builder: (context, box) => Align(
                  alignment: Alignment.bottomLeft,
                  child: ExcludeSemantics(
                    child: Text(work.name,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.noScaling,
                        style: lookDisplayStyle(work.name,
                            fontSize: box.maxWidth * .2, color: s.t2)),
                  ),
                ),
              ),
            ),
          )
        : LookCover(image: LookSeriesPicture.of(id, work.coverUrl));
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: [
        work.name,
        if (work.year > 0) '${work.year}',
        if (id == null) 'not in your Library',
        work.line,
      ].join(', '),
      onTap: work.onTap,
      child: LookPress(
        onTap: work.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SizedBox(
                width: double.infinity,
                child: flies
                    ? LookSeriesHero(seriesId: id!, child: cover)
                    : cover,
              ),
            ),
            SizedBox(
              height: _workWords(t),
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Text(work.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textScaler: t,
                          style: TextStyle(
                              fontSize: 13.5,
                              height: 1.22,
                              fontWeight: FontWeight.w600,
                              color: id == null ? s.t2 : s.tx)),
                    ),
                    if (work.year > 0)
                      Text('${work.year}',
                          textScaler: t,
                          style: TextStyle(
                              fontSize: 13, height: 1.3, color: s.t2)),
                    const SizedBox(height: 2),
                    Container(
                      padding: work.all
                          ? const EdgeInsets.symmetric(horizontal: 5, vertical: 1)
                          : null,
                      color: work.all ? fill : null,
                      child: Text(work.line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textScaler: t,
                          style: TextStyle(
                              fontSize: 12,
                              height: 1.2,
                              fontWeight: id == null
                                  ? FontWeight.w400
                                  : FontWeight.w700,
                              color: work.all
                                  ? Scheme.onAccent(fill)
                                  : id == null
                                      ? s.t2
                                      : s.tx)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Several people share a name in the credits: which one is it.
class LookPersonSheet extends StatelessWidget {
  final String name;
  final List<PersonMatch> matches;
  const LookPersonSheet(this.name, this.matches, {super.key});

  @override
  Widget build(BuildContext context) => LookSheet(
        title: 'Which $name?',
        child: Column(children: [
          const LookRule(),
          for (final m in matches)
            LookRow(m.name,
                subtitle: _series(m.volumes),
                leading: LookInitials(m.name),
                onTap: () => Navigator.pop(context, m)),
        ]),
      );
}
