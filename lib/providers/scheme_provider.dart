import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../widgets/reduce_motion.dart';
import 'new_look_provider.dart';
import 'providers.dart';

const _prefsKey = 'theme_scheme';

/// The theme choices, saved by name. Only look D offers [whitePaper], and only
/// it and the Mac [automatic]; under look D [oledBlack] is its own dark page.
enum SchemeId {
  oledBlack,
  sepiaPaper,
  whitePaper,

  /// The light or the dark one (White or Dark, on the Mac Sepia Paper or Ink),
  /// following the device.
  automatic;

  /// The dark theme is Ink on the Mac ([Scheme.macInk]), saved under the same
  /// name.
  Scheme get scheme => switch (this) {
        SchemeId.oledBlack => isMac ? Scheme.macInk : Scheme.oledBlack,
        SchemeId.sepiaPaper => isMac ? Scheme.macPaper : Scheme.sepiaPaper,
        SchemeId.automatic when isMac => Scheme.macPaper,
        SchemeId.whitePaper || SchemeId.automatic => Scheme.whitePaper,
      };

  /// As the Settings row names it.
  String label({required bool newLook}) => switch (this) {
        SchemeId.oledBlack => newLook ? 'Dark' : 'OLED Black',
        SchemeId.sepiaPaper => 'Sepia Paper',
        SchemeId.whitePaper => 'White Paper',
        SchemeId.automatic => 'Automatic',
      };

  /// What the Settings row cycles through.
  static List<SchemeId> choices({required bool newLook}) => newLook
      ? const [whitePaper, oledBlack, automatic, sepiaPaper]
      : isMac
          ? const [automatic, sepiaPaper, oledBlack]
          : const [sepiaPaper, oledBlack];
}

class SchemeNotifier extends Notifier<SchemeId> {
  @override
  SchemeId build() {
    final look = ref.watch(newLookProvider);
    final stored = ref.watch(sharedPrefsProvider).getString(_prefsKey);
    // A choice the look on screen doesn't have (Automatic, then "Old look")
    // shows as that look's default and stays saved. Nobody who never chose a
    // theme has one saved, so look D gives them white paper.
    return SchemeId.choices(newLook: look).firstWhere(
      (e) => e.name == stored,
      orElse: () => look ? SchemeId.whitePaper : SchemeId.sepiaPaper,
    );
  }

  void select(SchemeId id) {
    state = id;
    ref.read(sharedPrefsProvider).setString(_prefsKey, id.name);
  }
}

final schemeProvider =
    NotifierProvider<SchemeNotifier, SchemeId>(SchemeNotifier.new);

/// The schemes `MaterialApp` gets, and which one it shows. [dark] is only used
/// by [ThemeMode.system] (Automatic).
typedef AppSchemes = ({Scheme light, Scheme dark, ThemeMode mode});

/// Whether the Mac's Increase Contrast setting is on; never elsewhere.
final macIncreaseContrastProvider = Provider<bool>((ref) {
  if (!isMac) return false;
  macIncreaseContrast.addListener(ref.invalidateSelf);
  ref.onDispose(() => macIncreaseContrast.removeListener(ref.invalidateSelf));
  return macIncreaseContrast.value;
});

final appSchemesProvider = Provider<AppSchemes>((ref) {
  final id = ref.watch(schemeProvider);
  final dark =
      ref.watch(newLookProvider) ? Scheme.nightPage : SchemeId.oledBlack.scheme;
  final shown = id == SchemeId.oledBlack ? dark : id.scheme;
  final firm = ref.watch(macIncreaseContrastProvider);
  return (
    light: firm ? shown.firmed : shown,
    dark: firm ? dark.firmed : dark,
    mode: id == SchemeId.automatic ? ThemeMode.system : ThemeMode.light,
  );
});
