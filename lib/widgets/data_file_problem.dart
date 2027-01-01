import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_data_file_provider.dart';
import '../providers/mac_server_provider.dart';
import '../screens/mac_settings_screen.dart' show SettingsSection;
import 'mac_actions.dart';
import 'shop_parts.dart';

/// Says which matching data file can't be read and why, where a match needs it.
class DataFileProblem extends ConsumerStatefulWidget {
  final BadDataFile file;
  const DataFileProblem(this.file, {super.key});

  @override
  ConsumerState<DataFileProblem> createState() => _DataFileProblemState();
}

class _DataFileProblemState extends ConsumerState<DataFileProblem> {
  String? _error;

  Future<void> _choose() async {
    setState(() => _error = null);
    try {
      await ref.read(macServerClientProvider).chooseMatchingData();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = (e is PlatformException ? e.message : null) ??
          "That didn't work. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.file.text,
            style: TextStyle(fontSize: 13, height: 1.4, color: c.tx)),
        const SizedBox(height: 4),
        Text(widget.file.path,
            style: TextStyle(fontSize: 12.5, height: 1.4, color: c.t2)),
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
        ShopButton('Choose Again…', primary: true, onPressed: _choose),
        const SizedBox(height: 12),
        Text('To go on without the file, remove it in Settings.',
            style: TextStyle(fontSize: 12.5, height: 1.35, color: c.t2)),
        const SizedBox(height: 4),
        ShopLink('Open Settings',
            onTap: () =>
                openMacSettings(context, section: SettingsSection.advanced)),
      ],
    );
  }
}
