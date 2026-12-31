import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the screen on for whoever asked: the reader ("Keep screen on") and a
/// running import. The screen may sleep again only once nobody holds it, so
/// neither one turns it off for the other.
abstract final class KeepAwake {
  static const reader = 'reader', import = 'import';

  static final _holders = <String>{};

  static void hold(String who) {
    _holders.add(who);
    WakelockPlus.enable().ignore();
  }

  static void release(String who) {
    _holders.remove(who);
    if (_holders.isEmpty) WakelockPlus.disable().ignore();
  }
}
