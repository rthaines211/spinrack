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
/// Whether anything was saved.
/// [at] is the field that gets the cursor.
Future<bool> showSeriesEditor(BuildContext context, SeriesDetail series,
        {String at = 'name'}) async =>
    await showShopPanel<bool>(context,
        width: 540, child: MacDetailsEditor.series(series, at: at)) ??
    false;

/// Edits what LCS says about one comic of the series [seriesId].
Future<void> showIssueEditor(
        BuildContext context, SeriesIssue issue, String seriesId,
        {String at = 'title'}) =>
    showShopPanel<void>(context,
        width: 540, child: MacDetailsEditor.issue(issue, seriesId, at: at));

/// The people of a comic besides its writer and artist.
const _morePeople = {
  'colorist': 'Colorist',
  'inker': 'Inker',
  'letterer': 'Letterer',
  'cover_artist': 'Cover artist',
  'editor': 'Editor',
};

/// The Mac's Edit Details form. It saves to the server first and stays open,
/// with what was typed, when that fails; only what changed is sent, because
/// what is sent counts as typed and no scan or match changes it again.
class MacDetailsEditor extends ConsumerStatefulWidget {
  final SeriesDetail? series;
  final SeriesIssue? issue;
  final String seriesId, at;
  MacDetailsEditor.series(SeriesDetail this.series,
      {super.key, this.at = 'name'})
      : issue = null,
        seriesId = series.id;
  const MacDetailsEditor.issue(SeriesIssue this.issue, this.seriesId,
      {super.key, this.at = 'title'})
      : series = null;

  @override
  ConsumerState<MacDetailsEditor> createState() => _MacDetailsEditorState();
}

class _MacDetailsEditorState extends ConsumerState<MacDetailsEditor> {
  /// What each field holds when the form opens, by the server's name for it.
  late final Map<String, String> _was = _valuesOf(widget.series, widget.issue);

  static Map<String, String> _valuesOf(SeriesDetail? series, SeriesIssue? issue) =>
      switch ((series, issue)) {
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
  late String _wasFormat = widget.issue?.format ?? '';
  late String _format = _wasFormat;
  String? _error;
  bool _busy = false;

  /// The fields someone typed before, and whether there is a match to hand
  /// them back to.
  Set<String> _typed = {};
  bool _matched = false;

  /// What a field held before it was handed back, to undo that.
  final _before = <String, String>{};
  bool _handedBack = false;

  /// The server keeps a cover date and more people for a comic; an older one
  /// doesn't, and the form then leaves them out.
  bool _hasMore = false;

  @override
  void initState() {
    super.initState();
    _loadTyped();
    if (widget.issue != null) _loadPeople();
  }

  Future<void> _loadPeople() async {
    final Map<String, String> people;
    try {
      people = await ref.read(apiClientProvider).fetchPeople(widget.issue!.id);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      final more = {
        'cover_date': widget.issue!.coverDate ?? '',
        for (final key in _morePeople.keys) key: people[key] ?? '',
      };
      _was.addAll(more);
      _text.addAll({
        for (final MapEntry(:key, :value) in more.entries)
          key: TextEditingController(text: value),
      });
      _hasMore = true;
    });
  }

  Future<void> _loadTyped() async {
    try {
      final s = await ref
          .read(apiClientProvider)
          .fetchDetailSources(widget.seriesId);
      if (!mounted) return;
      setState(() {
        _typed = {
          ...widget.issue == null
              ? s.typed
              : s.typedIssues[widget.issue!.id] ?? const [],
        };
        _matched = s.isMatched;
      });
    } catch (_) {
      // Then nothing is marked.
    }
  }

  void _put(String key, String value) {
    if (key == 'format') {
      _format = value;
    } else {
      _text[key]!.text = value;
    }
  }

