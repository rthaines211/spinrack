import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../providers/mac_data_file_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import '../providers/library_provider.dart';
import 'data_file_problem.dart';
import 'mac_details_editor.dart';
import 'match_key_form.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// What to call [showMatchPanel] for a series with this status. 'manual' details
/// are typed in, not from a match.
String matchLabel(String? enrichmentStatus) =>
    const {'auto', 'confirmed'}.contains(enrichmentStatus)
        ? 'Change Match…'
        : 'Find a Match…';

/// Picks which published series [name] is, over the page it was opened from.
/// Without a ComicVine key or a matching data file it asks for a key first.
Future<void> showMatchPanel(BuildContext context,
        {required String seriesId,
        required String name,
        required int issueCount}) =>
    showShopPanel<void>(
      context,
      width: 720,
      child: _MatchPanel(seriesId: seriesId, name: name, issueCount: issueCount),
    );

/// Changes what a series is matched to, says so with an Undo, and refreshes
/// what shows it. [before] is what Undo goes back to: null for a series from
/// the Inbox. Throws when the change didn't happen.
Future<void> changeMatch(
  BuildContext context, {
  required String seriesId,
  required SeriesMatch? before,
  required Future<void> Function(ApiClient api) change,
  required String done,
}) async {
  // Both outlive the panel this is called from.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  await change(container.read(apiClientProvider));

  void refresh() {
    container.invalidate(reviewQueueProvider);
    container.invalidate(matchedByItselfProvider);
    container.invalidate(detailSourcesProvider(seriesId));
    container.read(syncEngineProvider)?.sync().ignore();
  }

  void say(String text, {VoidCallback? undo}) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      persist: false,
      duration: Duration(seconds: undo == null ? 4 : 10),
      action: undo == null
          ? null
          : SnackBarAction(label: 'Undo', onPressed: undo),
    ));

  say(done, undo: () async {
    final api = container.read(apiClientProvider);
    try {
      if (before?.match case final old?) {
        await api.pinReviewVolume(seriesId, old, replace: true);
      } else if (before?.state == 'skipped') {
        await api.dontMatchReview(seriesId);
      } else {
        await api.resetMatch(seriesId);
      }
    } catch (e) {
      say("Couldn't undo that. ${apiErrorText(e)}");
      return;
    }
    refresh();
  });
  refresh();
}

class _MatchPanel extends ConsumerStatefulWidget {
  final String seriesId, name;
  final int issueCount;
  const _MatchPanel(
      {required this.seriesId, required this.name, required this.issueCount});

  @override
  ConsumerState<_MatchPanel> createState() => _MatchPanelState();
}

class _MatchPanelState extends ConsumerState<_MatchPanel> {
  SeriesMatch? _now;
  String? _error;

  /// The server has nothing to match with: ask for a key, or say what's wrong
  /// with the matching data file.
  bool _askKey = false;

