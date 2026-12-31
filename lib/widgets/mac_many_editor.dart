import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/series.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'mac_details_editor.dart';
import 'mark_with_undo.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Edits the details of all of [series] at once, or of the one there is.
Future<void> editManySeries(BuildContext context, List<Series> series) async {
  final db = ProviderScope.containerOf(context, listen: false)
      .read(mirrorDbProvider);
  // What they have now: a field that is the same in all of them shows it.
  final details = [
    for (final s in series) ?await db.watchSeriesDetail(s.id).first,
  ];
  if (!context.mounted || details.isEmpty) return;
  if (details.length == 1) {
    await showSeriesEditor(context, details.single);
    return;
  }
  await showShopPanel<void>(context,
      width: 540, child: MacManyEditor(details));
}

/// One publisher, writer, artist or set of genres for many series, in one step
/// on the server and with one Undo.
class MacManyEditor extends ConsumerStatefulWidget {
  final List<SeriesDetail> series;
  const MacManyEditor(this.series, {super.key});

  @override
  ConsumerState<MacManyEditor> createState() => _MacManyEditorState();
}

class _MacManyEditorState extends ConsumerState<MacManyEditor> {
  /// What each field holds in every one of them; null where they differ.
  late final Map<String, String?> _was = {
    'publisher': _common((s) => s.publisher ?? ''),
    'writer': _common((s) => s.writer ?? ''),
    'penciller': _common((s) => s.penciller ?? ''),
    'genres': _common((s) => s.genres.join(', ')),
  };
  late final _text = {
    for (final MapEntry(:key, :value) in _was.entries)
      key: TextEditingController(text: value),
  };
  String? _error;
  bool _busy = false;

  String? _common(String Function(SeriesDetail) of) {
    final all = {for (final s in widget.series) of(s).trim()};
    return all.length == 1 ? all.single : null;
  }

  @override
  void dispose() {
    for (final t in _text.values) {
      t.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _changed => {
        for (final MapEntry(:key, :value) in _text.entries)
          if (value.text.trim() != (_was[key] ?? '')) key: value.text.trim(),
      };

  Future<void> _save() async {
    if (_busy) return;
    final changed = _changed;
    if (changed.isEmpty) return Navigator.pop(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    // They outlive this panel.
    final api = ref.read(apiClientProvider);
    final sync = ref.read(syncEngineProvider);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final int change;
    try {
      change = await api.patchManySeries([
        for (final s in widget.series) s.id,
      ], {
        ...changed,
        if (changed['genres'] case final g?)
          'genres': [
            for (final one in g.split(','))
              if (one.trim().isNotEmpty) one.trim(),
          ],
      });
    } catch (e) {
      if (!mounted) return;
      return setState(() {
        _busy = false;
        _error = e is ApiException && e.statusCode == 404
            ? 'This LCS server is too old for that. Nothing was changed.'
            : "That wasn't saved. ${apiErrorText(e)}";
      });
    }
    sync?.sync().ignore();
    if (mounted) Navigator.pop(context);
    sayDone(messenger, 'Changed ${widget.series.length} series.',
        undo: () async {
      try {
        await api.undoChange(change);
        sync?.sync().ignore();
      } catch (e) {
        debugPrint('undo: $e');
        sayDone(messenger, "Couldn't undo that. ${apiErrorText(e)}");
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    Widget field(String key, String text) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600, color: c.t2)),
            ),
            const SizedBox(height: 4),
            Semantics(
              label: text,
              child: ShopField(
                key: ValueKey('many-$key'),
                controller: _text[key]!,
                hint: _was[key] == null ? 'Not the same in all' : '',
                enabled: !_busy,
                autofocus: key == 'publisher',
                onSubmitted: (_) => _save(),
              ),
            ),
          ],
        );
    final names = [for (final s in widget.series.take(3)) s.name].join(', ');
    final more = widget.series.length - 3;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading('Edit ${widget.series.length} Series', size: 18),
          const SizedBox(height: 4),
          Text(more > 0 ? '$names and $more more' : names,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c.t2)),
          for (final (key, text) in const [
            ('publisher', 'Publisher'),
            ('writer', 'Writer'),
            ('penciller', 'Artist'),
            ('genres', 'Genres'),
          ]) ...[const SizedBox(height: 12), field(key, text)],
          const SizedBox(height: 14),
          Semantics(
            liveRegion: _error != null,
            child: Text(
                _error ??
                    'Only what you change here is changed, in all of them. '
                        'Undo is offered after, and in View, Recent Changes.',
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
            ShopButton('Cancel',
                height: 30,
                onPressed: _busy ? null : () => Navigator.pop(context)),
            const SizedBox(width: 8),
            ShopButton(_busy ? 'Saving…' : 'Save',
                primary: true, height: 30, onPressed: _busy ? null : _save),
          ]),
        ],
      ),
    );
  }
}