  /// Takes back what was typed in [key], and shows what the match or the file
  /// says instead. What was typed in the other fields stays.
  Future<void> _handBack(String key) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(apiClientProvider);
    final sync = ref.read(syncEngineProvider);
    final issue = widget.issue;
    try {
      await api.handBackDetail(key,
          seriesId: widget.seriesId, comicId: issue?.id);
      _handedBack = true;
      _typed.remove(key);
      sync?.sync().ignore();
      final now = await api.fetchSeriesDetail(widget.seriesId);
      final person = _morePeople.containsKey(key)
          ? (await api.fetchPeople(issue!.id))[key] ?? ''
          : null;
      if (!mounted) return;
      final comic = issue == null
          ? null
          : now.issues.where((i) => i.id == issue.id).firstOrNull;
      setState(() {
        _busy = false;
        if (issue != null && comic == null) return;
        final value = key == 'format'
            ? comic?.format ?? ''
            : key == 'cover_date'
            ? comic?.coverDate ?? ''
            : person ?? _valuesOf(comic == null ? now : null, comic)[key]!;
        _before[key] = key == 'format' ? _wasFormat : _was[key]!;
        key == 'format' ? _wasFormat = value : _was[key] = value;
        _put(key, value);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = !_typed.contains(key)
            ? "That's done, but LCS couldn't show it here. Close this to see it."
            : "That wasn't changed. ${_sentence(apiErrorText(e))}";
      });
    }
  }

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
    if (changed.isEmpty) return Navigator.pop(context, _handedBack);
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
    Navigator.pop(context, true);
  }

  static String _sentence(String s) =>
      s.isEmpty || s.endsWith('.') ? s : '$s.';

  Future<void> _close() async {
    if (_busy) return;
    if (_changed.isNotEmpty &&
        !await confirmShop(context,
            title: 'Close without saving?',
            body: 'What you changed here is lost.',
            action: "Don't Save",
            danger: true,
            onReturn: false)) {
      return;
    }
    if (mounted) Navigator.pop(context, _handedBack);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final issue = widget.issue;
    final label = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.t2);

    // Typed: say so, and offer what the match says.
    Widget? mark(String key, String text) => _typed.contains(key)
        ? ShopLink(_matched ? "Use the match's own" : "Use the file's own",
            tooltip: 'You typed the ${text.toLowerCase()}',
            onTap: () => _handBack(key))
        : _before.containsKey(key)
            ? ShopLink('Undo',
                tooltip: 'Put back what you had typed; Save keeps it',
                onTap: () => setState(() => _put(key, _before.remove(key)!)))
            : null;
    Widget labelled(String key, String text, Widget child) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ExcludeSemantics(child: Text(text, style: label)),
                if (_typed.contains(key))
                  Text('Typed', style: label.copyWith(color: c.tx)),
                ?mark(key, text),
              ],
            ),
            const SizedBox(height: 4),
            child,
          ],
        );
    Widget field(String key, String text,
            {String hint = '', int lines = 1}) =>
        labelled(
          key,
          text,
          Semantics(
            label: text,
            child: ShopField(
              key: ValueKey('details-$key'),
              controller: _text[key]!,
              hint: hint,
              enabled: !_busy,
              autofocus: key == widget.at,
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
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(flex: flex, child: left),
            const SizedBox(width: 14),
            Expanded(child: right),
          ],
        );

    final rows = issue == null
        ? [
            field('name', 'Name'),
            pair(field('publisher', 'Publisher'), field('year', 'Year'), flex: 3),
            pair(field('writer', 'Writer'), field('penciller', 'Artist')),
            field('genres', 'Genres', hint: 'Horror, Fantasy'),
            field('description', 'Description', lines: 5),
          ]
        : [
            field('title', 'Title'),
            pair(
              field('number', 'Number'),
              labelled(
                'format',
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
            if (_hasMore) ...[
              pair(field('inker', 'Inker'), field('colorist', 'Colorist')),
              pair(field('letterer', 'Letterer'),
                  field('cover_artist', 'Cover artist')),
              pair(field('editor', 'Editor'),
                  field('cover_date', 'Cover date', hint: '2012-03-14')),
            ],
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
