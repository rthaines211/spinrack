import 'platform.dart';

/// Which app this build is: the App Store app (the default) or the owner's
/// personal build, which `make ipad` marks with `--dart-define=FLAVOR=personal`.
/// Store hides the personal-only features (push, Claude, Review, Remote,
/// labeller, Creators) and ships no default server. Mutable so tests can flip
/// it, and so the personal build can act like the store app (`main.dart`, from
/// the test menu); `test/flutter_test_config.dart` runs the suite as personal.
bool isStore = storeBuild;

/// What the build really is, whatever it acts like. A constant, so that the
/// test menu isn't even compiled into the App Store app.
const storeBuild = String.fromEnvironment('FLAVOR') != 'personal';

/// Whether this build shows look D, the redesign of Dec 2026
/// (docs/superpowers/specs/2026-12-29-look-d-design.md): on in every build
/// since 1.2. Mutable so tests can flip it (only tests assign it);
/// `test/flutter_test_config.dart` turns it off, because the old screens are
/// still what the Mac and "Old look" show, and look D's own tests turn it on.
/// Widgets read `newLookProvider`, which also knows about the Mac and "Old
/// look" in Settings (personal build only).
bool newLook = true;

/// The iOS and Android app is SpinRack in both builds (the personal build was
/// Longbox until 1.0.9). The Mac app is LCS, short for [macAppFullName]
/// (Ryan, Dec 16 2026). Bundle ids, IAP ids and data keys keep their old names.
String get appName => isMac ? 'LCS' : 'SpinRack';

/// The Mac app's full name: window title and anywhere the name stands alone.
const macAppFullName = 'LCS: Local Comic Server';

/// The name as the wordmark beside the mark, written as is (SpinRack with
/// capital S and R, never all caps; LCS on the Mac).
String get wordmarkText => appName;

/// Whether Aa offers zoom by balloons for a comic from an LCS or Gutter server
/// ([gutter]). The balloons are found by a job only the owner runs, so in the
/// iPhone and iPad store app the choice would do nothing and still use up a
/// free issue of guided zoom.
bool offersBubbles({required bool gutter}) => gutter && (!isStore || isMac);
