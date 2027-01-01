import 'dart:io';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../providers/mac_data_file_provider.dart';
import '../providers/library_provider.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_lookups_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../providers/source_provider.dart';
import '../services/api_error.dart';
import '../services/library_search.dart' show foldText;
import 'accept_likely.dart';
import 'data_file_problem.dart';
import 'issues_table.dart';
import 'mac_changes.dart';
import 'mark_with_undo.dart';
import 'match_key_form.dart';
import 'match_picker.dart';
import 'shop_parts.dart';

/// The Mac's Inbox: the series LCS isn't sure about in a list on the left, and
/// what the chosen one could be on the right. Deciding takes it off the list
/// and opens the next. The keyboard can do it all: the arrows go through the
/// list, a number picks that choice, 0 is No Match and S is Keep Separate.
class MacInbox extends ConsumerStatefulWidget {
  const MacInbox({super.key});

  @override
  ConsumerState<MacInbox> createState() => _MacInboxState();
}

enum _View {
  inbox('Inbox'),
  matched('Matched by LCS'),
  aside('Set Aside');

  final String title;
  const _View(this.title);
}

class _MacInboxState extends ConsumerState<MacInbox> {
  String? _id;

  /// Where the chosen one stood, so the one after it is next.
  int _at = 0;

  /// What shows: the Inbox, or one of its other lists.
  _View _view = _View.inbox;

  /// Has the keyboard while nobody types.
  final _keys = FocusNode(debugLabel: 'Inbox', skipTraversal: true);
  final _find = TextEditingController();
  final _findFocus = FocusNode();
  final _scroll = ScrollController();

  /// Decided, and gone from the list before the server's new one is here: a
  /// second key must not decide the same series.
  final _decided = <String>{};

