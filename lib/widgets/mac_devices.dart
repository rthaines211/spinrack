import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/seen_device.dart';
import '../providers/connected_devices_provider.dart';
import 'connect_device.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Every device that has connected, with Remove… for those that have a key of
/// their own.
Future<void> showDevices(BuildContext context) =>
    showShopPanel<void>(context, width: 460, child: const _Devices());

class _Devices extends ConsumerStatefulWidget {
  const _Devices();

  @override
  ConsumerState<_Devices> createState() => _DevicesState();
}

class _DevicesState extends ConsumerState<_Devices> {
  /// Keys being taken away.
  final _busy = <String>{};
  String? _failed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(connectedDevicesProvider.notifier).refresh();
    });
  }

  Future<void> _remove(SeenDevice d) async {
    final sure = await confirmShop(context,
        title: 'Remove “${d.shownName}”?',
        body: 'It can no longer read from this Mac. Comics it has downloaded '
            'stay on it. Your other devices stay connected. To let it in '
            'again, scan a new code.',
        action: 'Remove',
        danger: true);
    if (!sure || !mounted) return;
    setState(() {
      _busy.add(d.keyId!);
      _failed = null;
    });
    String? failed;
    try {
      await ref.read(connectedDevicesProvider.notifier).remove(d);
    } catch (_) {
      failed = "Couldn't remove “${d.shownName}”. It's still connected. Check "
          'that the server is running, then try again.';
    }
    if (!mounted) return;
    setState(() {
      _busy.remove(d.keyId);
      _failed = failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final devices = byLastRead(ref.watch(connectedDevicesProvider) ?? const []);
    final small = TextStyle(fontSize: 12, height: 1.4, color: c.t2);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Your devices', size: 20),
          const SizedBox(height: 6),
          if (devices.isEmpty)
            Text('No iPad or iPhone has connected in the last month.',
                style: TextStyle(fontSize: 13, color: c.t2)),
          for (final d in devices)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.shownName,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: c.tx)),
                        Text(
                            '${lastReadLine(context, d)}. '
                            '${switch (d) {
                              SeenDevice(:final guestOf?) =>
                                'A visitor, sees only “$guestOf”.',
                              SeenDevice(keyId: null) => 'Uses the password.',
                              _ => 'Has its own key.',
                            }}',
                            style: small),
                      ]),
                ),
                if (d.keyId case final key?) ...[
                  const SizedBox(width: 12),
                  Semantics(
                    label: 'Remove ${d.shownName}',
                    button: true,
                    excludeSemantics: true,
                    onTap: _busy.contains(key) ? null : () => _remove(d),
                    child: ShopButton('Remove…',
                        onPressed:
                            _busy.contains(key) ? null : () => _remove(d)),
                  ),
                ],
              ]),
            ),
          if (_failed case final failed?) ...[
            const SizedBox(height: 6),
            Semantics(
                liveRegion: true,
                child: Text(failed,
                    style: TextStyle(fontSize: 13, height: 1.4, color: c.tx))),
          ],
          if (devices.any((d) => d.keyId == null)) ...[
            const SizedBox(height: 8),
            Text(
                'A device that uses the password is shut out by changing the '
                'password, in Settings. To give it a key of its own, edit this '
                'server in SpinRack there and scan a new code.',
                style: small),
          ],
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}
