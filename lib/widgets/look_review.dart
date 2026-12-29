import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../models/review_item.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import 'look_controls.dart';
import 'look_library.dart' show LookField, lookCoverShape, lookMargin;
import 'look_motion.dart';
import 'look_parts.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;
import 'missing_issue_slot.dart' show DashedFramePainter;

/// Look D's Review matches: your comic beside the server's guess, and one big
/// button when they are the same. `ReviewScreen` loads the queue and acts.

/// "Two Ravens, 2024, 5 issues".
String lookVolumeLine(String publisher, String year, int issues) => [
      if (publisher.isNotEmpty) publisher,
      if (year.isNotEmpty) year,
      if (issues > 0) issues == 1 ? '1 issue' : '$issues issues',
    ].join(', ');

class LookReviewPage extends ConsumerWidget {
  final AsyncValue<ReviewQueueState> queue;

  /// What went wrong, in the server's words.
  final String Function(Object error) errorText;
  final Future<void> Function() onRefresh;
  final VoidCallback onRight, onSearch, onSkip, onDontMatch;

  const LookReviewPage(
      {super.key,
      required this.queue,
      required this.errorText,
      required this.onRefresh,
      required this.onRight,
      required this.onSearch,
      required this.onSkip,
      required this.onDontMatch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = queue.value, item = st?.current;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: RefreshIndicator(
        color: context.scheme.tx,
        backgroundColor: context.scheme.bg,
        onRefresh: onRefresh,
        child: LayoutBuilder(
          builder: (context, box) => ListView(
            padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 24),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              LookPageHead('Review matches', actions: [
                if (st != null && item != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('${st.cursor + 1} of ${st.items.length}',
                        style: TextStyle(
                            fontSize: 15.5, color: context.scheme.t2)),
                  ),
              ]),
              if (st == null)
                queue.hasError
                    ? LookMessage(
                        title: 'No answer',
                        line: '${errorText(queue.error!)}.',
                        actions: [
                          LookPlainButton('Try again', onTap: onRefresh)
                        ],
                      )
                    : Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: lookMargin(context)),
                        child: LookPulse(child: LookBlank(2, height: 260)))
              else if (item == null)
                LookMessage(
                  title: 'All caught up',
                  line: 'Every series on your server is matched.',
                  actions: [
                    LookButton(
                        label: 'Back to Library',
                        colors: highlightStripe(ref),
                        onTap: () {
                          if (Navigator.canPop(context)) {
                            Navigator.popUntil(context, (r) => r.isFirst);
                          }
                          ref
                              .read(navigationProvider.notifier)
                              .go(NavDestination.library);
                        }),
                  ],
                )
              else
                // The next one comes in from the right.
                LookEnter(
                  key: ValueKey(item.seriesId),
                  from: const Offset(30, 0),
                  child: _deck(context, ref, item, st.busy, box),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deck(BuildContext context, WidgetRef ref, ReviewItem item, bool busy,
      BoxConstraints box) {
    final margin = lookMargin(context);
    final beside = box.maxWidth >= 800 && box.maxWidth > box.maxHeight;
    // Whole covers, but never so big that the button is out of reach.
    final cover = math.min(
        beside ? (box.maxWidth * .56 - margin) / 2 - 8 : (box.maxWidth - margin * 2 - 14) / 2,
        (box.maxHeight * (beside ? .68 : .46)) / lookCoverShape);
    final base = ref.watch(apiClientProvider).baseUrl;
    final hasRight = item.hasGuess || item.isCollection;
    final covers = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: cover,
          child: _Side(
            what: 'Yours',
            name: item.name,
            line: '',
            picture: item.localCoverUrl.isEmpty
                ? const LookPicture('')
                : LookPicture('$base${item.localCoverUrl}'),
          ),
        ),
        const SizedBox(width: 14),
        SizedBox(
          width: cover,
          child: _Side(
            what: 'Best guess',
            name: item.hasGuess
                ? item.guessName
                : item.isCollection
                    ? 'A collection'
                    : 'No guess',
            line: item.hasGuess
                ? lookVolumeLine(
                    item.guessPublisher, item.guessYear, item.guessIssueCount)
                : item.isCollection
                    ? 'Several series in one folder'
                    : 'Search for it',
            picture: item.hasGuess ? LookPicture(item.guessCoverUrl) : null,
            word: item.isCollection ? 'Collection' : '?',
          ),
        ),
      ],
    );
    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // With nothing to say "right" to, searching is the way on.
        hasRight
            ? LookButton(
                label: 'Right',
                semanticLabel: 'Right, they are the same series',
                icon: Icons.check_rounded,
                busy: busy,
                colors: highlightStripe(ref),
                onTap: onRight)
            : LookButton(
                label: 'Search',
                icon: Icons.search_rounded,
                busy: busy,
                colors: highlightStripe(ref),
                onTap: onSearch),
        const SizedBox(height: 10),
        Row(children: [
          if (hasRight) ...[
            Expanded(
                child: LookPlainButton('Search',
                    icon: Icons.search_rounded, onTap: busy ? null : onSearch)),
            const SizedBox(width: 10),
          ],
          Expanded(
              child: LookPlainButton('Skip',
                  icon: Icons.skip_next_rounded, onTap: busy ? null : onSkip)),
        ]),
        const SizedBox(height: 8),
        Center(
          child: Opacity(
            opacity: busy ? .45 : 1,
            child: LookWord('Don’t match this one',
                onTap: busy ? () {} : onDontMatch),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 0, margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              hasRight && !item.isCollection
                  ? 'Is this the same series?'
                  : item.isCollection
                      ? 'Is this a collection of several series?'
                      : 'The server doesn’t know this one.',
              style: TextStyle(
                  fontSize: 16.5, height: 1.35, color: context.scheme.tx)),
          const SizedBox(height: 12),
          if (beside)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                covers,
                const SizedBox(width: 32),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 25),
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: actions),
                  ),
                ),
              ],
            )
          else ...[
            covers,
            const SizedBox(height: 16),
            ConstrainedBox(
                constraints: BoxConstraints(maxWidth: cover * 2 + 14),
                child: actions),
          ],
        ],
      ),
    );
  }
}

