import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/seen_device.dart';
import 'providers.dart';

/// The iPads and iPhones that have connected to this Mac's server in the last
/// month, the last one first; null until the server has answered. Kept fresh
/// by `ConnectDevice` while it's on screen.
class ConnectedDevicesNotifier extends Notifier<List<SeenDevice>?> {
  /// One that hasn't been back for longer is likely gone: SpinRack installed
  /// again counts as a new device.
  static const keptFor = Duration(days: 30);

  bool _asking = false;

  @override
  List<SeenDevice>? build() => null;

  Future<void> refresh() async {
    if (_asking) return;
    _asking = true;
    try {
      final all = await ref.read(apiClientProvider).fetchSeenDevices();
      if (!ref.mounted) return;
      final own = ref.read(serverConfigProvider).deviceId; // this window
      final oldest = clock.now().subtract(keptFor);
      state = [
        for (final d in all)
          if (d.isSpinRack && d.id != own && d.lastSeen.isAfter(oldest)) d,
      ];
    } catch (e) {
      // The next try is seconds away; what's shown stays.
      debugPrint('connected devices failed: $e');
    } finally {
      _asking = false;
    }
  }
}

final connectedDevicesProvider =
    NotifierProvider<ConnectedDevicesNotifier, List<SeenDevice>?>(
        ConnectedDevicesNotifier.new);