  @override
  void dispose() {
    _keys.dispose();
    _find.dispose();
    _findFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// What waits, the quick ones first: where one choice is clearly ahead, then
  /// where a person has to choose, then where nothing was found.
  List<ReviewItem> _waiting(ReviewQueueState st) {
    final by = <int, List<ReviewItem>>{};
    for (final i in st.items) {
      if (_decided.contains(i.seriesId)) continue;
      final rank = i.likely || (i.choices.firstOrNull?.likely ?? false)
          ? 0
          : i.choices.isNotEmpty || i.isCollection
              ? 1
              : 2;
      (by[rank] ??= []).add(i);
    }
    return [...?by[0], ...?by[1], ...?by[2]];
  }

  /// The ones the search leaves.
  List<ReviewItem> _listed(List<ReviewItem> waiting) {
    final q = foldText(_find.text);
    return q.isEmpty
        ? waiting
        : [
            for (final i in waiting)
              if (foldText(i.name).contains(q) ||
                  foldText(i.name, joined: true).contains(q))
                i,
          ];
  }

  void _clearFind() => setState(_find.clear);

  void _choose(ReviewItem item) {
    setState(() => _id = item.seriesId);
    _keys.requestFocus();
    _showChosen();
  }

  void _showChosen() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _id == null) return;
        final row = _IdKey(_id!).currentContext;
        if (row == null || !row.mounted) return;
        for (final edge in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          Scrollable.ensureVisible(row, alignmentPolicy: edge);
        }
      });

  void _onDecided(String id) {
    if (!mounted) return;
    setState(() => _decided.add(id));
    _keys.requestFocus();
    _showChosen();
    final st = ref.read(reviewQueueProvider).value;
    final next =
        st == null ? null : _listed(_waiting(st)).elementAtOrNull(_at);
    if (next != null) _say(next);
  }

  /// VoiceOver doesn't follow a list that moves by itself.
  void _say(ReviewItem i) => SemanticsService.sendAnnouncement(
      View.of(context), '${i.name}, ${_rowLine(i)}', TextDirection.ltr);

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final st = ref.read(reviewQueueProvider).value;
    final board = HardwareKeyboard.instance;
    if (e is KeyUpEvent ||
        st == null ||
        st.problem == 'key' ||
        _view != _View.inbox ||
        ref.read(navigationProvider) != NavDestination.review ||
        board.isMetaPressed ||
        board.isControlPressed ||
        board.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = e.logicalKey;
    final typing = FocusManager.instance.primaryFocus?.context
            ?.findAncestorStateOfType<EditableTextState>() !=
        null;
    if (typing) {
      final leaves = key == LogicalKeyboardKey.escape ||
          key == LogicalKeyboardKey.arrowDown && _findFocus.hasFocus;
      if (!leaves) return KeyEventResult.ignored;
      if (key == LogicalKeyboardKey.escape && _findFocus.hasFocus) _clearFind();
      _keys.requestFocus();
      _showChosen();
      return KeyEventResult.handled;
    }
    final items = _listed(_waiting(st));
    final step = key == LogicalKeyboardKey.arrowDown
        ? 1
        : key == LogicalKeyboardKey.arrowUp
            ? -1
            : 0;
    if (step != 0) {
      final to = items.indexWhere((i) => i.seriesId == _id) + step;
      if (to >= 0 && to < items.length) {
        _choose(items[to]);
        _say(items[to]);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _find.text.isNotEmpty) {
      _clearFind();
      _showChosen();
      return KeyEventResult.handled;
    }
    final picker = _id == null ? null : _IdKey<MatchPickerState>(_id!).currentState;
    if (picker == null || e is! KeyDownEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.keyS && picker.widget.isCollection) {
      picker.keepSeparate();
      return KeyEventResult.handled;
    }
    final number = int.tryParse(e.character ?? '');
    if (number == null) return KeyEventResult.ignored;
    if (number == 0) {
      picker.noMatch();
    } else {
      picker.pick(number);
    }
    return KeyEventResult.handled;
  }

  void _reload() =>
      ref.read(reviewQueueProvider.notifier).reload().catchError((_) {});

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    // The shell keeps this mounted; refetch whenever it's opened.
    ref.listen(navigationProvider, (prev, next) {
      if (next == NavDestination.review &&
          prev != next &&
          !ref.read(reviewQueueProvider).isLoading) {
        _reload();
        ref.invalidate(matchedByItselfProvider);
        if (_view != _View.inbox) setState(() => _view = _View.inbox);
      }
      if (next == NavDestination.review && prev != next) {
        if (_find.text.isNotEmpty) _clearFind();
        // Once the page shows.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _keys.requestFocus();
        });
      }
    });
    ref.listen(reviewQueueProvider, (_, next) {
      if (_decided.isNotEmpty && next.hasValue && !next.isLoading && !next.hasError) {
        setState(_decided.clear);
      }
    });
    final queue = ref.watch(reviewQueueProvider);
    final st = queue.value;
    final badFile = ref.watch(macDataFileProvider).value;
    ref.listen(macDataFileProvider, (prev, next) {
      if (prev?.value != null && next.value == null && !next.isLoading) {
        ref.invalidate(reviewQueueProvider);
      }
    });
    final likely = [...?st?.items.where((i) => i.likely && i.hasGuess)];
    return Focus(
      focusNode: _keys,
      includeSemantics: false,
      onKeyEvent: _onKey,
      child: ColoredBox(
      color: c.bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShopHeading(_view.title, size: 21),
                      const SizedBox(height: 4),
                      Text(
                        switch (_view) {
                          _View.matched => 'LCS picked these by itself. Look '
                              'at the cover and the year.',
                          _View.aside => 'You said these have no match. '
                              'Return one to look at it again.',
                          _View.inbox => st == null ? '' : _summary(st),
                        },
                        style:
                            TextStyle(fontSize: 13, height: 1.35, color: c.t2),
                      ),
                    ]),
              ),
              // One is as quick to accept in the list.
              if (likely.length > 1 && _view == _View.inbox) ...[
                const SizedBox(width: 12),
                ShopButton('Accept ${likely.length} Likely Matches…',
                    onPressed: () => showAcceptLikely(context, likely)),
              ],
              const SizedBox(width: 12),
              if (_view != _View.inbox)
                ShopButton('Back to Inbox',
                    onPressed: () => setState(() => _view = _View.inbox))
              else
                ShopButton('Matched by LCS',
                    onPressed: () => setState(() => _view = _View.matched)),
            ]),
            if (_view == _View.inbox) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 16, runSpacing: 4, children: [
                if (st != null && st.setAside > 0)
                  ShopLink('Set aside, ${st.setAside}', onTap: () {
                    ref.invalidate(setAsideProvider);
                    setState(() => _view = _View.aside);
                  }),
                ShopLink('Recent changes', onTap: () => openMacChanges(context)),
              ]),
            ],
            const SizedBox(height: 16),
            Expanded(
              child: _view == _View.matched
                  ? const _MatchedList()
                  : _view == _View.aside
                  ? const _SetAsideList()
                  : st?.problem == 'key'
                  ? _OnCard(
                      child: MatchKeyForm(
                        query: matchQuery(st!.items.firstOrNull?.name ?? ''),
                        refused: true,
                        onDone: () => ref.invalidate(reviewQueueProvider),
                      ),
                    )
                  : st != null
                      ? _list(st, c)
                      : queue.hasError && badFile != null
                          ? _OnCard(child: DataFileProblem(badFile))
                          : queue.hasError
                          ? Center(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(apiErrorText(queue.error!),
                                        style: TextStyle(
                                            fontSize: 13, color: c.tx)),
                                    const SizedBox(height: 12),
                                    ShopButton('Try Again',
                                        onPressed: () => ref
                                            .invalidate(reviewQueueProvider)),
                                  ]),
                            )
                          : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
      ),
    );
  }

  String _summary(ReviewQueueState st) {
    final n = _waiting(st).length;
    final run = ref.watch(matchingNowProvider).value ?? st.matching;
    if (run != null) {
      return [
        'Matched ${run.done} of ${run.total} series.',
        if (n > 0) '$n ${n == 1 ? 'needs' : 'need'} you so far.',
      ].join(' ');
    }
    final waiting = st.waiting == 0
        ? ''
        : ' ${_lookingUp(st.waiting)}';
    return switch (n) {
          0 => st.waiting == 0
              ? "Every series has been decided. New ones LCS isn't sure about "
                  'come here.'
              : 'Nothing to decide yet.',
          1 => '1 series needs you to pick its match.',
          _ => '$n series need you to pick their match.',
        } +
        waiting;
  }

  /// How the lookups are getting on, and what holds them up.
  String _lookingUp(int waiting) {
    final l = ref.watch(macLookupsProvider);
    final at = l?.continuesAt;
    final again = at == null
        ? 'LCS tries again by itself.'
        : at.isAfter(clock.now())
            ? 'LCS tries again at about '
                '${TimeOfDay.fromDateTime(at).format(context)}.'
            : 'LCS tries again in a moment.';
    final left = '$waiting more ${waiting == 1 ? 'is' : 'are'} still to be '
        'looked up.';
    return switch (l?.problem) {
      'limit' => "This hour's ComicVine lookups are used up. $again $left",
      'down' => "ComicVine can't be reached right now. $again $left",
      _ => 'LCS is still looking up $waiting more; ComicVine allows '
          'about 200 lookups an hour.',
    };
  }

  Widget _list(ReviewQueueState st, ShopColors c) {
    final waiting = _waiting(st);
    if (waiting.isEmpty) return const SizedBox.shrink();
    final items = _listed(waiting);
    final quiet = TextStyle(fontSize: 12.5, height: 1.35, color: c.t2);
    Widget side(Widget list) => SizedBox(
          width: 236,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (waiting.length > 20 || _find.text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 12, bottom: 8),
                    child: SizedBox(
                      height: 30,
                      child: ShopField(
                        controller: _find,
                        focusNode: _findFocus,
                        hint: 'Search the Inbox',
                        semanticLabel: 'Search the Inbox',
                        icon: Icons.search_rounded,
                        onChanged: (_) => setState(() => _at = 0),
                        onSubmitted: (_) => _keys.requestFocus(),
                      ),
                    ),
                  ),
                Expanded(child: list),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text('Keys: ↑ ↓ to move, 1 to 9 to pick, 0 for No Match',
                      semanticsLabel: 'Keys: up and down arrows to move, 1 to '
                          '9 to pick, 0 for No Match',
                      style: quiet),
                ),
              ]),
        );
    if (items.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: side(Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Nothing in the Inbox has that in its name.', style: quiet),
            const SizedBox(height: 8),
            ShopLink('Clear the search', onTap: () {
              _clearFind();
              _keys.requestFocus();
            }),
          ]),
        )),
      );
    }
    var at = items.indexWhere((i) => i.seriesId == _id);
    if (at < 0) at = _at.clamp(0, items.length - 1);
    final item = items[at];
    _id = item.seriesId;
    _at = at;
    final series = ref
        .watch(allSeriesProvider)
        .where((s) => s.id == item.seriesId)
        .firstOrNull;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      side(ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.only(right: 12),
        itemCount: items.length,
        itemBuilder: (_, i) => _InboxRow(
          key: _IdKey(items[i].seriesId),
          item: items[i],
          selected: i == at,
          onTap: () => _choose(items[i]),
        ),
      )),
      const SizedBox(width: 12),
      Expanded(
        child: _OnCard(
          // With large text in a small window, what is beside the list scrolls.
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: SizedBox(
                height: math.max(box.maxHeight, grown(context, 400)),
                child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShopHeading(item.name),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (series != null)
                              series.issueCount == 1
                                  ? 'You have 1 issue.'
                                  : 'You have ${series.issueCount} issues.',
                            if (item.parentName.isNotEmpty)
                              'They show inside ${item.parentName}.'
                            else if (item.isCollection)
                              'It looks like a folder of separate books.'
                            else
                              'Which series is it?',
                          ].join(' '),
                          style: TextStyle(fontSize: 13, color: c.t2),
                        ),
                        if (item.reason.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(item.reason,
                              style: TextStyle(fontSize: 13, color: c.t2)),
                        ],
                        _Files(item.seriesId),
                      ]),
                ),
                const SizedBox(width: 12),
                ShopButton(
                    item.parentName.isEmpty
                        ? 'Open Series'
                        : 'Open ${item.parentName}', onPressed: () {
                  showSeries(ref);
                  ref.read(desktopSeriesProvider.notifier).open(
                      item.parentId.isEmpty ? item.seriesId : item.parentId);
                }),
              ]),
              const SizedBox(height: 14),
              Expanded(
                child: MatchPicker(
                  key: _IdKey<MatchPickerState>(item.seriesId),
                  keys: _keys,
                  onChanged: () => _onDecided(item.seriesId),
                  seriesId: item.seriesId,
                  name: item.name,
                  issueCount: series?.issueCount,
                  choices: item.choices,
                  isCollection: item.isCollection,
                ),
              ),
            ],
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Finds what a series has on screen, by its id.
class _IdKey<T extends State> extends GlobalKey<T> {
  final String id;
  const _IdKey(this.id) : super.constructor();

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType && (other as _IdKey).id == id;