/// One of the two: what it is, its cover, name and facts.
class _Side extends StatelessWidget {
  final String what, name, line, word;

  /// Null shows [word] in an empty frame.
  final Widget? picture;
  const _Side(
      {required this.what,
      required this.name,
      required this.line,
      this.word = '',
      required this.picture});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(what,
              style: TextStyle(
                  fontSize: 14.5,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: s.t2)),
          const SizedBox(height: 6),
          AspectRatio(
            aspectRatio: 1 / lookCoverShape,
            child: picture != null
                ? InkFrame(child: SizedBox.expand(child: picture))
                : CustomPaint(
                    painter: DashedFramePainter(color: s.t3),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(word,
                              textScaler: TextScaler.noScaling,
                              style: lookDisplayStyle(word,
                                  fontSize: word.length == 1 ? 72 : 30,
                                  color: s.t2)),
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Text(name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 16.5,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: s.tx)),
          if (line.isNotEmpty)
            Text(line,
                style: TextStyle(fontSize: 14, height: 1.35, color: s.t2)),
        ],
      ),
    );
  }
}

/// Finds the right volume by name. Pops with the one picked.
class LookVolumeSearch extends ConsumerStatefulWidget {
  final String query;
  const LookVolumeSearch(this.query, {super.key});

  @override
  ConsumerState<LookVolumeSearch> createState() => _LookVolumeSearchState();
}

class _LookVolumeSearchState extends ConsumerState<LookVolumeSearch> {
  late final _query = TextEditingController(text: widget.query);
  final _focus = FocusNode();
  Timer? _wait;

  /// Null while it looks.
  List<VolumeHit>? _hits;
  bool _failed = false, _gcd = false;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final asked = ++_asked;
    if (_hits != null) setState(() => _hits = null);
    var hits = const <VolumeHit>[];
    var failed = false;
    try {
      hits = await ref.read(apiClientProvider).searchReviewVolumes(_query.text);
    } catch (_) {
      failed = true;
    }
    if (mounted && asked == _asked) {
      setState(() {
        _hits = hits;
        _failed = failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hits = _hits;
    final gcd = [...?hits?.where((h) => h.source == 'gcd')];
    final cv = [...?hits?.where((h) => h.source != 'gcd')];
    final both = gcd.isNotEmpty && cv.isNotEmpty;
    final shown = !both ? hits : (_gcd ? gcd : cv);
    return LookSheet(
      title: 'Search volumes',
      scrolls: true,
      child: SizedBox(
        height: math.max(280, MediaQuery.sizeOf(context).height * .6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: LookField(
                  controller: _query,
                  focusNode: _focus,
                  hint: 'Series name',
                  onChanged: (_) {
                    _wait?.cancel();
                    _wait = Timer(const Duration(milliseconds: 300), _search);
                  }),
            ),
            if (both)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: LookSegments<bool>(
                  options: [
                    (false, 'Comic Vine, ${cv.length}'),
                    (true, 'GCD, ${gcd.length}'),
                  ],
                  value: _gcd,
                  onChanged: (v) => setState(() => _gcd = v),
                ),
              ),
            Expanded(
              child: shown == null
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      child: LookPulse(
                          child: LookBlank(1, height: double.infinity)))
                  : shown.isEmpty
                      ? SingleChildScrollView(
                          child: LookMessage(
                              title: _failed ? 'No answer' : 'Nothing found',
                              line: _failed
                                  ? 'The server didn’t reply. Change the name '
                                      'to try again.'
                                  : 'Try a shorter name, or without the year.'),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(20, 0, 20,
                              MediaQuery.paddingOf(context).bottom + 14),
                          itemCount: shown.length,
                          itemBuilder: (context, i) =>
                              _hit(context, shown[i], both: both),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hit(BuildContext context, VolumeHit hit, {required bool both}) =>
      LookRow(
        hit.name,
        subtitle: [
          lookVolumeLine(hit.publisher, hit.year, hit.issueCount),
          if (!both && hit.source == 'gcd') 'GCD',
        ].where((p) => p.isNotEmpty).join(', '),
        leading: SizedBox(
            width: 44,
            height: 68,
            child: InkFrame(child: LookPicture(hit.coverUrl))),
        // The whole line picks; this says so.
        trailing: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
                border: Border.all(color: context.scheme.ink, width: 2)),
            child: Text('Pick',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.scheme.tx)),
          ),
        ),
        onTap: () => Navigator.pop(context, hit),
      );
}
