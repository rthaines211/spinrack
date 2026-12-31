import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/review_item.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

bool _open = false;

/// The last changes to matches, and to the details of several series at once,
/// each with Undo.
Future<void> openMacChanges(BuildContext context) async {
  if (_open) return;
  _open = true;
  try {
    await showShopPanel<void>(context, width: 560, child: const MacChanges());
  } finally {
    _open = false;
  }
}

class MacChanges extends ConsumerStatefulWidget {
  const MacChanges({super.key});

  @override
  ConsumerState<MacChanges> createState() => _MacChangesState();
}

class _MacChangesState extends ConsumerState<MacChanges> {
  bool _busy = false;
  String? _said;

  Future<void> _undo(LibraryChange change) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _said = null;
    });
    final sync = ref.read(syncEngineProvider);
    try {
      await ref.read(apiClientProvider).undoChange(change.id);
      _said = change.isDetails
          ? '${change.title} are as they were.'
          : '${change.title} is as it was.';
    } catch (e) {
      _said = "That wasn't undone. ${apiErrorText(e)}";
    }
    sync?.sync().ignore();
    if (!mounted) return;
    ref.invalidate(changesProvider);
    ref.invalidate(reviewQueueProvider);
    ref.invalidate(matchedByItselfProvider);
    setState(() => _busy = false);
  }

  /// "14:05" for today, else the day.
  String _when(DateTime at) {
    final now = clock.now(), l = MaterialLocalizations.of(context);
    return DateUtils.isSameDay(at, now)
        ? TimeOfDay.fromDateTime(at).format(context)
        : l.formatShortMonthDay(at);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 12.5, height: 1.4, color: c.t2);
    final changes = ref.watch(changesProvider);
    final list = changes.value ?? const <LibraryChange>[];
    final error = changes.error;
    final line = _said ??
        (error is ApiException && error.statusCode == 404
            ? 'This LCS server is too old to keep them.'
            : error != null
                ? "LCS couldn't list them. Close this and try again."
                : changes.isLoading && list.isEmpty
                    ? ''
                    : list.isEmpty
                        ? 'Nothing yet. Each match that is made or changed '
                            'comes here.'
                        : 'The last matches made, by you and by LCS, and '
                            'details changed for several series at once.');
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Recent Changes', size: 20),
          const SizedBox(height: 10),
          Semantics(
              liveRegion: true,
              child: Text(line, style: quiet.copyWith(fontSize: 13))),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: list.length,
              itemBuilder: (_, i) {
                final ch = list[i];
                return Padding(
                  key: ValueKey(ch.id),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    Expanded(
                      child: MergeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(ch.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: c.tx)),
                            Text(ch.line, style: quiet),
                            Text('${ch.byLcs ? 'LCS' : 'You'}, ${_when(ch.at)}',
                                style: quiet),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (ch.undone)
                      Text('Undone', style: quiet)
                    else if (!ch.canUndo)
                      Text('Changed since', style: quiet)
                    else
                      Semantics(
                        label: ch.title,
                        child: ShopButton('Undo',
                            onPressed: _busy ? null : () => _undo(ch)),
                      ),
                  ]),
                );
              },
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
