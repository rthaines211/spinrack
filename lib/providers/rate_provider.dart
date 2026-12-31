import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/flavor.dart';
import '../config/platform.dart';
import '../services/review_prompt.dart';
import '../widgets/look_theme.dart';

/// Opens the App Store's review form; tests give their own.
final reviewPageProvider =
    Provider<Future<void> Function()>((_) => ReviewPrompt.openReviewPage);

/// Whether to show a way to the App Store's review form ("Rate SpinRack").
/// Gone after a visit to it, until the next version.
final rateRowProvider =
    NotifierProvider<RateRowNotifier, bool>(RateRowNotifier.new);

class RateRowNotifier extends Notifier<bool> {
  AppLifecycleListener? _trip;

  @override
  bool build() {
    ref.onDispose(() => _trip?.dispose());
    if (!isStore || isMac || isAndroid) return false;
    ReviewPrompt.visitedPage().then((visited) {
      if (visited && ref.mounted) state = false;
    }).ignore();
    return true;
  }

  /// Opens the review form. Back from it, the person is thanked in one line
  /// through [messenger]: Apple doesn't say whether they left a rating.
  Future<void> open(ScaffoldMessengerState messenger) async {
    _trip?.dispose();
    var left = false;
    _trip = AppLifecycleListener(
      onHide: () {
        left = true;
        // Now, because iOS can end the app while it's away.
        ReviewPrompt.recordPageVisit().ignore();
      },
      onResume: () {
        if (!left) return; // only Control Center or a notification
        _trip?.dispose();
        _trip = null;
        state = false;
        if (!messenger.mounted) return;
        messenger
          ..clearSnackBars()
          ..showSnackBar(
              noteBar(messenger.context, 'Thank you for supporting SpinRack.'));
      },
    );
    try {
      await ref.read(reviewPageProvider)();
    } catch (_) {
      _trip?.dispose();
      _trip = null;
      if (messenger.mounted) {
        messenger.showSnackBar(noteBar(
            messenger.context, "Couldn't open the App Store. Try again later.",
            bad: true));
      }
    }
  }
}
