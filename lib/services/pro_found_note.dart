import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show navigatorKey;
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import '../widgets/look_theme.dart' show noteBar;
import '../widgets/spinrack_splash.dart';

const proFound = 'You already own SpinRack Pro. Everything is unlocked.';
const _saidKey = 'pro_found_said';

/// Says once per device that Pro came by itself (a new iPad, a reinstall), so
/// that nobody looks for Restore or wonders why nothing asks for Pro.
class ProFoundNote {
  ProFoundNote(this.container);
  final ProviderContainer container;

  void start() {
    container.listen(proProvider, (_, pro) {
      if (pro) _say();
    }, fireImmediately: true);
  }

  Future<void> _say() async {
    final prefs = container.read(sharedPrefsProvider);
    if (!container.read(proProvider.notifier).foundByItself ||
        (prefs.getBool(_saidKey) ?? false)) {
      return;
    }
    await prefs.setBool(_saidKey, true);
    // It comes while the splash still covers the app.
    await Future<void>.delayed(
        SpinRackSplash.duration + const Duration(milliseconds: 600));
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(noteBar(context, proFound));
  }
}