  @override
  void initState() {
    super.initState();
    _askKey = !ref.read(macMatchingProvider);
    if (!_askKey) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final m =
          await ref.read(apiClientProvider).fetchSeriesMatch(widget.seriesId);
      if (mounted) setState(() => _now = m);
    } catch (e) {
      final nothing = e is ApiException && e.statusCode == 412;
      if (nothing && mounted) {
        try {
          await ref.read(macDataFileProvider.future);
        } catch (_) {
          // Then it's about the key.
        }
      }
      if (!mounted) return;
      setState(() {
        if (nothing) {
          _askKey = true;
        } else {
          _error = apiErrorText(e);
        }
      });
    }
  }

  String _line(SeriesMatch m) => switch (m.state) {
        'matched' => m.auto
            ? 'LCS matched it to ${m.match!.label} by itself.'
            : 'Matched to ${m.match!.label}.',
        'unsure' => "LCS isn't sure which series this is.",
        'no_match' => 'LCS found no series for this.',
        'skipped' => 'You said this has no match.',
        'collection' => 'A folder of separate books.',
        _ => "LCS hasn't looked this up yet.",
      };

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final now = _now;
    final badFile = _askKey ? ref.watch(macDataFileProvider).value : null;
    // Another file, or none any more.
    ref.listen(macDataFileProvider, (_, next) {
      if (_askKey &&
          !next.isLoading &&
          next.hasValue &&
          next.value == null &&
          ref.read(macMatchingProvider) &&
          (ref.read(macServerProvider)?.isUp ?? false)) {
        setState(() => _askKey = false);
        _load();
      }
    });
    return SizedBox(
      height: _askKey ? null : 560,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ShopHeading(widget.name),
                      const SizedBox(height: 4),
                      Text(
                          badFile != null
                              ? "LCS can't look for its match."
                              : _askKey
                              ? 'Finding its match needs a free key.'
                              : now == null
                                  ? ''
                                  : _line(now),
                          style: TextStyle(fontSize: 13, color: c.t2)),
                    ]),
              ),
              const SizedBox(width: 12),
              ShopButton('Close', onPressed: () => Navigator.pop(context)),
            ]),
            const SizedBox(height: 14),
            if (badFile != null)
              DataFileProblem(badFile)
            else if (_askKey)
              MatchKeyForm(
                query: matchQuery(widget.name),
                onDone: () {
                  setState(() => _askKey = false);
                  _load();
                },
              )
            else if (_error case final e?)
              Expanded(child: _Problem(text: e, onRetry: _load))
            else if (now == null)
              const Expanded(child: _Working('Loading…'))
            else
              Expanded(
                child: MatchPicker(
                  seriesId: widget.seriesId,
                  name: widget.name,
                  issueCount: widget.issueCount,
                  now: now,
                  onChanged: () => Navigator.pop(context),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A search field over the series it could be, each with a cover, a year, a
/// publisher and how many issues it has. In the panel and in the Inbox.
class MatchPicker extends ConsumerStatefulWidget {
  final String seriesId, name;

  /// How many issues the library has of it; null when unknown.
  final int? issueCount;

  /// What it's matched to now, or null for a series from the Inbox.
  final SeriesMatch? now;

  /// What to offer before anyone searches; without any it searches by name.
  final List<VolumeHit> choices;

  /// A folder of separate books: "Keep Separate" confirms that.
  final bool isCollection;

  /// Called once a choice is saved.
  final VoidCallback? onChanged;

  /// The page's own, where number keys pick: the choices then show theirs, and
  /// it gets the keyboard back after a search.
  final FocusNode? keys;
  const MatchPicker({
    super.key,
    required this.seriesId,
    required this.name,
    this.issueCount,
    this.now,
    this.choices = const [],
    this.isCollection = false,
    this.onChanged,
    this.keys,
  });

  @override
  ConsumerState<MatchPicker> createState() => MatchPickerState();
}

class MatchPickerState extends ConsumerState<MatchPicker> {
  late final _words = TextEditingController(text: matchQuery(widget.name));
  List<VolumeHit>? _hits; // null while searching

  /// What ComicVine has beside the matching data file: null while asking.
  List<VolumeHit>? _online = const [];
  String? _onlineError;
  bool _searched = false;
  String? _error;
  int _seq = 0;

  /// The hit being saved, or '' for the other buttons.
  String? _saving;

  @override
  void initState() {
    super.initState();
    if (widget.choices.isEmpty) {
      _search();
    } else {
      _hits = widget.choices;
    }
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  // On Return or the button, not on every key: ComicVine allows about 200
  // lookups an hour.
  Future<void> _search() async {
    final seq = ++_seq;
    setState(() {
      _hits = null;
      _online = const [];
      _onlineError = null;
      _error = null;
      _searched = true;
    });
    List<VolumeHit> hits = const [];
    String? error;
    try {
      hits = await ref
          .read(apiClientProvider)
          .searchReviewVolumes(_words.text, seriesId: widget.seriesId);
    } catch (e) {
      error = apiErrorText(e);
    }
    if (!mounted || seq != _seq) return;
    final more = error == null && ref.read(macBothProvider);
    setState(() {
      _hits = hits;
      _error = error;
      if (more) _online = null;
    });
    if (more) await _searchOnline(seq, hits);
  }

  Future<void> _searchOnline(int seq, List<VolumeHit> have) async {
    List<VolumeHit> found = const [];
    String? error;
    try {
      found = await ref
          .read(apiClientProvider)
          .searchOnlineVolumes(_words.text, seriesId: widget.seriesId);
    } catch (e) {
      error = apiErrorText(e);
    }
    if (!mounted || seq != _seq) return;
    setState(() {
      _online = [
        for (final h in found)
          if (!have.any(h.isSame)) h,
      ];
      _onlineError = error;
    });
  }

  /// For a series no one lists: its details by hand.
  Future<void> _typeDetails() async {
    try {
      final detail =
          await ref.read(seriesDetailProvider(widget.seriesId).future);
      if (!mounted) return;
      if (await showSeriesEditor(context, detail) && mounted) {
        widget.onChanged?.call();
      }
    } catch (e) {
      if (mounted) setState(() => _error = "LCS couldn't open its details.");
    }
  }

  Future<void> _change(String what, String done,
      Future<void> Function(ApiClient api) change) async {
    if (_saving != null) return;
    setState(() {
      _saving = what;
      _error = null;
    });
    try {
      await changeMatch(context,
          seriesId: widget.seriesId,
          before: widget.now,
          change: change,
          done: done);
      if (!mounted) return;
      widget.onChanged?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is ApiException && e.statusCode == 400
          ? 'That series has none of the issues you have. Pick another.'
          : apiErrorText(e));
    }
    if (mounted) setState(() => _saving = null);
  }

  void _pick(VolumeHit h) => _change(
      '${h.source}:${h.volumeId}',
      '${widget.name} is matched to ${h.label}.',
      (api) => api.pinReviewVolume(widget.seriesId, h, replace: true));

  /// Picks the choice with this number, from 1, as they are on screen. False
  /// when there is none.
  bool pick(int number) {
    final all = [...?_hits, ...?_online];
    if (number < 1 || number > all.length) return false;
    _pick(all[number - 1]);
    return true;
  }

  void noMatch() => _change('', '${widget.name} has no match.',
      (api) => api.dontMatchReview(widget.seriesId));

  void keepSeparate() => _change(
      '',
      '${widget.name} stays a folder of separate books.',
      (api) => api.confirmReview(widget.seriesId));

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final hits = _hits;
    final busy = _saving != null;
    final online = _online;
    final quiet = TextStyle(fontSize: 12.5, height: 1.35, color: c.t2);
    Widget cards(List<VolumeHit> hits, double width, [int before = 0]) =>
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final (i, h) in hits.indexed)
            SizedBox(
              width: width,
              child: _HitCard(
                hit: h,
                number: widget.keys != null && before + i < 9
                    ? before + i + 1
                    : null,
                have: widget.issueCount,
                tall: hits.any((h) => h.description.isNotEmpty),
                current: h.isSame(widget.now?.match),
                saving: _saving == '${h.source}:${h.volumeId}',
                onPick: busy ? null : () => _pick(h),
              ),
            ),
        ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: grown(context, 30),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: ShopField(
                controller: _words,
                hint: 'Series name or ComicVine address',
                icon: Icons.search_rounded,
                enabled: !busy,
                onSubmitted: (_) {
                  widget.keys?.requestFocus();
                  _search();
                },
              ),
            ),
            const SizedBox(width: 8),
            ShopButton('Search',
                height: 30, onPressed: busy || hits == null ? null : _search),
            const SizedBox(width: 8),
            if (widget.isCollection) ...[
              ShopButton('Keep Separate',
                  height: 30,
                  onPressed: busy ? null : keepSeparate),
              const SizedBox(width: 8),
            ],
            if (widget.now?.state != 'skipped')
              ShopButton('No Match',
                  height: 30,
                  onPressed: busy ? null : noMatch),
          ]),
        ),
        if (_error case final e?) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(e,
                style: TextStyle(
                    fontSize: 13, color: Theme.of(context).colorScheme.error)),
          ),
        ],
        const SizedBox(height: 12),
        Expanded(
          child: hits == null
              ? const _Working('Searching…')
              : hits.isEmpty && online != null && online.isEmpty
                  ? _error != null
                      ? const SizedBox.shrink()
                      : Center(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(
                                _onlineError == null
                                    ? 'Nothing found. Try fewer words, or another '
                                        'spelling.'
                                    : 'Nothing in the matching data file. '
                                        '$_onlineError',
                                style: TextStyle(fontSize: 13, color: c.t2)),
                            const SizedBox(height: 12),
                            ShopButton('Type the Details…',
                                onPressed: busy ? null : _typeDetails),
                          ]),
                        )
                  : LayoutBuilder(builder: (context, box) {
                      final across = box.maxWidth >= 600 ? 2 : 1;
                      final width =
                          (box.maxWidth - (across - 1) * 12) / across;
                      return SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            cards(hits, width),
                            if (online == null ||
                                online.isNotEmpty ||
                                _onlineError != null) ...[
                              if (hits.isNotEmpty) const SizedBox(height: 16),
                              const ShopHeading('Newer, on ComicVine', size: 14),
                              const SizedBox(height: 8),
                              if (online == null || _onlineError != null)
                                Text(_onlineError ?? 'Searching…', style: quiet)
                              else
                                cards(online, width, hits.length),
                            ],
                          ],
                        ),
                      );
                    }),
        ),
        const SizedBox(height: 10),
        Text(
            '${!_searched && hits != null ? 'Not here? Search with other words. ' : ''}'
            "Your files, your place in each comic and details you typed in "
            "don't change.",
            style: quiet),
        if ([...?hits, ...?online].any((h) => h.source == 'comicvine')) ...[
          const SizedBox(height: 4),
          MatchCredit('https://comicvine.gamespot.com/',
              prefix: 'Series and covers from'),
        ],
      ],
    );
  }
}

