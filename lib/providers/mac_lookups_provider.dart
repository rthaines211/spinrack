import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mac_server_provider.dart';
import 'providers.dart';

/// How far looking the library up on ComicVine has come.
class MacLookups {
  /// The series in the library, and those of them not looked up yet.
  final int total, waiting;

  /// Why ComicVine didn't answer last time: 'key' (it refused the saved API
  /// key), 'limit' or 'down'; null when it did.
  final String? problem;

  /// When the lookups go on; null while they run.
  final DateTime? continuesAt;
  const MacLookups(
      {this.total = 0, this.waiting = 0, this.problem, this.continuesAt});

  factory MacLookups.fromJson(Map<String, dynamic> j) => MacLookups(
        total: j['total'] as int? ?? 0,
        waiting: j['waiting'] as int? ?? 0,
        problem: j['problem'] as String?,
        continuesAt: switch (j['continues_at']) {
          final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
          _ => null,
        },
      );

  bool get keyRefused => problem == 'key';
}

/// Null without a ComicVine key, while the server is off, and until it has
/// answered. Asked again while something watches it, because the lookups go on
/// by themselves for hours.
class MacLookupsNotifier extends Notifier<MacLookups?> {
  static const often = Duration(seconds: 15);
  static const seldom = Duration(minutes: 1);

  Timer? _next;

  @override
  MacLookups? build() {
    ref.onDispose(() {
      _next?.cancel();
      _next = null;
    });
    final on = (ref.watch(macHasKeyProvider).value ?? false) &&
        ref.watch(macServerProvider.select((s) => s?.isUp ?? false));
    // Later: the state can't be set before build is done.
    if (on) _next = Timer(Duration.zero, _ask);
    return null;
  }

  Future<void> _ask() async {
    final turn = _next;
    try {
      final j = await ref
          .read(apiClientProvider)
          .requestJson('GET', '/enrichment/status') as Map<String, dynamic>;
      // Disposed, or built again meanwhile: that one asks for itself.
      if (!ref.mounted || _next != turn) return;
      state = MacLookups.fromJson(j);
    } catch (e) {
      // The next try is seconds away; what's shown stays.
      debugPrint('comicvine lookups failed: $e');
      if (!ref.mounted || _next != turn) return;
    }
    final s = state;
    _next = Timer(
        s != null && s.waiting == 0 && s.problem == null ? seldom : often,
        _ask);
  }
}

final macLookupsProvider =
    NotifierProvider.autoDispose<MacLookupsNotifier, MacLookups?>(
        MacLookupsNotifier.new);

/// Whether ComicVine refused the saved API key.
final macKeyRefusedProvider = Provider.autoDispose<bool>(
    (ref) => ref.watch(macLookupsProvider)?.keyRefused ?? false);
