import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import 'mac_details_editor.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Series without a publisher or a year, and comics without a number.
final missingDetailsProvider = FutureProvider.autoDispose<MissingDetails>(
    (ref) => ref.watch(apiClientProvider).fetchMissingDetails(),
    retry: (_, _) => null);

bool _open = false;

/// What the library doesn't say about its comics, each with its editor.
Future<void> openMacMissing(BuildContext context) async {
  if (_open) return;
  _open = true;
  try {
    await showShopPanel<void>(context, width: 520, child: const MacMissing());
  } finally {
    _open = false;
  }
}

typedef _Row = ({String id, String name, String under, String seriesId});

enum _Kind {
  publisher('No Publisher'),
  year('No Year'),
  number('No Number');

  final String title;
  const _Kind(this.title);
}

class MacMissing extends ConsumerStatefulWidget {
  const MacMissing({super.key});

  @override
  ConsumerState<MacMissing> createState() => _MacMissingState();
}

class _MacMissingState extends ConsumerState<MacMissing> {
  _Kind? _kind;
  String? _error;

  static List<_Row> _rows(MissingDetails m, _Kind kind) => switch (kind) {
        _Kind.number => [
            for (final n in m.number)
              (id: n.id, name: n.file, under: n.series, seriesId: n.seriesId),
          ],
        _ => [
            for (final s in kind == _Kind.year ? m.year : m.publisher)
              (id: s.id, name: s.name, under: '', seriesId: s.id),
          ],
      };

  /// Opens the editor with the cursor in the field that is empty.
  Future<void> _edit(_Row row, _Kind kind) async {
    final d =
        await ref.read(mirrorDbProvider).watchSeriesDetail(row.seriesId).first;
    if (!mounted) return;
    final issue = d?.issues.where((i) => i.id == row.id).firstOrNull;
    if (d == null || kind == _Kind.number && issue == null) {
      return setState(() => _error =
          "${row.name} isn't in this window's list yet. Try again in a moment.");
    }
    setState(() => _error = null);
    kind == _Kind.number
        ? await showIssueEditor(context, issue!, d.id, at: 'number')
        : await showSeriesEditor(context, d, at: kind.name);
    if (mounted) ref.invalidate(missingDetailsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    final missing = ref.watch(missingDetailsProvider);
    final m = missing.value;
    final kinds = [
      if (m != null)
        for (final k in _Kind.values)
          if (_rows(m, k).isNotEmpty) k,
    ];
    final kind = kinds.contains(_kind) ? _kind : kinds.firstOrNull;
    final rows = m == null || kind == null ? const <_Row>[] : _rows(m, kind);
    final error = missing.error;
    final line = _error ??
        (error is ApiException && error.statusCode == 404
            ? 'This LCS server is too old to list them.'
            : error != null
                ? "LCS couldn't list them. Close this and try again."
                : m == null
                    ? ''
                    : m.isEmpty
                        ? 'Nothing is missing: every series has a publisher '
                            'and a year, and every comic its number.'
                        : 'A match fills in most of this. The rest you can '
                            'type.');
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Missing Details', size: 20),
          const SizedBox(height: 10),
          Semantics(liveRegion: true, child: Text(line, style: quiet)),
          if (kinds.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final k in kinds)
                Semantics(
                  selected: k == kind,
                  child: ShopButton('${k.title}, ${_rows(m!, k).length}',
                      primary: k == kind,
                      onPressed: () => setState(() => _kind = k)),
                ),
            ]),
          ],
          const SizedBox(height: 12),
          Flexible(
            child: ListView.builder(
              key: ValueKey(kind),
              shrinkWrap: true,
              itemCount: rows.length,
              itemBuilder: (_, i) => Padding(
                key: ValueKey(rows[i].id),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(rows[i].name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                        if (rows[i].under.isNotEmpty)
                          Text(rows[i].under, style: quiet),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Semantics(
                    label: rows[i].name,
                    child: ShopButton('Edit…',
                        onPressed: () => _edit(rows[i], kind!)),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}
