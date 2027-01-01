import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/seen_device.dart';
import '../services/api_client.dart';
import 'navigation_provider.dart';
import 'providers.dart';

/// The iPads and iPhones that have connected to this Mac's server in the last
/// month, the last one first; null until the server has answered. Kept fresh
/// by `ConnectDevice` while it's on screen.
class ConnectedDevicesNotifier extends Notifier<List<SeenDevice>?> {
  /// One that hasn't been back for longer is likely gone: SpinRack installed
  /// again counts as a new device.
  static const keptFor = Duration(days: 30);

  /// What they read is asked less often: it's more work for the server.
  static const _askReadsEvery = Duration(seconds: 20);

  bool _asking = false;
  DateTime? _askedReads;
  final _reads = <String, DeviceRead?>{};

  /// Whether the server has said what they read. An older LCS never does.
  bool get readsKnown => _reads.isNotEmpty;

  @override
  List<SeenDevice>? build() => null;

  /// Takes a device's key away: its next request is refused, and it leaves
  /// the list.
  Future<void> remove(SeenDevice d) async {
    await ref.read(apiClientProvider).removeDeviceKey(d.keyId!);
    if (!ref.mounted) return;
    _removed.add(d.keyId!);
    state = [...?state?.where((o) => o.keyId != d.keyId)];
  }

  /// An answer that was on its way must not bring one back.
  final _removed = <String>{};

  Future<void> refresh() async {
    if (_asking) return;
    _asking = true;
    try {
      final api = ref.read(apiClientProvider);
      final all = await api.fetchSeenDevices();
      if (!ref.mounted) return;
      final own = ref.read(serverConfigProvider).deviceId; // this window
      final oldest = clock.now().subtract(keptFor);
      final here = [
        for (final d in all)
          // One with a key can still get in, however long ago it came by.
          if (d.isSpinRack &&
              d.id != own &&
              (d.keyId != null || d.lastSeen.isAfter(oldest)))
            d,
      ];
      final asked = _askedReads;
      if (here.isNotEmpty &&
          (asked == null ||
              clock.now().difference(asked) >= _askReadsEvery ||
              here.any((d) => !_reads.containsKey(d.id)))) {
        _askedReads = clock.now();
        try {
          for (final d in await api.fetchReadingDevices()) {
            _reads[d.id] = d.read;
          }
        } catch (e) {
          debugPrint('what devices read failed: $e');
        }
        if (!ref.mounted) return;
      }
      state = [
        for (final d in here)
          if (!_removed.contains(d.keyId)) d.withRead(_reads[d.id]),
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

const _foldedPref = 'mac_connect_folded';

/// Whether the Server page's connect card is one line: from the time a device
/// has read from this Mac, until someone opens it, and again once the page is
/// left. It never folds while it's being used.
class ConnectFoldedNotifier extends Notifier<bool> {
  bool get _saved => ref.read(sharedPrefsProvider).getBool(_foldedPref) ?? false;

  @override
  bool build() {
    ref.listen(navigationProvider, (_, _) => state = _saved);
    ref.listen(connectedDevicesProvider, (before, now) {
      if (now == null) return;
      final known = ref.read(connectedDevicesProvider.notifier).readsKnown;
      // Without any device there is nothing to say on the one line.
      final read = now.any((d) => d.read != null);
      if (now.isNotEmpty && !known || read == _saved) return;
      ref.read(sharedPrefsProvider).setBool(_foldedPref, read);
      if (before == null || !read) state = read;
    });
    return _saved;
  }

  void open() => state = false;
}

final connectFoldedProvider =
    NotifierProvider<ConnectFoldedNotifier, bool>(ConnectFoldedNotifier.new);

/// The devices a comic is being read on right now, by name: those that turned a
/// page in the last few minutes. Not this window. None when the server doesn't
/// say so at once.
Future<List<String>> readingNow(ApiClient api, String own) async {
  try {
    final all =
        await api.fetchReadingDevices().timeout(const Duration(seconds: 2));
    return [
      for (final d in all)
        if (d.id != own && d.isSpinRack && (d.read?.reading ?? false))
          d.shownName,
    ];
  } catch (e) {
    debugPrint('who is reading failed: $e');
    return const [];
  }
}
