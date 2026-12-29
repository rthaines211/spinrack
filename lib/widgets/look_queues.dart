import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../config/source_urls.dart';
import '../models/reading_queue.dart';
import '../models/series.dart';
import '../providers/accent_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/queue_provider.dart';
import '../providers/source_provider.dart';
import '../screens/queue_detail_screen.dart';
import '../screens/series_detail_screen.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import 'desktop_series_detail.dart' show openSeriesIssue, resumeIssueOf;
import 'focus_tap.dart';
import 'look_controls.dart';
import 'look_cover_header.dart';
import 'look_library.dart' show lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_series.dart' show resumeLabel;
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;
import 'splash_cover.dart';

String _count(int n) => '$n series';

/// Every series in the mirror by id, for names, covers and how far each is.
final _seriesByIdProvider = Provider.autoDispose<Map<String, Series>>((ref) => {
      for (final m in ref.watch(mirrorLibraryProvider).value ??
          const <MirrorSeries>[])
        m.series.id: m.series,
    });

/// What a queue starts with: its first series and the issue to open there.
({SeriesDetail? detail, SeriesIssue? issue}) _nextOf(
    WidgetRef ref, ReadingQueue q) {
  final detail = q.seriesIds.isEmpty
      ? null
      : ref.watch(seriesDetailProvider(q.seriesIds.first)).value;
  return (detail: detail, issue: detail == null ? null : resumeIssueOf(detail));
}

String _issueName(SeriesDetail detail, SeriesIssue? issue) =>
    (issue?.number ?? '').isEmpty || detail.issues.length == 1
        ? detail.name
        : '${detail.name} #${issue!.number}';

Future<void> _newQueue(BuildContext context, WidgetRef ref) async {
  final actions = ref.read(queueActionsProvider);
  final name = await askLookName(context,
      title: 'New queue', action: 'Make it', hint: 'Holiday reading');
  if (name != null) await actions.create(name);
}

Future<void> _rename(
    BuildContext context, WidgetRef ref, ReadingQueue q) async {
  final actions = ref.read(queueActionsProvider);
  final name = await askLookName(context,
      title: 'Rename queue', action: 'Save', value: q.name);
  if (name != null && name != q.name) await actions.rename(q, name);
}

Future<bool> _delete(
    BuildContext context, WidgetRef ref, ReadingQueue q) async {
  final actions = ref.read(queueActionsProvider);
  final ok = await confirmLook(context,
      title: 'Delete ${q.name}?',
      body: 'The series in it stay in your Library.',
      action: 'Delete');
  if (!ok) return false;
  unawaited(HapticFeedback.mediumImpact());
  await actions.delete(q);
  return true;
}

/// Look D's Queues: the first one big, with the cover of what's next in it.
/// On an iPad on its side the open queue sits beside the list.
/// `QueuesScreen` hands over to it.
class LookQueuesPage extends ConsumerStatefulWidget {
  const LookQueuesPage({super.key});

  @override
  ConsumerState<LookQueuesPage> createState() => _LookQueuesPageState();
}

