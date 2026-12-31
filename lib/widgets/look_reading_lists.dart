import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../models/reading_list.dart';
import '../models/series.dart';
import '../providers/connectivity_provider.dart';
import '../providers/download_provider.dart';
import '../providers/lock_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/private_reading_provider.dart';
import '../providers/reading_list_provider.dart';
import '../screens/reader_screen.dart';
import '../services/arc_shelves.dart' show issueLabel;
import 'cover_flight_route.dart';
import 'look_controls.dart';
import 'look_library.dart' show LookField, lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_queues.dart' show LookEditRow, lookLifted;
import 'look_series.dart' show LookIssueCover, LookIssueMenu;
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;

String comicCount(int n) => '$n ${n == 1 ? 'comic' : 'comics'}';

/// Opens a list at [comic]. The reader's Next follows the list.
void openFromList(BuildContext context, ReadingList list, ListedComic comic) {
  final issue = comic.issue;
  Navigator.of(context).push(readerRoute<void>(
    context,
    comicId: issue.id,
    builder: (_) => ReaderScreen(
      comicId: issue.id,
      comicPath: issue.name,
      // A finished comic starts over.
      initialPage: issue.status == 'completed' ? 0 : issue.currentPage ?? 0,
      seriesIssues: [for (final c in list.comics) c.issue],
      currentIssueIndex:
          list.comics.indexWhere((c) => c.issue.id == issue.id),
      seriesId: comic.series.id,
      seriesName: comic.series.name,
      listName: list.name,
    ),
  ));
}

Future<void> _newList(BuildContext context, WidgetRef ref) async {
  final actions = ref.read(readingListActionsProvider);
  final name = await askLookName(context,
      title: 'New reading list', action: 'Make it', hint: 'The big crossover');
  if (name != null) await actions.create(name);
}

Future<void> _rename(
    BuildContext context, WidgetRef ref, ReadingList l) async {
  final actions = ref.read(readingListActionsProvider);
  final name = await askLookName(context,
      title: 'Rename list', action: 'Save', value: l.name);
  if (name != null && name != l.name) await actions.rename(l.id, name);
}

Future<bool> _delete(
    BuildContext context, WidgetRef ref, ReadingList l) async {
  final actions = ref.read(readingListActionsProvider);
  final ok = await confirmLook(context,
      title: 'Delete ${l.name}?',
      body: 'The comics in it stay in your Library.',
      action: 'Delete');
  if (!ok) return false;
  unawaited(HapticFeedback.mediumImpact());
  await actions.delete(l.id);
  return true;
}

/// Reading lists: single comics, of any series, in an order of your own.
class LookReadingListsPage extends ConsumerStatefulWidget {
  const LookReadingListsPage({super.key});

  @override
  ConsumerState<LookReadingListsPage> createState() =>
      _LookReadingListsPageState();
}

class _LookReadingListsPageState extends ConsumerState<LookReadingListsPage> {
  bool _editing = false;

