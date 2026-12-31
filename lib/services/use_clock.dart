import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'review_prompt.dart';

/// How long someone uses the app before it offers Pro by itself.
const firstMinutes = Duration(minutes: 10);

/// Seconds the app was on screen, up to [firstMinutes].
const usedKey = 'app_used_s';

DateTime? _since;

/// The time, for tests to move.
@visibleForTesting
DateTime Function() useClock = DateTime.now;

/// Counts how long the app is on screen, until [firstMinutes] are full.
class UseClock {
  UseClock(this.prefs);
  final SharedPreferences prefs;
  AppLifecycleListener? _life;

  void start() {
    if (prefs.getInt(usedKey) == null) {
      // Here before this was counted: not new.
      final old = ReviewPrompt.finishedCount(prefs) > 0;
      prefs.setInt(usedKey, old ? firstMinutes.inSeconds : 0);
    }
    if (settledIn(prefs)) return;
    _since = useClock();
    _life = AppLifecycleListener(onShow: _shown, onHide: _hidden);
  }

  void _shown() => _since ??= useClock();

  void _hidden() {
    prefs.setInt(usedKey, _used(prefs));
    _since = null;
  }

  @visibleForTesting
  void stop() {
    _life?.dispose();
    _since = null;
  }
}

int _used(SharedPreferences prefs) {
  final now = _since == null ? 0 : useClock().difference(_since!).inSeconds;
  // The device's clock can be set back meanwhile.
  return ((prefs.getInt(usedKey) ?? 0) + (now < 0 ? 0 : now))
      .clamp(0, firstMinutes.inSeconds);
}

/// Whether the first minutes are over. True where nothing counts them.
bool settledIn(SharedPreferences prefs) =>
    prefs.getInt(usedKey) == null || _used(prefs) >= firstMinutes.inSeconds;