  @override
  int get hashCode => Object.hash(runtimeType, id);
}

/// What the list says of a series under its name.
String _rowLine(ReviewItem item) => item.parentName.isNotEmpty
    ? 'Inside ${item.parentName}'
    : item.isCollection
        ? 'Separate books?'
        : item.candidates.length > 1
            ? '${item.candidates.length} possible'
            : item.hasGuess
                ? 'A guess to check'
                : item.reason.isNotEmpty
                    ? "Couldn't be looked up"
                    : 'Nothing found';

/// The first of a series' files by name, to tell what it is. A click shows the
/// file in Finder.
class _Files extends ConsumerWidget {
  final String seriesId;
  const _Files(this.seriesId);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(seriesDetailProvider(seriesId)).value;
    if (d == null || d.issues.isEmpty) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    final here = d.folderPath.isNotEmpty &&
        ref.watch(activeSourceProvider).baseUrl.startsWith('http://127.0.0.1:');
    final more = d.issues.length - 3;
    final quiet = TextStyle(fontSize: 13, height: 1.35, color: c.t2);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final i in d.issues.take(3))
          here
              ? ShopLink(i.name,
                  tooltip: 'Show in Finder',
                  onTap: () => ref
                      .read(macServerClientProvider)
                      .revealInFinder(issuePath(d.folderPath, i)))
              : Text(i.name, style: quiet),
        if (more > 0)
          Text('and $more more ${more == 1 ? 'file' : 'files'}', style: quiet),
      ]),
    );
  }
}