  void _show(ReadingList l) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/reading-list'),
        builder: (_) => LookReadingListPage(listId: l.id),
      ));

  void _menu(ReadingList l) {
    HapticFeedback.mediumImpact();
    showLookSheet<void>(
      context,
      (sheet) => LookSheet(
        title: l.name,
        subtitle: comicCount(l.comics.length),
        child: Column(children: [
          const LookRule(),
          LookRow('Rename', icon: Icons.edit_outlined, onTap: () {
            Navigator.pop(sheet);
            _rename(context, ref, l);
          }),
          LookRow('Delete', icon: Icons.delete_outline_rounded, onTap: () {
            Navigator.pop(sheet);
            _delete(context, ref, l);
          }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(readingListsProvider);
    final lists = async.value;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: lists == null
          ? ListView(children: [
              const LookPageHead('Reading lists'),
              if (async.hasError)
                const LookMessage(
                    title: "Couldn't load your lists",
                    line: 'Close SpinRack and open it again.'),
            ])
          : lists.isEmpty
              ? _empty(context)
              : _list(context, lists),
    );
  }

  Widget _empty(BuildContext context) => ListView(children: [
        const LookPageHead('Reading lists'),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: lookMargin(context)),
          child: LookBlank(4, height: 170),
        ),
        LookMessage(
          title: 'Your comics, your order',
          line: 'Make a list for anything: a crossover, a shelf of '
              'favorites, comics for the kids. Mix any series.',
          actions: [
            LookButton(
                label: 'New reading list',
                colors: highlightStripe(ref),
                onTap: () => _newList(context, ref)),
          ],
        ),
      ]);

  Widget _list(BuildContext context, List<ReadingList> lists) {
    final margin = lookMargin(context);
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(
        child: LookPageHead('Reading lists', actions: [
          LookWord(_editing ? 'Done' : 'Edit',
              semanticLabel: _editing ? 'Done' : 'Edit reading lists',
              onTap: () => setState(() => _editing = !_editing)),
          LookIconButton(Icons.add_rounded,
              label: 'New reading list',
              size: 28,
              onTap: () => _newList(context, ref)),
        ]),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
            margin, 4, margin, MediaQuery.paddingOf(context).bottom + 28),
        sliver: _editing
            ? SliverReorderableList(
                itemCount: lists.length,
                onReorder: (from, to) {
                  HapticFeedback.mediumImpact();
                  final ids = [for (final l in lists) l.id];
                  final moved = ids.removeAt(from);
                  ids.insert(to > from ? to - 1 : to, moved);
                  ref.read(readingListActionsProvider).place(ids);
                },
                proxyDecorator: lookLifted,
                itemBuilder: (context, i) => LookEditRow(
                  key: ValueKey(lists[i].id),
                  index: i,
                  name: lists[i].name,
                  line: comicCount(lists[i].comics.length),
                  onRemove: () => _delete(context, ref, lists[i]),
                  action: LookWord('Rename',
                      semanticLabel: 'Rename ${lists[i].name}',
                      onTap: () => _rename(context, ref, lists[i])),
                ),
              )
            : SliverList.separated(
                itemCount: lists.length,
                separatorBuilder: (_, _) => const SizedBox(height: 14),
                itemBuilder: (context, i) => _ListCard(lists[i],
                    onTap: () => _show(lists[i]),
                    onLongPress: () => _menu(lists[i])),
              ),
      ),
    ]);
  }
}

