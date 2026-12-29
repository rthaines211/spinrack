import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/accent_provider.dart';
import 'package:comic_reader_app/providers/new_look_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scheme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _container(Map<String, Object> saved) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => newLook = true);
  tearDown(() {
    newLook = false;
    isMac = false;
  });

  group('the switch', () {
    test('on in a build that has it, until "Old look"', () async {
      final c = await _container({});
      expect(c.read(newLookProvider), isTrue);
      c.read(newLookProvider.notifier).useOldLook(true);
      expect(c.read(newLookProvider), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('old_look'), isTrue);
      c.read(newLookProvider.notifier).useOldLook(false);
      expect(c.read(newLookProvider), isTrue);
    });

    test('off without it, whatever was saved', () async {
      newLook = false;
      final c = await _container({'old_look': false});
      expect(c.read(newLookProvider), isFalse);
      expect(NewLookNotifier.available, isFalse);
    });

    test('never on the Mac', () async {
      isMac = true;
      final c = await _container({});
      expect(c.read(newLookProvider), isFalse);
      expect(NewLookNotifier.available, isFalse);
      expect(c.read(appSchemesProvider).light, Scheme.sepiaPaper);
    });
  });

  group('themes', () {
    test('white paper for anyone who never chose one', () async {
      final c = await _container({});
      expect(c.read(schemeProvider), SchemeId.whitePaper);
      final s = c.read(appSchemesProvider);
      expect((s.light, s.mode), (Scheme.whitePaper, ThemeMode.light));
    });

    test('OLED Black becomes the dark page', () async {
      final c = await _container({'theme_scheme': 'oledBlack'});
      final s = c.read(appSchemesProvider);
      expect((s.light, s.mode), (Scheme.nightPage, ThemeMode.light));
    });

    test('a chosen sepia stays sepia', () async {
      final c = await _container({'theme_scheme': 'sepiaPaper'});
      expect(c.read(appSchemesProvider).light, Scheme.sepiaPaper);
    });

    test('Automatic follows the device between white and dark', () async {
      final c = await _container({'theme_scheme': 'automatic'});
      final s = c.read(appSchemesProvider);
      expect((s.light, s.dark, s.mode),
          (Scheme.whitePaper, Scheme.nightPage, ThemeMode.system));
    });

    test('the old look shows its default for a theme it lacks, and keeps it',
        () async {
      final c = await _container({'theme_scheme': 'automatic'});
      c.read(newLookProvider.notifier).useOldLook(true);
      expect(c.read(schemeProvider), SchemeId.sepiaPaper);
      expect(c.read(appSchemesProvider).mode, ThemeMode.light);
      c.read(newLookProvider.notifier).useOldLook(false);
      expect(c.read(schemeProvider), SchemeId.automatic);
    });

    test('text reads on both pages', () {
      for (final s in [Scheme.whitePaper, Scheme.nightPage]) {
        for (final text in [s.tx, s.t2, s.t3]) {
          for (final page in [s.bg, s.s1]) {
            expect(Scheme.contrast(text, page), greaterThanOrEqualTo(4.5));
          }
        }
      }
    });
  });

  group('highlight', () {
    test('yellow until an accent is picked, and again once cleared', () async {
      final c = await _container({});
      expect(c.read(highlightProvider), AppTheme.shopYellow);
      // Blue is today's default: picking it on purpose still counts.
      await c.read(accentProvider.notifier).selectPreset('electric');
      expect(c.read(highlightProvider), AppTheme.accentPresets['electric']);
      await c.read(accentProvider.notifier).clear();
      expect(c.read(highlightProvider), AppTheme.shopYellow);
      expect(c.read(accentProvider).value, AppTheme.accent);
    });

    test('a saved accent stays', () async {
      final c = await _container({'accent_preset': 'violet'});
      await c.read(accentProvider.future);
      expect(c.read(highlightProvider), AppTheme.accentPresets['violet']);
    });
  });
}
