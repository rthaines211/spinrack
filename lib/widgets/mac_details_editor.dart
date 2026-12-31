import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/series.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/api_error.dart';
import 'metadata_edit_sheet.dart' show kFormatLabels, kIssueFormats;
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Edits what LCS says about a series, over the page it was opened from.
Future<void> showSeriesEditor(BuildContext context, SeriesDetail series) =>
    showShopPanel<void>(context,
        width: 540, child: MacDetailsEditor.series(series));

/// Edits what LCS says about one comic.
Future<void> showIssueEditor(BuildContext context, SeriesIssue issue) =>
    showShopPanel<void>(context,
        width: 540, child: MacDetailsEditor.issue(issue));

/// The Mac's Edit Details form. It saves to the server first and stays open,
/// with what was typed, when that fails; only what changed is sent, because
/// what is sent counts as typed and no scan or match changes it again.
class MacDetailsEditor extends ConsumerStatefulWidget {
  final SeriesDetail? series;
  final SeriesIssue? issue;
  const MacDetailsEditor.series(SeriesDetail this.series, {super.key})
      : issue = null;
  const MacDetailsEditor.issue(SeriesIssue this.issue, {super.key})
      : series = null;

  @override
  ConsumerState<MacDetailsEditor> createState() => _MacDetailsEditorState();
}

class _MacDetailsEditorState extends ConsumerState<MacDetailsEditor> {
  /// What each field holds when the form opens, by the server's name for it.
  late final Map<String, String> _was = switch ((widget.series, widget.issue)) {
    (final s?, _) => {
        'name': s.name,
        'publisher': s.publisher ?? '',
        'year': '${s.startYear ?? s.year ?? ''}',
        'writer': s.writer ?? '',
        'penciller': s.penciller ?? '',
        'genres': s.genres.join(', '),
        'description': s.description ?? '',
      },
    (_, final i) => {
        'title': i!.title ?? '',
        'number': i.number ?? '',
        'writer': i.writer ?? '',
        'penciller': i.penciller ?? '',
        'summary': i.summary ?? '',
      },
  };
  late final _text = {
    for (final MapEntry(:key, :value) in _was.entries)
      key: TextEditingController(text: value),
  };
  late final String _wasFormat = widget.issue?.format ?? '';
  late String _format = _wasFormat;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The fields that were changed, as they are now.
  Map<String, String> get _changed => {
        for (final MapEntry(:key, :value) in _text.entries)
          if (value.text.trim() != _was[key]!.trim()) key: value.text.trim(),
        if (_format != _wasFormat) 'format': _format,
      };

  static List<String> _genres(String text) => [
        for (final g in text.split(','))
          if (g.trim().isNotEmpty) g.trim(),
      ];

  Future<void> _save() async {
    if (_busy) return;
    final changed = _changed;
    if (changed.isEmpty) return Navigator.pop(context);
    if (changed['name'] == '') {
      return setState(() => _error = 'Type a name for the series.');
    }
    int? year;
    if (changed['year'] case final typed?) {
      year = typed.isEmpty ? 0 : int.tryParse(typed); // 0 = none
      if (year == null || year != 0 && (year < 1800 || year > 2200)) {
        return setState(() => _error = 'Type the year with four digits.');
      }
    }
    final fields = <String, dynamic>{
      ...changed,
      'year': ?year,
      if (changed['genres'] case final g?) 'genres': _genres(g),
    };
    setState(() {
      _busy = true;
      _error = null;
    });
    // They outlive this panel.
    final api = ref.read(apiClientProvider);
    final db = ref.read(mirrorDbProvider);
    final sync = ref.read(syncEngineProvider);
    try {
      if (widget.series case final s?) {
        await api.patchSeriesMetadata(s.id, fields);
      } else {
        await api.patchComicMetadata(widget.issue!.id, fields);
      }
    } catch (e) {
      if (!mounted) return;
      return setState(() {
        _busy = false;
        _error = "That wasn't saved. ${_sentence(apiErrorText(e))}";
      });
    }
    // Shown at once; the sync then brings it as the server keeps it.
    try {
      if (widget.series case final s?) {
        await db.updateSeriesPayloadLocal(
            s.id, {...fields, 'start_year': ?year});
      } else {
        final i = widget.issue!;
        await db.updateIssuePayloadLocal(i.id, {
          ...fields,
          // Where an annual's number is.
          if (i.movable && changed.containsKey('number'))
            'annual_number': changed['number'],
        });
      }
    } catch (_) {
      // Saved all the same.
    }
    sync?.sync().ignore();
    if (!mounted) return;
    setState(() => _busy = false);
    Navigator.pop(context);
  }