class _LookQueuesPageState extends ConsumerState<LookQueuesPage> {
  bool _editing = false;
  String? _open;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(queuesProvider);
    final queues = async.value;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: LayoutBuilder(builder: (context, box) {
        if (queues == null) {
          return ListView(children: [
            const LookPageHead('Queues'),
            if (async.hasError)
              const LookMessage(
                  title: "Couldn't load your queues",
                  line: 'Close SpinRack and open it again.'),
          ]);
        }
        if (queues.isEmpty) return _empty(context);
        final wide = box.maxWidth >= 900 && box.maxWidth > box.maxHeight;
        if (!wide) return _list(context, queues, wide: false);
        final open = queues.where((q) => q.id == _open).firstOrNull ??
            queues.first;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
                flex: 51,
                child: _list(context, queues, wide: true, open: open.id)),
            ColoredBox(
                color: context.scheme.ink, child: const SizedBox(width: 3)),
            Expanded(
                flex: 49,
                child: LookEnter(
                    key: ValueKey(open.id),
                    from: const Offset(16, 0),
                    child: LookQueuePage(queueId: open.id, panel: true))),
          ],
        );
      }),
    );
  }

  Widget _empty(BuildContext context) => ListView(children: [
        const LookPageHead('Queues'),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: lookMargin(context)),
          child: const LookBlank.stack(height: 300),
        ),
        LookMessage(
          title: 'Nothing lined up',
          line: 'Make a queue to plan your next reads.',
          actions: [
            LookButton(
                label: 'New queue',
                colors: highlightStripe(ref),
                onTap: () => _newQueue(context, ref)),
          ],
        ),
      ]);

  void _show(ReadingQueue q, {required bool wide}) {
    if (wide) {
      setState(() => _open = q.id);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/queue'),
      builder: (_) => QueueDetailScreen(queueId: q.id),
    ));
  }

  void _menu(ReadingQueue q) {
    HapticFeedback.mediumImpact();
    showLookSheet<void>(
      context,
      (sheet) => LookSheet(
        title: q.name,
        subtitle: _count(q.seriesIds.length),
        child: Column(children: [
          const LookRule(),
          LookRow('Rename', icon: Icons.edit_outlined, onTap: () {
            Navigator.pop(sheet);
            _rename(context, ref, q);
          }),
          LookRow('Delete', icon: Icons.delete_outline_rounded, onTap: () {
            Navigator.pop(sheet);
            _delete(context, ref, q);
          }),
        ]),
      ),
    );
  }

  Widget _list(BuildContext context, List<ReadingQueue> queues,
      {required bool wide, String? open}) {
    final margin = lookMargin(context);
    final bottom = MediaQuery.paddingOf(context).bottom + 28;
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(
        child: LookPageHead('Queues', actions: [
          LookWord(_editing ? 'Done' : 'Edit',
              semanticLabel: _editing ? 'Done' : 'Edit queues',
              onTap: () => setState(() => _editing = !_editing)),
          LookIconButton(Icons.add_rounded,
              label: 'New queue',
              size: 28,
              onTap: () => _newQueue(context, ref)),
        ]),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(margin, 4, margin, bottom),
        sliver: _editing
            ? SliverReorderableList(
                itemCount: queues.length,
                onReorder: (from, to) {
                  HapticFeedback.mediumImpact();
                  final order = [...queues];
                  final moved = order.removeAt(from);
                  order.insert(to > from ? to - 1 : to, moved);
                  ref.read(queueActionsProvider).place(order);
                },
                proxyDecorator: lookLifted,
                itemBuilder: (context, i) {
                  final q = queues[i];
                  return LookEditRow(
                    key: ValueKey(q.id),
                    index: i,
                    name: q.name,
                    line: _count(q.seriesIds.length),
                    onRemove: () => _delete(context, ref, q),
                    action: LookWord('Rename',
                        semanticLabel: 'Rename ${q.name}',
                        onTap: () => _rename(context, ref, q)),
                  );
                },
              )
            : SliverList.separated(
                itemCount: queues.length,
                separatorBuilder: (_, _) => const SizedBox(height: 14),
                itemBuilder: (context, i) => _QueueCard(
                  queues[i],
                  big: i == 0,
                  open: wide && queues[i].id == open,
                  onTap: () => _show(queues[i], wide: wide),
                  onLongPress: () => _menu(queues[i]),
                ),
              ),
      ),
    ]);
  }
}

/// The row being dragged, over the others.
Widget lookLifted(Widget child, int index, Animation<double> animation) => Builder(
    builder: (context) =>
        Material(color: context.scheme.s2, elevation: 0, child: child));

/// A line while its list is being edited: remove, what it is, and a handle.
class LookEditRow extends StatelessWidget {
  final int index;
  final String name;
  final String? line;
  final Widget? picture, action;
  final VoidCallback onRemove;

  const LookEditRow(
      {super.key,
      required this.index,
      required this.name,
      this.line,
      this.picture,
      this.action,
      required this.onRemove});

  @override
  Widget build(BuildContext context) => LookRow(
        name,
        subtitle: line,
        onTap: null,
        leading: Row(mainAxisSize: MainAxisSize.min, children: [
          Semantics(
            container: true,
            button: true,
            label: 'Remove $name',
            excludeSemantics: true,
            onTap: onRemove,
            child: FocusTap(
              onTap: onRemove,
              ring: context.scheme.tx,
              radius: 0,
              child: const SizedBox.square(
                dimension: 44,
                child: Center(
                  child: ColoredBox(
                    color: LookSign.red,
                    child: SizedBox.square(
                        dimension: 26,
                        child: Icon(Icons.remove_rounded,
                            size: 22, color: Colors.white)),
                  ),
                ),
              ),
            ),
          ),
          if (picture != null) ...[const SizedBox(width: 4), picture!],
        ]),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          ?action,
          ReorderableDragStartListener(
            index: index,
            child: SizedBox.square(
                dimension: 44,
                child: Icon(Icons.drag_handle_rounded,
                    size: 26, color: context.scheme.t2)),
          ),
        ]),
      );
}