/// A list as the covers in it, from the one to read next, and how far it is.
class _ListCard extends StatelessWidget {
  final ReadingList list;
  final VoidCallback onTap, onLongPress;
  const _ListCard(this.list, {required this.onTap, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme, tablet = LayoutBreakpoint.isTablet(context);
    final n = list.comics.length, next = list.next;
    final from = next == null
        ? 0
        : math.max(0, math.min(list.comics.indexOf(next), n - (tablet ? 6 : 4)));
    final covers = list.comics.skip(from).take(tablet ? 6 : 4).toList();
    final line = n == 0
        ? 'Nothing in it yet'
        : [
            comicCount(n),
            if (next == null) 'all read' else if (list.read > 0) '${list.read} read',
          ].join(', ');
    return Semantics(
      container: true,
      button: true,
      label: [list.name, line, if (next != null) 'next is ${next.title}']
          .join(', '),
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: LookPress(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          foregroundDecoration:
              BoxDecoration(border: Border.all(color: s.ink, width: 3)),
          color: s.bg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (covers.isNotEmpty)
                LookShelf(
                  height: tablet ? 220 : 150,
                  lean: 18,
                  weights: [for (final _ in covers) 1],
                  pictures: [for (final c in covers) LookIssueCover(c.issue)],
                ),
              Container(
                decoration: BoxDecoration(
                    border: Border(
                        top: BorderSide(
                            color: s.ink, width: covers.isEmpty ? 0 : 3))),
                padding: const EdgeInsets.fromLTRB(15, 9, 10, 11),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.5,
                            child: LookHeading(list.name,
                                fontSize: 27, maxLines: 1)),
                        for (final text in [
                          line,
                          if (next != null) 'Next: ${next.title}',
                        ])
                          Text(text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 15, height: 1.32, color: s.t2)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 24, color: s.t2),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One list: a button that goes on with it, and its comics in order.
class LookReadingListPage extends ConsumerStatefulWidget {
  final String listId;
  const LookReadingListPage({super.key, required this.listId});

  @override
  ConsumerState<LookReadingListPage> createState() =>
      _LookReadingListPageState();
}

class _LookReadingListPageState extends ConsumerState<LookReadingListPage> {
  bool _editing = false;

  void _add() => showLookSheet<void>(
      context, (_) => LookComicPicker(listId: widget.listId));

  Future<void> _remove(ListedComic c) async {
    unawaited(HapticFeedback.mediumImpact());
    final messenger = ScaffoldMessenger.of(context);
    final undo = await ref
        .read(readingListActionsProvider)
        .remove(widget.listId, c.issue.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${c.title}'),
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ));
  }

  void _reorder(ReadingList l, int from, int to) {
    HapticFeedback.mediumImpact();
    final ids = [for (final c in l.comics) c.issue.id];
    final moved = ids.removeAt(from);
    ids.insert(to > from ? to - 1 : to, moved);
    ref.read(readingListActionsProvider).reorder(l.id, ids);
  }

  void _issueMenu(ListedComic c) {
    HapticFeedback.mediumImpact();
    showLookSheet<void>(
      context,
      (_) => LookIssueMenu(
          issue: c.issue,
          seriesId: c.series.id,
          seriesName: c.series.name,
          page: context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(readingListsProvider);
    final l = async.value?.where((l) => l.id == widget.listId).firstOrNull;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: l == null
          ? ListView(children: [
              const LookPageHead('Reading list'),
              if (!async.isLoading)
                const LookMessage(
                    title: 'This list is gone', line: 'It was deleted.'),
            ])
          : l.comics.isEmpty
              ? _empty(context, l)
              : _page(context, l),
    );
  }

  Widget _head(ReadingList l, {bool edit = true}) =>
      LookPageHead(l.name, actions: [
        if (edit)
          LookWord(_editing ? 'Done' : 'Edit',
              semanticLabel: _editing ? 'Done' : 'Edit ${l.name}',
              onTap: () => setState(() => _editing = !_editing)),
        LookIconButton(Icons.add_rounded,
            label: 'Add comics', size: 28, onTap: _add),
      ]);

  Widget _empty(BuildContext context, ReadingList l) => ListView(children: [
        _head(l, edit: false),
        Padding(
            padding: EdgeInsets.fromLTRB(
                lookMargin(context), 6, lookMargin(context), 0),
            child: LookBlank(4, height: 150)),
        LookMessage(
          title: 'Nothing in it yet',
          line: 'Add comics here, or hold a comic or a series and choose '
              'Add to a reading list.',
          actions: [
            LookButton(
                label: 'Add comics',
                colors: highlightStripe(ref),
                onTap: _add),
          ],
        ),
      ]);

  Widget _page(BuildContext context, ReadingList l) {
    final margin = lookMargin(context), s = context.scheme;
    final next = l.next, n = l.comics.length;
    final online = ref.watch(connectivityProvider);
    final here = ref.watch(onDeviceProvider).comicIds;
    bool opens(ListedComic c) => online || here.contains(c.issue.id);
    final go = next ?? l.comics.first;
    return CustomScrollView(slivers: [
      SliverToBoxAdapter(child: _head(l)),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
            margin, 0, margin, MediaQuery.paddingOf(context).bottom + 28),
        sliver: SliverMainAxisGroup(slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    next == null
                        ? '${comicCount(n)}, all read'
                        : '${l.read} of ${comicCount(n)} read',
                    style: TextStyle(fontSize: 16, color: s.t2)),
                const SizedBox(height: 14),
                if (!_editing)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: opens(go)
                        ? LookButton(
                            label: next == null
                                ? 'Read it again'
                                : '${go.issue.status == 'in_progress' ? 'Keep reading' : 'Read'} '
                                    '${go.title}',
                            colors: highlightStripe(ref),
                            onTap: () => openFromList(context, l, go))
                        : LookTag(
                            "Offline. The next one isn't on your "
                            '${LayoutBreakpoint.deviceNoun}.',
                            icon: Icons.cloud_off_rounded),
                  )
                else
                  const LookHeading('Drag to change the order', fontSize: 24),
                const SizedBox(height: 14),
                const LookRule(),
              ],
            ),
          ),
          if (_editing)
            SliverReorderableList(
              itemCount: n,
              onReorder: (from, to) => _reorder(l, from, to),
              proxyDecorator: lookLifted,
              itemBuilder: (context, i) => LookEditRow(
                key: ValueKey(l.comics[i].issue.id),
                index: i,
                name: l.comics[i].title,
                line: _state(l.comics[i].issue),
                picture: _thumb(l.comics[i]),
                onRemove: () => _remove(l.comics[i]),
              ),
            )
          else
            SliverList.builder(
              itemCount: n,
              itemBuilder: (context, i) => _row(l, i, opens(l.comics[i])),
            ),
          if (_editing)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 22),
                child: Column(children: [
                  const LookRule(),
                  LookRow('Rename this list',
                      icon: Icons.edit_outlined,
                      onTap: () => _rename(context, ref, l)),
                  LookRow('Delete this list',
                      icon: Icons.delete_outline_rounded, onTap: () async {
                    final nav = Navigator.of(context);
                    if (await _delete(context, ref, l)) nav.pop();
                  }),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }

  static String _state(SeriesIssue i) => switch (i.status) {
        'completed' => 'Read',
        'in_progress' => 'Page ${(i.currentPage ?? 0) + 1}'
            '${(i.totalPages ?? 0) > 0 ? ' of ${i.totalPages}' : ''}',
        _ => (i.totalPages ?? 0) > 0 ? '${i.totalPages} pages' : 'Unread',
      };

  Widget _thumb(ListedComic c) => SizedBox(
      width: 48,
      height: 73,
      child: InkFrame(child: SizedBox.expand(child: LookIssueCover(c.issue))));

  Widget _row(ReadingList l, int i, bool opens) {
    final c = l.comics[i], done = c.issue.status == 'completed';
    return GestureDetector(
      onLongPress: () => _issueMenu(c),
      child: Opacity(
        opacity: opens ? 1 : .5,
        child: LookRow(
          c.title,
          subtitle: opens
              ? _state(c.issue)
              : 'Not on this ${LayoutBreakpoint.deviceNoun}',
          onTap: opens ? () => openFromList(context, l, c) : null,
          leading: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 32,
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
            _thumb(c),
          ]),
          trailing: done
              ? Icon(Icons.check_rounded, size: 24, color: context.scheme.t2)
              : null,
        ),
      ),
    );
  }
}

