import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/hidden_series.dart';
import '../providers/hidden_series_provider.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

bool _open = false;

/// The hidden series, each with the way back.
Future<void> openMacHidden(BuildContext context) async {
  if (_open) return;
  _open = true;
  try {
    await showShopPanel<void>(context, width: 480, child: const MacHidden());
  } finally {
    _open = false;
  }
}

class MacHidden extends ConsumerStatefulWidget {
  const MacHidden({super.key});

  @override
  ConsumerState<MacHidden> createState() => _MacHiddenState();
}

class _MacHiddenState extends ConsumerState<MacHidden> {
  bool _busy = false;
  String? _error;

  Future<void> _show(List<HiddenSeriesEntry> series) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await setSeriesHidden(container, [for (final s in series) s.id], false);
    } catch (e) {
      debugPrint('show again: $e');
      _error = "That didn't work. Try again.";
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    final hidden = ref.watch(putAwaySeriesProvider);
    final list = hidden.value ?? const <HiddenSeriesEntry>[];
    final line = _error ??
        (hidden.hasError
            ? "LCS couldn't list them. Close this and try again."
            : list.isEmpty && !hidden.isLoading
                ? 'Nothing is hidden. To hide a series, right-click its cover '
                    'and choose Hide Series.'
                : 'They are left out here and on your iPad and iPhone. Their '
                    'files stay where they are.');
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Hidden Series', size: 20),
          const SizedBox(height: 10),
          Semantics(liveRegion: true, child: Text(line, style: quiet)),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: list.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(list[i].name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                        Text(list[i].line, style: quiet),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Semantics(
                    label: list[i].name,
                    child: ShopButton('Show Again',
                        onPressed: _busy ? null : () => _show([list[i]])),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (list.length > 1) ...[
              ShopButton('Show All', onPressed: _busy ? null : () => _show(list)),
              const SizedBox(width: 10),
            ],
            ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ]),
        ],
      ),
    );
  }
}
