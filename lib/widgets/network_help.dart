import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import 'drawn_steps.dart';
import 'mac_actions.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// How to add comics that are on a NAS or another computer: macOS connects to
/// it, and from then on it is a folder like any other.
Future<void> showNetworkHelp(BuildContext context) async {
  final add = await showShopPanel<bool>(context,
      width: 520, child: const _NetworkHelp());
  if (add == true && context.mounted) await addComicsFolder(context);
}

class _NetworkHelp extends ConsumerStatefulWidget {
  const _NetworkHelp();

  @override
  ConsumerState<_NetworkHelp> createState() => _NetworkHelpState();
}

class _NetworkHelpState extends ConsumerState<_NetworkHelp> {
  /// What to do when Finder couldn't be opened at the right place.
  String? _said;

  Future<void> _open() async {
    bool found;
    try {
      found = await ref.read(macServerClientProvider).showNetwork();
    } catch (e) {
      debugPrint('network window: $e');
      found = false;
    }
    if (!mounted) return;
    setState(() => _said =
        found ? null : "In Finder's menu bar, choose Go, then Network.");
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    Icon icon(IconData i) => Icon(i, size: 42, color: c.accent);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Comics on a NAS or another computer', size: 20),
          const SizedBox(height: 16),
          DrawnSteps([
            DrawnStep(icon(Icons.travel_explore_rounded),
                "Open Finder's Network window", 'The button below does it.'),
            DrawnStep(icon(Icons.dns_rounded), 'Double-click yours',
                'Sign in, and let macOS remember the password.'),
            DrawnStep(icon(Icons.create_new_folder_outlined),
                'Add its comics folder', 'Come back here for that.'),
          ]),
          const SizedBox(height: 14),
          Semantics(
            liveRegion: true,
            child: Text(
                _said ??
                    'Not in the window? In Finder, choose Go, then Connect to '
                        'Server, and type its address, like smb://nas.local.',
                style: quiet),
          ),
          const SizedBox(height: 18),
          Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                ShopButton('Close', onPressed: () => Navigator.pop(context)),
                ShopButton('Add Folder…',
                    onPressed: () => Navigator.pop(context, true)),
                ShopButton('Open Network', primary: true, onPressed: _open),
              ]),
        ],
      ),
    );
  }
}
