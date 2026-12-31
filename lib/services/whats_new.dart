import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show navigatorKey;
import '../providers/local_import_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/providers.dart';
import '../providers/source_provider.dart';
import '../widgets/look_controls.dart';
import '../widgets/look_help.dart';
import '../widgets/spinrack_splash.dart';
import 'feedback.dart';

/// What is new in one version, for people who had the one before. Write it
/// again for each version (the first two numbers): a build whose version isn't
/// [version] shows nothing, rather than old news.
const whatsNew = (
  version: '1.4',
  items: [
    (
      icon: Icons.file_open_rounded,
      title: 'Open a comic from anywhere',
      line: 'Tap a comic in Files, or share one from Mail, and pick SpinRack.',
    ),
    (
      icon: Icons.help_outline_rounded,
      title: 'How to add comics',
      line: 'Every way in, step by step, in Settings under Help.',
    ),
    (
      icon: Icons.build_rounded,
      title: 'Plain words when something fails',
      line: "What went wrong with a file or a server, and what to try.",
    ),
    (
      icon: Icons.chat_bubble_outline_rounded,
      title: 'Tell us what you think',
      line: 'Send feedback is in Settings, under Help.',
    ),
  ],
);

/// Whether [whatsNew] is about the app's [version] ("1.4.0 (20)").
bool isNewsFor(String version) =>
    version == whatsNew.version ||
    version.startsWith('${whatsNew.version}.') ||
    version.startsWith('${whatsNew.version} ');

/// Shows [whatsNew] once, at the first quiet launch after an update.
class WhatsNew {
  WhatsNew(this.container);
  final ProviderContainer container;

  static const seenKey = 'whats_new_seen';

  /// Call after the first frame, before a comic can be opened from outside.
  Future<void> start() async {
    final prefs = container.read(sharedPrefsProvider);
    // Asked now: a first launch has no library yet, but may by the time the
    // splash is gone. To someone new, nothing is news.
    final isNew = container.read(activeSourceProvider).baseUrl.isEmpty;
    final version = await container.read(appVersionProvider.future);
    if (!isNewsFor(version) || prefs.getString(seenKey) == whatsNew.version) {
      return;
    }
    if (isNew) {
      await prefs.setString(seenKey, whatsNew.version);
      return;
    }
    await Future<void>.delayed(SpinRackSplash.duration);
    final navigator = navigatorKey.currentState;
    // Already in a comic, a widget's page or an import: the next launch, then.
    if (navigator == null ||
        navigator.canPop() ||
        container.read(localImportProvider) != null ||
        !container.read(newLookProvider)) {
      return;
    }
    await prefs.setString(seenKey, whatsNew.version);
    if (!navigator.mounted) return;
    await showLookSheet<void>(
        navigator.overlay!.context, (_) => const WhatsNewSheet());
  }
}