/// The series LCS matched by itself: someone's own beside what it was matched
/// to, with a way to change it.
class _MatchedList extends ConsumerWidget {
  const _MatchedList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final list = ref.watch(matchedByItselfProvider);
    if (list.hasError) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(apiErrorText(list.error!),
              style: TextStyle(fontSize: 13, color: c.tx)),
          const SizedBox(height: 12),
          ShopButton('Try Again',
              onPressed: () => ref.invalidate(matchedByItselfProvider)),
        ]),
      );
    }
    final items = list.value;
    if (items == null) return const SizedBox.shrink();
    if (items.isEmpty) {
      return Center(
        child: Text('Nothing yet.', style: TextStyle(fontSize: 13, color: c.t2)),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (_, i) =>
          _MatchedRow(items[i], key: ValueKey(items[i].seriesId)),
    );
  }
}

/// The series someone said have no match, each with the way back.
class _SetAsideList extends ConsumerStatefulWidget {
  const _SetAsideList();

  @override
  ConsumerState<_SetAsideList> createState() => _SetAsideListState();
}

class _SetAsideListState extends ConsumerState<_SetAsideList> {
  String? _busy;

  Future<void> _return(SetAsideItem item) async {
    if (_busy != null) return;
    setState(() => _busy = item.seriesId);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final sync = ref.read(syncEngineProvider);
    try {
      await ref.read(apiClientProvider).resetMatch(item.seriesId);
      sayDone(messenger, '${item.name} is in the Inbox again.');
    } catch (e) {
      sayDone(messenger, "That didn't work. ${apiErrorText(e)}");
    }
    sync?.sync().ignore();
    if (!mounted) return;
    ref.invalidate(setAsideProvider);
    ref.read(reviewQueueProvider.notifier).reload().ignore();
    setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final source = ref.watch(activeSourceProvider);
    final covers = ref.watch(coversDirProvider);
    final list = ref.watch(setAsideProvider);
    final quiet = TextStyle(fontSize: 13, color: c.t2);
    final items = list.value;
    if (list.hasError || items == null || items.isEmpty) {
      return Center(
        child: Text(
            list.hasError
                ? apiErrorText(list.error!)
                : items == null
                    ? ''
                    : 'Nothing is set aside.',
            style: quiet),
      );
    }
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (_, i) {
        final item = items[i];
        return Padding(
          key: ValueKey(item.seriesId),
          padding: const EdgeInsets.only(bottom: 8, right: 12),
          child: ShopCard(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              ShelfCover(
                width: 40,
                file: covers == null
                    ? null
                    : FileImage(File(p.join(covers, '${item.seriesId}.jpg'))),
                url: item.localCoverUrl.isEmpty
                    ? ''
                    : '${source.baseUrl}${item.localCoverUrl}',
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: c.tx)),
                      const SizedBox(height: 2),
                      Text(
                          [
                            if (item.year > 0) '${item.year}',
                            '${item.issueCount} '
                                '${item.issueCount == 1 ? 'issue' : 'issues'}',
                          ].join(', '),
                          style: quiet),
                    ]),
              ),
              const SizedBox(width: 12),
              Semantics(
                label: item.name,
                child: ShopButton('Return to Inbox',
                    onPressed: _busy == null ? () => _return(item) : null),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class _MatchedRow extends ConsumerWidget {
  final MatchedItem item;
  const _MatchedRow(this.item, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final source = ref.watch(activeSourceProvider);
    final covers = ref.watch(coversDirProvider);
    final m = item.match;
    final year = item.year == 0 ? '' : '${item.year}';
    // What to look at first.
    final other = year.isNotEmpty && m.year.isNotEmpty && year != m.year;
    String count(int n) => '$n ${n == 1 ? 'issue' : 'issues'}';
    Widget side(Widget cover, String who, String name, String year,
            List<String> rest) =>
        Expanded(
          child: MergeSemantics(
            child: Row(children: [
              ExcludeSemantics(child: cover),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(who, style: TextStyle(fontSize: 12, color: c.t2)),
                      Text(name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: c.tx)),
                      if (year.isNotEmpty)
                        Text(year,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight:
                                    other ? FontWeight.w700 : FontWeight.w400,
                                color: other ? c.tx : c.t2)),
                      Text(rest.where((s) => s.isNotEmpty).join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.t2)),
                    ]),
              ),
            ]),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 12),
      child: ShopCard(
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          side(
              ShelfCover(
                width: 52,
                file: covers == null
                    ? null
                    : FileImage(File(p.join(covers, '${item.seriesId}.jpg'))),
                url: item.localCoverUrl.isEmpty
                    ? ''
                    : '${source.baseUrl}${item.localCoverUrl}',
              ),
              'Yours',
              item.name,
              year,
              [
                count(item.issueCount),
                if (item.parentName.isNotEmpty) 'inside ${item.parentName}',
              ]),
          const SizedBox(width: 12),
          side(ShelfCover(width: 52, url: m.coverUrl), 'Match', m.name, m.year,
              [m.publisher, if (m.issueCount > 0) count(m.issueCount)]),
          const SizedBox(width: 12),
          Semantics(
            label: 'Change the match of ${item.name}',
            button: true,
            excludeSemantics: true,
            onTap: () => _change(context),
            child: ShopButton('Change…', onPressed: () => _change(context)),
          ),
        ]),
      ),
    );
  }

  void _change(BuildContext context) => showMatchPanel(context,
      seriesId: item.seriesId, name: item.name, issueCount: item.issueCount);
}

class _OnCard extends StatelessWidget {
  final Widget child;
  const _OnCard({required this.child});

  @override
  Widget build(BuildContext context) =>
      ShopCard(padding: const EdgeInsets.all(16), child: child);
}

/// A series waiting in the Inbox.
class _InboxRow extends ConsumerWidget {
  final ReviewItem item;
  final bool selected;
  final VoidCallback onTap;
  const _InboxRow(
      {super.key,
      required this.item,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final source = ref.watch(activeSourceProvider);
    final covers = ref.watch(coversDirProvider);
    return Semantics(
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: selected ? c.well : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            focusColor: c.accent.withValues(alpha: 0.25),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                SizedBox(
                  height: shelfCoverHeight(34),
                  child: ShelfCover(
                    width: 34,
                    file: covers == null
                        ? null
                        : FileImage(File(p.join(covers, '${item.seriesId}.jpg'))),
                    url: item.localCoverUrl.isEmpty
                        ? ''
                        : '${source.baseUrl}${item.localCoverUrl}',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.25,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                        const SizedBox(height: 2),
                        Text(_rowLine(item),
                            style: TextStyle(fontSize: 12, color: c.t2)),
                      ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