/// What's next in a queue, as a picture: the first page of the issue, else its
/// cover.
class _NextPicture extends ConsumerWidget {
  final SeriesIssue? issue;
  final Series? series;
  final int width;
  const _NextPicture(this.issue, this.series, {required this.width});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = issue?.id;
    if (id == null) return LookSeriesPicture(series);
    return SplashCover(comicId: id, width: width, urls: [
      ref.watch(activeSourceProvider).page(id, 0),
      ref.watch(issueCoverUrlProvider(id)),
    ]);
  }
}

class _QueueCard extends ConsumerWidget {
  final ReadingQueue queue;

  /// The first queue: its picture across the whole card.
  final bool big;

  /// Showing beside the list.
  final bool open;
  final VoidCallback onTap, onLongPress;

  const _QueueCard(this.queue,
      {required this.big,
      required this.open,
      required this.onTap,
      required this.onLongPress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = queue, s = context.scheme;
    final byId = ref.watch(_seriesByIdProvider);
    final (:detail, :issue) = _nextOf(ref, q);
    final first = q.seriesIds.isEmpty ? null : byId[q.seriesIds.first];
    final next = detail == null
        ? first?.name
        : _issueName(detail, issue);
    final fill = ref.watch(highlightProvider);
    return Semantics(
      container: true,
      button: true,
      selected: open,
      label: [
        q.name,
        _count(q.seriesIds.length),
        if (next != null) 'next is $next',
      ].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: FocusTap(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          ring: s.tx,
          radius: 0,
          pressedScale: .98,
          child: Container(
            foregroundDecoration:
                BoxDecoration(border: Border.all(color: s.ink, width: 3)),
            color: open ? Color.alphaBlend(fill.withValues(alpha: .22), s.bg) : s.bg,
            child: big
                ? _bigCard(context, byId, next, issue, first)
                : _smallCard(context, next, issue, first),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, List<String> lines, double size) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.5,
              child: LookHeading(queue.name, fontSize: size, maxLines: 1)),
          for (final line in lines)
            Text(line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 15, height: 1.32, color: context.scheme.t2)),
        ],
      );

  Widget _bigCard(BuildContext context, Map<String, Series> byId, String? next,
      SeriesIssue? issue, Series? first) {
    final tablet = LayoutBreakpoint.isTablet(context);
    final rest = queue.seriesIds.skip(1).take(tablet ? 5 : 3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: tablet ? 280 : 210,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (first == null)
                const Padding(
                    padding: EdgeInsets.all(16),
                    child: LookBlank.stack(height: 178))
              else
                _NextPicture(issue, first, width: 1400),
              if (next != null)
                Positioned(left: 0, top: 0, right: 24, child: _nextTag(next)),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
              border:
                  Border(top: BorderSide(color: context.scheme.ink, width: 3))),
          padding: const EdgeInsets.fromLTRB(15, 9, 13, 11),
          child: Row(
            children: [
              Expanded(
                  child: _words(
                      context, [_count(queue.seriesIds.length)], 28)),
              for (final id in rest) ...[
                const SizedBox(width: 7),
                SizedBox(
                    width: 34,
                    height: 52,
                    child: InkFrame(
                        child: SizedBox.expand(
                            child: LookSeriesPicture(byId[id])))),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _nextTag(String next) => Align(
        alignment: Alignment.topLeft,
        child: Consumer(builder: (context, ref, _) {
          final fill = ref.watch(highlightProvider), text = 'Next: $next';
          return Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 11, 3),
            decoration: BoxDecoration(
                color: fill, border: Border.all(color: lookInk, width: 3)),
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.4),
                style: lookDisplayStyle(text,
                    fontSize: 19, color: Scheme.onAccent(fill))),
          );
        }),
      );

  Widget _smallCard(
          BuildContext context, String? next, SeriesIssue? issue, Series? first) =>
      LayoutBuilder(builder: (context, box) {
        const lean = 22.0;
        final width = math.min(200.0, box.maxWidth * .38);
        return Stack(
          children: [
            if (first != null)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: width,
                child: ClipPath(
                  clipper: const LeanClip(0, 0, lean),
                  child: Stack(fit: StackFit.expand, children: [
                    ColoredBox(color: context.scheme.ink),
                    ClipPath(
                        clipper: const _InsideLean(lean),
                        child: _NextPicture(issue, first, width: 700)),
                  ]),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                  first == null ? 15 : width + 10, 11, 8, 9),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 74),
                child: Row(children: [
                  Expanded(
                    child: _words(
                        context,
                        [
                          next == null ? 'Nothing in it yet' : 'Next: $next',
                          if (next != null) _count(queue.seriesIds.length),
                        ],
                        25),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      size: 24, color: context.scheme.t2),
                ]),
              ),
            ),
          ],
        );
      });
}

