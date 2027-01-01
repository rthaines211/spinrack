import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../services/mac_server.dart';
import 'mac_server_provider.dart';
import 'providers.dart';

const macFirstRunDonePref = 'mac_first_run_done';

/// The step first run is on, kept until it's done.
const macFirstRunStepPref = 'mac_first_run_step';

enum MacFirstRunStep { welcome, folders, scan, ipad, metadata, ready }

/// Whether the Mac shows first run: null until the server's first status,
/// then true at a launch with no comics folders and no [macFirstRunDonePref],
/// or after one that was quit before the end ([macFirstRunStepPref]).
/// Once true it stays true (folders get added during it) until [finish].
class MacFirstRunNotifier extends Notifier<bool?> {
  @override
  bool? build() {
    if (!isMac) return false;
    // The first status decides, even if it lands after the fallback below.
    var decided = false;
    ref.listen<MacServerStatus?>(macServerProvider, (_, s) {
      if (decided || s == null) return;
      decided = true;
      if (state != true) state = _begin(s);
    });
    // ponytail: a status that never comes (channel broken) mustn't leave a
    // blank window; the normal launch path shows what the server says.
    final fallback = Timer(const Duration(seconds: 3), () {
      if (ref.mounted && state == null) state = false;
    });
    ref.onDispose(fallback.cancel);
    final s = ref.read(macServerProvider);
    if (s == null) return null;
    decided = true;
    return _begin(s);
  }

  /// Whether first run shows; if so, [step] is where it starts.
  bool _begin(MacServerStatus s) {
    final prefs = ref.read(sharedPrefsProvider);
    if (prefs.getBool(macFirstRunDonePref) == true) return false;
    // Folders with no step saved: an LCS from before first run.
    if (s.folders.isNotEmpty) return prefs.containsKey(macFirstRunStepPref);
    // Someone who came as far as the folders has seen the welcome.
    saveStep(prefs.containsKey(macFirstRunStepPref)
        ? MacFirstRunStep.folders
        : MacFirstRunStep.welcome);
    return true;
  }

  /// Whether it's shown by Run Setup Again: devices may be connected already.
  bool get again => _again;
  bool _again = false;

  /// Setup once more from its first question, with everything kept. Quitting in
  /// the middle doesn't bring it back: it was done once.
  void runAgain() {
    saveStep(MacFirstRunStep.folders);
    _again = true;
    state = true;
  }

  MacFirstRunStep get step =>
      MacFirstRunStep.values
          .asNameMap()[ref.read(sharedPrefsProvider).getString(macFirstRunStepPref)] ??
      MacFirstRunStep.folders;

  void saveStep(MacFirstRunStep step) =>
      ref.read(sharedPrefsProvider).setString(macFirstRunStepPref, step.name);

  /// Nothing is left to set up: quitting on the last page doesn't bring first
  /// run back.
  void markDone() {
    final prefs = ref.read(sharedPrefsProvider);
    prefs.setBool(macFirstRunDonePref, true);
    prefs.remove(macFirstRunStepPref);
  }

  void finish() {
    markDone();
    _again = false;
    state = false;
  }
}

final macFirstRunProvider =
    NotifierProvider<MacFirstRunNotifier, bool?>(MacFirstRunNotifier.new);
