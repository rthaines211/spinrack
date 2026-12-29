import 'platform.dart';

/// Which app this build is: the App Store app (the default) or the owner's
/// personal build, which `make ipad` marks with `--dart-define=FLAVOR=personal`.
/// Store hides the personal-only features (push, Claude, Review, Remote,
/// labeller, Creators) and ships no default server. Mutable so tests can flip
/// it (only tests assign it); `test/flutter_test_config.dart` runs the suite
/// as personal.
bool isStore = const String.fromEnvironment('FLAVOR') != 'personal';

/// Whether this build can show look D, the redesign being built step by step
/// (docs/superpowers/specs/2026-12-29-look-d-design.md): on in the personal build, off in the App Store build until
/// the last step. Mutable so tests can flip it (only tests assign it);
/// `test/flutter_test_config.dart` turns it off so the suite keeps covering
/// what App Store users see. Widgets read `newLookProvider`, which also knows
/// about the Mac and the "Old look" switch in Settings.
bool newLook = const String.fromEnvironment('FLAVOR') == 'personal';

/// The iOS and Android app is SpinRack in both builds (the personal build was
/// Longbox until 1.0.9). The Mac app is LCS, short for [macAppFullName]
/// (Ryan, Dec 16 2026). Bundle ids, IAP ids and data keys keep their old names.
String get appName => isMac ? 'LCS' : 'SpinRack';

/// The Mac app's full name: window title and anywhere the name stands alone.
const macAppFullName = 'LCS: Local Comic Server';

/// The name as the wordmark beside the mark, written as is (SpinRack with
/// capital S and R, never all caps; LCS on the Mac).
String get wordmarkText => appName;