/// The picture inside its leaning ink line.
class _InsideLean extends CustomClipper<Path> {
  final double lean;
  const _InsideLean(this.lean);
  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 0)
    ..lineTo(size.width - 3, 0)
    ..lineTo(size.width - lean - 3, size.height)
    ..lineTo(0, size.height)
    ..close();
  @override
  bool shouldReclip(_InsideLean old) => old.lean != lean;
}

/// One queue: the cover of what's next, a button that opens it, and the rest
/// in order. [panel] is beside the list on an iPad.
class LookQueuePage extends ConsumerStatefulWidget {
  final String queueId;
  final bool panel;
  const LookQueuePage({super.key, required this.queueId, this.panel = false});

  @override
  ConsumerState<LookQueuePage> createState() => _LookQueuePageState();
}

class _LookQueuePageState extends ConsumerState<LookQueuePage> {
  bool _editing = false;

  void _openSeries(String id) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/series-detail'),
        builder: (_) => SeriesDetailScreen(seriesId: id),
      ));

  void _reorder(ReadingQueue q, int from, int to) {
    HapticFeedback.mediumImpact();
    final ids = [...q.seriesIds];
    final moved = ids.removeAt(from);
    ids.insert(to > from ? to - 1 : to, moved);
    ref.read(queueActionsProvider).reorder(q, ids);
  }

  void _remove(ReadingQueue q, String id, String name) {
    HapticFeedback.mediumImpact();
    final actions = ref.read(queueActionsProvider);
    actions.removeSeries(q, id);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed $name'),
        action: SnackBarAction(
            label: 'Undo', onPressed: () => actions.reorder(q, q.seriesIds)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(queuesProvider);
    final q =
        async.value?.where((q) => q.id == widget.queueId).firstOrNull;
    final body = q == null
        ? ListView(children: [
            const LookPageHead('Queue'),
            if (!async.isLoading)
              const LookMessage(
                  title: 'This queue is gone',
                  line: 'It was deleted, here or on another device.'),
          ])
        : q.seriesIds.isEmpty
            ? _empty(context, q)
            : LayoutBuilder(
                builder: (context, box) => _page(context, q, box.maxWidth));
    return widget.panel
        ? body
        : Scaffold(backgroundColor: context.scheme.bg, body: body);
  }

  Widget _empty(BuildContext context, ReadingQueue q) {
    final margin = lookMargin(context);
    return ListView(children: [
      LookPageHead(q.name),
      Padding(
          padding: EdgeInsets.fromLTRB(margin, 6, margin, 0),
          child: LookBlank(3, height: 150)),
      LookMessage(
        title: 'Nothing in it yet',
        line: 'Open a series, tap the three dots, and add it here.',
        actions: [
          LookButton(
              label: 'Open Library',
              colors: highlightStripe(ref),
              onTap: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                ref
                    .read(navigationProvider.notifier)
                    .go(NavDestination.library);
              }),
        ],
      ),
    ]);
  }

  Widget _page(BuildContext context, ReadingQueue q, double width) {
    final byId = ref.watch(_seriesByIdProvider);
    final (:detail, :issue) = _nextOf(ref, q);
    final first = byId[q.seriesIds.first];
    final n = q.seriesIds.length;
    final issues = first?.issueCount ?? detail?.issueCount ?? 0;
    final margin = width >= 600 ? 28.0 : 20.0;
    final bottom = MediaQuery.paddingOf(context).bottom + 28;
    final s = context.scheme;
    return CoverStripe(
      comicId: issue?.id,
      loading: detail == null,
      builder: (context, stripe) => CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: LookCoverHeader(
            width: width,
            panel: widget.panel,
            stripe: stripe,
            onCover: () => _openSeries(q.seriesIds.first),
            cover: ExcludeSemantics(
                child: _NextPicture(issue, first, width: 1600)),
            leading: widget.panel
                ? null
                : LookIconButton(Icons.arrow_back_ios_new_rounded,
                    label: 'Back',
                    size: 21,
                    disc: true,
                    onTap: () => Navigator.pop(context)),
            trailing: LookWord(_editing ? 'Done' : 'Edit',
                semanticLabel: _editing ? 'Done' : 'Edit ${q.name}',
                onTap: () => setState(() => _editing = !_editing)),
            title: q.name,
            words: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    detail == null
                        ? first?.name ?? ''
                        : _issueName(detail, issue),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: s.tx)),
                Text(
                    [
                      n == 1 ? 'The only series' : 'First of $n series',
                      if (issues > 0) '$issues ${issues == 1 ? 'issue' : 'issues'}',
                    ].join(', '),
                    style: TextStyle(fontSize: 15, height: 1.35, color: s.t2)),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(margin, 16, margin, bottom),
          sliver: SliverMainAxisGroup(slivers: [
            if (!_editing && detail != null)
              SliverToBoxAdapter(child: _button(context, detail, issue, stripe)),
            if (_editing || n > 1)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 7),
                  child: LookHeading(
                      _editing ? 'Drag to change the order' : 'Then',
                      fontSize: 24),
                ),
              ),
            if (_editing || n > 1) const SliverToBoxAdapter(child: LookRule()),
            if (_editing) ...[
              SliverReorderableList(
                itemCount: n,
                onReorder: (from, to) => _reorder(q, from, to),
                proxyDecorator: lookLifted,
                itemBuilder: (context, i) {
                  final id = q.seriesIds[i], series = byId[id];
                  final name = series?.name ?? 'Unknown series';
                  return LookEditRow(
                    key: ValueKey(id),
                    index: i,
                    name: name,
                    line: _state(series),
                    picture: _thumb(series),
                    onRemove: () => _remove(q, id, name),
                  );
                },
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: Column(children: [
                    const LookRule(),
                    LookRow('Rename this queue',
                        icon: Icons.edit_outlined,
                        onTap: () => _rename(context, ref, q)),
                    LookRow('Delete this queue',
                        icon: Icons.delete_outline_rounded, onTap: () async {
                      final nav = Navigator.of(context);
                      if (await _delete(context, ref, q) && !widget.panel) {
                        nav.pop();
                      }
                    }),
                  ]),
                ),
              ),
            ] else
              SliverList.builder(
                itemCount: n - 1,
                itemBuilder: (context, i) => _row(q, i + 1, byId),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _button(BuildContext context, SeriesDetail detail, SeriesIssue? issue,
      StripeColors stripe) {
    final onDevice = ref.watch(onDeviceProvider).comicIds;
    final Widget button;
    if (issue == null ||
        (!ref.watch(connectivityProvider) && !onDevice.contains(issue.id))) {
      button = Align(
        alignment: Alignment.topLeft,
        child: LookTag(
            issue == null
                ? 'This series has no issues.'
                : "Offline. This one isn't on your "
                    '${LayoutBreakpoint.deviceNoun}.',
            icon: Icons.cloud_off_rounded),
      );
    } else {
      button = LookButton(
        label: resumeLabel(detail, issue),
        colors: stripe,
        // A finished issue starts over.
        onTap: () => openSeriesIssue(context, detail, issue,
            page: issue.status == 'completed' ? 0 : null),
      );
    }
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640), child: button),
    );
  }

  static bool _started(Series s) =>
      (s.readCount > 0 || s.started) && s.readCount < s.issueCount;

  static String _state(Series? s) => s == null
      ? 'Not in your Library now'
      : _started(s)
          ? '${s.readCount} of ${s.issueCount} read'
          : [
              '${s.issueCount} ${s.issueCount == 1 ? 'issue' : 'issues'}',
              if (s.issueCount > 0 && s.readCount >= s.issueCount) 'all read',
            ].join(', ');

  Widget _thumb(Series? series) => SizedBox(
      width: 44,
      height: 67,
      child:
          InkFrame(child: SizedBox.expand(child: LookSeriesPicture(series))));

  Widget _row(ReadingQueue q, int i, Map<String, Series> byId) {
    final id = q.seriesIds[i], series = byId[id];
    return LookRow(
      series?.name ?? 'Unknown series',
      subtitle: _state(series),
      onTap: series == null ? null : () => _openSeries(id),
      leading: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 30,
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text('${i + 1}',
                textScaler: TextScaler.noScaling,
                style: lookDisplayStyle('${i + 1}',
                    fontSize: 28, color: context.scheme.tx)),
          ),
        ),
        const SizedBox(width: 6),
        _thumb(series),
      ]),
      trailing: series != null && _started(series)
          ? SizedBox(
              width: 64, child: _Bar(series.readCount / series.issueCount))
          : null,
    );
  }
}

/// How much of a series is read.
class _Bar extends ConsumerWidget {
  final double value;
  const _Bar(this.value);

  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        height: 9,
        decoration: BoxDecoration(
            border: Border.all(color: context.scheme.ink, width: 1.5)),
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
            duration: lookTime(context, lookMove),
            widthFactor: value.clamp(.04, 1),
            heightFactor: 1,
            child: ColoredBox(color: ref.watch(highlightProvider))),
      );
}
