import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/series.dart';
import '../providers/mirror_provider.dart';
import 'issues_table.dart' show issuePages, issueStatusLabel;
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// A look at issue [at] of [issues] without opening it, as Finder's Quick Look:
/// its cover, how long it is and what it's about. Space or Esc closes it, the
/// arrows go on to the next one, up and down by a shelf of [across].
/// [onShow] hears which one is showing, so that the page can keep up.
Future<void> showIssuePreview(
        BuildContext context, List<SeriesIssue> issues, int at,
        {required void Function(SeriesIssue) onShow,
        void Function(SeriesIssue)? onOpen,
        int across = 1}) =>
    showShopDialog<void>(
      context,
      plain: true,
      builder: (_) => _Preview(
          issues: issues,
          at: at,
          across: across,
          onShow: onShow,
          onOpen: onOpen),
    );

class _Preview extends ConsumerStatefulWidget {
  final List<SeriesIssue> issues;
  final int at, across;
  final void Function(SeriesIssue) onShow;
  final void Function(SeriesIssue)? onOpen;
  const _Preview(
      {required this.issues,
      required this.at,
      required this.across,
      required this.onShow,
      required this.onOpen});

  @override
  ConsumerState<_Preview> createState() => _PreviewState();
}

class _PreviewState extends ConsumerState<_Preview> {
  late int _at = widget.at;

  SeriesIssue get _issue => widget.issues[_at];

  static String _title(SeriesIssue i) => i.enrichedDisplayTitle ?? i.displayName;

  static List<String> _facts(SeriesIssue i) => [
        if (issuePages(i) case final n?) n == 1 ? '1 page' : '$n pages',
        issueStatusLabel(i),
        if (i.coverDate?.isNotEmpty ?? false) i.coverDate!,
      ];

  void _step(int by) {
    final to = _at + by;
    if (to < 0 || to >= widget.issues.length) return;
    setState(() => _at = to);
    widget.onShow(_issue);
    // The keyboard stays where it is, so nothing else would say it.
    if (SemanticsBinding.instance.semanticsEnabled) {
      SemanticsService.sendAnnouncement(
          View.of(context),
          [_title(_issue), ..._facts(_issue)].join(', '),
          Directionality.of(context));
    }
  }

  void _close() => Navigator.pop(context);

  void _open() {
    final issue = _issue;
    _close();
    widget.onOpen?.call(issue);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final i = _issue;
    final story = (i.summary ?? '').trim();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _close,
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _step(widget.across),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _step(-widget.across),
        if (widget.onOpen != null)
          const SingleActivator(LogicalKeyboardKey.enter): _open,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: c.card,
          insetPadding: const EdgeInsets.all(24),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700, maxHeight: 560),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 6,
                    child: Semantics(
                      image: true,
                      label: 'Cover of ${_title(i)}',
                      child: ShelfCover(
                          key: ValueKey('preview-${i.id}'),
                          upTo: 360,
                          url: ref.watch(issueCoverUrlProvider(i.id))),
                    ),
                  ),
                  const SizedBox(width: 22),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShopHeading(_title(i), size: 20),
                        const SizedBox(height: 6),
                        Text(_facts(i).join(' · '),
                            style: TextStyle(fontSize: 13, color: c.t2)),
                        const SizedBox(height: 14),
                        Expanded(
                          child: SingleChildScrollView(
                            key: ValueKey('story-${i.id}'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    story.isEmpty
                                        ? 'No story text for this one.'
                                        : story,
                                    style: TextStyle(
                                        fontSize: 13.5,
                                        height: 1.45,
                                        color: story.isEmpty ? c.t2 : c.tx)),
                                for (final (label, names) in [
                                  ('Characters', i.characters),
                                  ('Teams', i.teams),
                                ])
                                  if (names.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: Text('$label: ${names.join(', ')}',
                                          style: TextStyle(
                                              fontSize: 13,
                                              height: 1.4,
                                              color: c.t2)),
                                    ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          if (widget.onOpen != null)
                            ShopButton('Read', primary: true, onPressed: _open),
                          ShopButton('Previous',
                              onPressed: _at == 0 ? null : () => _step(-1)),
                          ShopButton('Next',
                              onPressed: _at == widget.issues.length - 1
                                  ? null
                                  : () => _step(1)),
                          ShopButton('Close', onPressed: _close),
                        ]),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