/// Finds comics by series and number and ticks them into a list, as many as
/// wanted. What is locked, or being read privately, isn't found.
class LookComicPicker extends ConsumerStatefulWidget {
  final String listId;
  const LookComicPicker({super.key, required this.listId});

  @override
  ConsumerState<LookComicPicker> createState() => _LookComicPickerState();
}

class _LookComicPickerState extends ConsumerState<LookComicPicker> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  List<(String, SeriesIssue)>? _library;

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
    ref.read(mirrorDbProvider).allIssuesWithSeries().then((all) {
      if (mounted) {
        setState(() =>
            _library = [for (final i in all) (issueLabel(i).toLowerCase(), i)]);
      }
    });
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = ref.watch(hiddenSeriesProvider).ids;
    final private = ref.watch(privateReadingProvider).places;
    // Loaded, and without the locked series: what the Library shows.
    final open = {
      for (final m in ref.watch(mirrorLibraryProvider).value ?? const [])
        m.series.id,
    };
    final inList = {
      for (final c in ref
              .watch(readingListsProvider)
              .value
              ?.where((l) => l.id == widget.listId)
              .firstOrNull
              ?.comics ??
          const <ListedComic>[])
        c.issue.id,
    };
    final actions = ref.watch(readingListActionsProvider);
    final words = _query.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final hits = [
      for (final (label, i) in _library ?? const <(String, SeriesIssue)>[])
        if (words.every(label.contains) &&
            open.contains(i.seriesId) &&
            !hidden.contains(i.seriesId) &&
            !private.containsKey(i.id))
          i,
    ].take(200).toList();
    return LookSheet(
      title: 'Add comics',
      scrolls: true,
      child: SizedBox(
        height: math.max(260, MediaQuery.sizeOf(context).height * .5),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: LookField(
                controller: _query,
                focusNode: _focus,
                hint: 'Series and number',
                onChanged: (_) => setState(() {})),
          ),
          Expanded(
            child: hits.isEmpty && _library != null
                ? const LookMessage(
                    title: 'Nothing found', line: 'Try the series and a number.')
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                        20, 0, 20, MediaQuery.paddingOf(context).bottom + 14),
                    itemCount: hits.length,
                    itemBuilder: (context, i) {
                      final id = hits[i].id, on = inList.contains(id);
                      return LookRow(issueLabel(hits[i]),
                          leading: LookTick(on),
                          selected: on,
                          onTap: () => on
                              ? actions.remove(widget.listId, id)
                              : actions.add(widget.listId, id));
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