  static String _sentence(String s) =>
      s.isEmpty || s.endsWith('.') ? s : '$s.';

  Future<void> _close() async {
    if (_busy) return;
    if (_changed.isNotEmpty &&
        !await confirmShop(context,
            title: 'Close without saving?',
            body: 'What you changed here is lost.',
            action: "Don't Save")) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final issue = widget.issue;
    final label = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.t2);

    Widget labelled(String text, Widget child) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Text(text, style: label)),
            const SizedBox(height: 4),
            child,
          ],
        );
    Widget field(String key, String text,
            {String hint = '', int lines = 1, bool first = false}) =>
        labelled(
          text,
          Semantics(
            label: text,
            child: ShopField(
              key: ValueKey('details-$key'),
              controller: _text[key]!,
              hint: hint,
              enabled: !_busy,
              autofocus: first,
              maxLines: lines,
              formatters: key == 'year'
                  ? [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ]
                  : null,
              onSubmitted: lines > 1 ? null : (_) => _save(),
            ),
          ),
        );
    Widget pair(Widget left, Widget right, {int flex = 1}) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: flex, child: left),
            const SizedBox(width: 14),
            Expanded(child: right),
          ],
        );

    final rows = issue == null
        ? [
            field('name', 'Name', first: true),
            pair(field('publisher', 'Publisher'), field('year', 'Year'), flex: 3),
            pair(field('writer', 'Writer'), field('penciller', 'Artist')),
            field('genres', 'Genres', hint: 'Horror, Fantasy'),
            field('description', 'Description', lines: 5),
          ]
        : [
            field('title', 'Title', first: true),
            pair(
              field('number', 'Number'),
              labelled(
                'Format',
                ShopPopup<String>(
                  label: kFormatLabels[_format] ?? (_format.isEmpty ? 'Not set' : _format),
                  semanticLabel: 'Format',
                  items: [
                    const ShopMenuItem('', 'Not set'),
                    for (final f in kIssueFormats)
                      ShopMenuItem(f, kFormatLabels[f]!),
                  ],
                  checked: {_format},
                  onSelected: (f) => setState(() => _format = f),
                ),
              ),
            ),
            pair(field('writer', 'Writer'), field('penciller', 'Artist')),
            field('summary', 'Summary', lines: 5),
          ];
    return PopScope(
      canPop: false, // Esc and a click outside ask first
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ShopHeading('Edit Details', size: 18),
            const SizedBox(height: 4),
            Text(
                issue?.name ??
                    'For the whole series. Each comic has its own details too.',
                style: TextStyle(fontSize: 13, color: c.t2)),
            for (final row in rows) ...[const SizedBox(height: 12), row],
            const SizedBox(height: 14),
            Semantics(
              liveRegion: _error != null,
              child: Text(
                  _error ??
                      "What you change stays as you typed it, also after a scan "
                          "or a new match. Your comic files aren't changed.",
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      fontWeight: _error == null ? null : FontWeight.w600,
                      color: _error == null
                          ? c.t2
                          : Theme.of(context).colorScheme.error)),
            ),
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              ShopButton('Cancel', height: 30, onPressed: _busy ? null : _close),
              const SizedBox(width: 8),
              ShopButton(_busy ? 'Saving…' : 'Save',
                  primary: true, height: 30, onPressed: _busy ? null : _save),
            ]),
          ],
        ),
      ),
    );
  }
}