class _HitCard extends ConsumerWidget {
  final VolumeHit hit;
  final int? have;
  final bool current, saving;

  /// With room for two lines of description.
  final bool tall;

  /// The key that picks it.
  final int? number;
  final VoidCallback? onPick;
  const _HitCard({
    this.number,
    required this.hit,
    required this.have,
    this.tall = false,
    required this.current,
    required this.saving,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final h = hit;
    final quiet = TextStyle(fontSize: 12.5, height: 1.35, color: c.t2);
    final fewer = have != null && h.issueCount > 0 && h.issueCount < have!;
    final facts = [
      [h.year, h.publisher].where((s) => s.isNotEmpty).join(', '),
      '${h.issueCount} ${h.issueCount == 1 ? 'issue' : 'issues'}'
          '${h.of > 0 ? ', ${h.fitLine}' : fewer ? ', and you have $have' : ''}',
    ].where((s) => s.isNotEmpty);
    final card = MergeSemantics(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // At the top, also in a card with room for a description.
            SizedBox(
                height: 104,
                child: ExcludeSemantics(
                    child: ShelfCover(width: 67, url: h.coverUrl))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h.name,
                      maxLines: h.alsoNamed.isEmpty ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: c.tx)),
                  if (h.alsoNamed.isNotEmpty)
                    Text('Also called ${h.alsoNamed}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: quiet.copyWith(color: c.tx)),
                  const SizedBox(height: 3),
                  for (final f in facts)
                    Text(f,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: quiet),
                  if (h.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(h.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: quiet.copyWith(color: c.tx)),
                  ],
                  const Spacer(),
                  Row(children: [
                    if (current)
                      Text('Your match now',
                          style: quiet.copyWith(
                              fontWeight: FontWeight.w600, color: c.accent))
                    else
                      ShopButton(saving ? 'Saving…' : 'Use This',
                          primary: h.likely, onPressed: onPick),
                    if (number != null && !current) ...[
                      const SizedBox(width: 8),
                      Tooltip(
                        message: 'Press $number to pick it',
                        excludeFromSemantics: true,
                        child: ExcludeSemantics(
                          child: Container(
                            width: 20,
                            height: 20,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: c.buttonBorder),
                            ),
                            child: Text('$number',
                                style: TextStyle(fontSize: 12, color: c.t2)),
                          ),
                        ),
                      ),
                    ],
                    if (h.source == 'gcd') ...[
                      const SizedBox(width: 8),
                      Text('GCD', style: quiet),
                    ],
                  ]),
                ],
              ),
            ),
          ]),
        );
    return ShopCard(
      padding: const EdgeInsets.all(10),
      child: SizedBox(
        height: grown(context, tall ? 142 : 104),
        child: h.url.isEmpty
            ? card
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: card),
                IconButton(
                  tooltip: 'See it on ${matchSiteName(h.url)}',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 24, height: 24),
                  icon: Icon(Icons.open_in_new_rounded,
                      size: 14,
                      color: c.t2,
                      semanticLabel:
                          'See ${h.label} on ${matchSiteName(h.url)}'),
                  onPressed: () =>
                      ref.read(macServerClientProvider).openUrl(h.url),
                ),
              ]),
      ),
    );
  }
}

/// Says who the details of a match are from, with a link to their page.
class MatchCredit extends ConsumerWidget {
  final String url, prefix;
  const MatchCredit(this.url, {super.key, this.prefix = 'Details from'});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Align(
        alignment: Alignment.centerLeft,
        child: ShopLink('$prefix ${matchSiteName(url)}',
            tooltip: 'Opens in your browser',
            onTap: () => ref.read(macServerClientProvider).openUrl(url)),
      );
}

class _Working extends ConsumerWidget {
  final String text;
  const _Working(this.text);

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
        child: Text(text,
            style: TextStyle(
                fontSize: 13, color: ShopColors.watch(ref, context).t2)),
      );
}

class _Problem extends ConsumerWidget {
  final String text;
  final VoidCallback onRetry;
  const _Problem({required this.text, required this.onRetry});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text,
              style: TextStyle(
                  fontSize: 13, color: ShopColors.watch(ref, context).tx)),
          const SizedBox(height: 12),
          ShopButton('Try Again', onPressed: onRetry),
        ]),
      );
}
