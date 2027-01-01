import 'platform.dart';

/// Which app this build is: the App Store app (the default) or the owner's
/// personal build, which `make ipad` marks with `--dart-define=FLAVOR=personal`.
/// Store hides the personal-only features (push, Claude, Review, Remote,
/// labeller, Creators) and ships no default server. Mutable so tests can flip
/// it (only tests assign it); `test/flutter_test_config.dart` runs the suite
/// as personal.
bool isStore = const String.fromEnvironment('FLAVOR') != 'personal';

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
String get appName =>
    isMac ? (macTestCopy.isEmpty ? 'LCS' : macTestCopy) : 'SpinRack';

/// The Mac app's full name: window title and anywhere the name stands alone.
const macAppFullName =
    macTestCopy == '' ? 'LCS: Local Comic Server' : macTestCopy;

/// The name of a test copy of LCS (`macos/scripts/test-copy.sh`), which runs
/// beside someone's own LCS; empty in the app people get.
const macTestCopy = String.fromEnvironment('LCS_TEST_COPY');

/// Where the Mac keeps saved logins in the keychain. macOS shows it when it asks
/// about one, so it names LCS and not the plugin (its own server's login is
/// saved anew on the first start after that name changed). In a test copy the
/// bundle id, or the two would share them.
const String macKeychainAccount = macTestCopy == ''
    ? 'LCS saved logins'
    : String.fromEnvironment('LCS_TEST_ID');

/// The name as the wordmark beside the mark, written as is (SpinRack with
/// capital S and R, never all caps; LCS on the Mac).
String get wordmarkText => appName;

/// Whether Aa offers zoom by balloons for a comic from an LCS or Gutter server
/// ([gutter]). The balloons are found by a job only the owner runs, so in the
/// iPhone and iPad store app the choice would do nothing and still use up a
/// free issue of guided zoom.
bool offersBubbles({required bool gutter}) => gutter && (!isStore || isMac);
