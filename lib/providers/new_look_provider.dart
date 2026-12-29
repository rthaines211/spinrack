import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/flavor.dart';
import '../config/platform.dart';
import 'providers.dart';

const _prefsKey = 'old_look';

/// Whether screens show look D: a build that has it ([newLook]), never the Mac
/// (LCS keeps its own comic shop look), and not switched back with "Old look"
/// in Settings.
class NewLookNotifier extends Notifier<bool> {
  /// Whether this build has look D at all, so Settings can offer "Old look".
  static bool get available => newLook && !isMac;

  @override
  bool build() =>
      available && !(ref.watch(sharedPrefsProvider).getBool(_prefsKey) ?? false);

  void useOldLook(bool old) {
    ref.read(sharedPrefsProvider).setBool(_prefsKey, old);
    state = available && !old;
  }
}

final newLookProvider =
    NotifierProvider<NewLookNotifier, bool>(NewLookNotifier.new);
