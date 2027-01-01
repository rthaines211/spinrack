import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../models/series.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'mark_with_undo.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Picks which published issue the comic [issue] is, for one its number doesn't
/// settle: from the series' match, or from another series.
Future<void> showPickIssue(
        BuildContext context, SeriesIssue issue, String seriesId) =>
    showShopPanel<void>(context,
        width: 560, child: _PickIssue(issue: issue, seriesId: seriesId));

class _PickIssue extends ConsumerStatefulWidget {
  final SeriesIssue issue;
  final String seriesId;
  const _PickIssue({required this.issue, required this.seriesId});

  @override
  ConsumerState<_PickIssue> createState() => _PickIssueState();
}

class _PickIssueState extends ConsumerState<_PickIssue> {
  double get _rowHeight => grown(context, 36);
  final _words = TextEditingController();
  ScrollController _scroll = ScrollController();
  IssueChoices? _choices;

  /// The series a search found, instead of the issues.
  List<VolumeHit>? _series;
  String? _error;
  bool _busy = true, _saving = false;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _words.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _ask(Future<void> Function(ApiClient api, bool Function() late)
      what) async {
    final seq = ++_seq;
    bool late() => !mounted || seq != _seq;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await what(ref.read(apiClientProvider), late);
    } catch (e) {
      if (!late()) _error = apiErrorText(e);
    }
    if (!late()) setState(() => _busy = false);
  }

  Future<void> _load({String? volume, String? address}) =>
      _ask((api, late) async {
        final c = await api.fetchIssueChoices(widget.issue.id,
            volume: volume, address: address);
        if (late()) return;
        _choices = c;
        _series = null;
        // A long run opens at the comic's own number.
        final at = c.issues.indexWhere(_isLikely);
        _scroll.dispose();
        _scroll = ScrollController(
            initialScrollOffset: at < 4 ? 0 : (at - 3) * _rowHeight);
      });

  Future<void> _search() {
    final words = _words.text.trim();
    if (words.isEmpty) return Future.value();
    if (words.contains('comicvine') || RegExp(r'^40[05]0-\d+$').hasMatch(words)) {
      return _load(address: words);
    }
    return _ask((api, late) async {
      final found = await api.searchReviewVolumes(words);
      if (late()) return;
      _series = [
        for (final h in found)
          if (h.source == 'comicvine') h,
      ];
    });
  }

  bool _isLikely(VolumeIssue i) {
    final c = _choices!;
    if (c.suggest > 0) return i.id == c.suggest;
    if (c.issueId > 0) return i.id == c.issueId;
    return i.number == (widget.issue.number ?? '');
  }

  String get _name => widget.issue.displayName;

  /// Saves [pick], null for what LCS finds by itself, and says so with Undo.
  Future<void> _save(({int volume, int issue})? pick, String done) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    // These outlive the panel.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final id = widget.issue.id, seriesId = widget.seriesId;
    final was = _was;
    Future<void> set(({int volume, int issue})? to) async {
      final api = container.read(apiClientProvider);
      if (to == null) {
        await api.unpickIssue(id);
      } else {
        await api.pickIssue(id, volumeId: to.volume, issueId: to.issue);
      }
      container.invalidate(detailSourcesProvider(seriesId));
      container.read(syncEngineProvider)?.sync().ignore();
    }

    try {
      await set(pick);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = apiErrorText(e);
        });
      }
      return;
    }
    sayDone(messenger, done, undo: () async {
      try {
        await set(was);
      } catch (e) {
        sayDone(messenger, "Couldn't undo that. ${apiErrorText(e)}");
      }
    });
    if (mounted) Navigator.pop(context);
  }

  /// What someone picked before, for Undo; null when no one did.
  ({int volume, int issue})? get _was => _choices?.picked;

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.35, color: c.t2);
    final choices = _choices;
    final series = _series;
    final off = _busy || _saving;
    final Widget body;
    if (_busy) {
      body = Center(child: Text('Loading…', style: quiet));
    } else if (series != null) {
      body = series.isEmpty
          ? Center(
              child: Text('Nothing found. Try fewer words, or another spelling.',
                  style: quiet))
          : ListView.builder(
              itemExtent: _rowHeight,
              itemCount: series.length,
              itemBuilder: (_, i) => _Row(
                text: series[i].label,
                end: [
                  series[i].publisher,
                  '${series[i].issueCount} '
                      '${series[i].issueCount == 1 ? 'issue' : 'issues'}',
                ].where((s) => s.isNotEmpty).join(', '),
                hint: 'Shows its issues',
                onTap: () => _load(volume: series[i].volumeId),
              ),
            );
    } else if (choices == null || choices.issues.isEmpty) {
      body = Center(
          child: Text(
              _error != null
                  ? ''
                  : choices?.volume == null
                      ? 'Search for the series this comic is in.'
                      : 'ComicVine lists no issues of ${choices!.volume!.label}.',
              style: quiet));
    } else {
      body = ListView.builder(
        controller: _scroll,
        itemExtent: _rowHeight,
        itemCount: choices.issues.length,
        itemBuilder: (_, i) {
          final issue = choices.issues[i];
          final now = issue.id == choices.issueId;
          return _Row(
            text: issue.label,
            end: now ? 'Now' : issue.month,
            marked: now || issue.id == choices.suggest,
            hint: 'Picks this issue',
            onTap: _saving
                ? null
                : () => _save(
                    (
                      volume: int.tryParse(choices.volume?.volumeId ?? '') ?? 0,
                      issue: issue.id
                    ),
                    '$_name is ${choices.volume?.name ?? ''} ${issue.label}.'),
          );
        },
      );
    }
    return SizedBox(
      height: 520,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ShopHeading('Which issue is this?'),
                      const SizedBox(height: 4),
                      Text(widget.issue.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: quiet),
                    ]),
              ),
              const SizedBox(width: 12),
              ShopButton('Close', onPressed: () => Navigator.pop(context)),
            ]),
            const SizedBox(height: 14),
            SizedBox(
              height: grown(context, 30),
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ShopField(
                        controller: _words,
                        hint: 'Another series, or a ComicVine address',
                        icon: Icons.search_rounded,
                        enabled: !_saving,
                        onSubmitted: (_) => _search(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ShopButton('Search',
                        height: 30, onPressed: off ? null : _search),
                  ]),
            ),
            if (_error case final e?) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(e,
                    style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.error)),
              ),
            ],
            const SizedBox(height: 12),
            if (!_busy && series == null && choices?.volume != null) ...[
              Text('Issues of ${choices!.volume!.label}',
                  style: quiet.copyWith(
                      fontWeight: FontWeight.w600, color: c.tx)),
              const SizedBox(height: 6),
            ],
            Expanded(
                child: Material(type: MaterialType.transparency, child: body)),
            const SizedBox(height: 12),
            Row(children: [
              ShopButton('None of These',
                  onPressed: off || choices == null
                      ? null
                      : () => _save((volume: 0, issue: 0),
                          '$_name has no match of its own now.')),
              if (choices?.picked != null) ...[
                const SizedBox(width: 8),
                ShopButton('Let LCS Choose',
                    onPressed: off
                        ? null
                        : () => _save(
                            null, 'LCS chooses the issue of $_name again.')),
              ],
              const SizedBox(width: 12),
              Expanded(
                child: Text("Your file and details you typed in don't change.",
                    textAlign: TextAlign.end, style: quiet),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  final String text, end, hint;
  final bool marked;
  final VoidCallback? onTap;
  const _Row(
      {required this.text,
      required this.end,
      required this.hint,
      this.marked = false,
      required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      container: true,
      button: true,
      selected: marked,
      label: [text, end, hint].where((s) => s.isNotEmpty).join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        focusColor: c.accent.withValues(alpha: 0.25),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: marked
              ? BoxDecoration(
                  color: c.well, borderRadius: BorderRadius.circular(6))
              : null,
          child: Row(children: [
            Expanded(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: marked ? FontWeight.w700 : FontWeight.w500,
                      color: c.tx)),
            ),
            const SizedBox(width: 12),
            Text(end, style: TextStyle(fontSize: 12.5, color: c.t2)),
          ]),
        ),
      ),
    );
  }
}
