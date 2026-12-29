import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/annuals_provider.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/settings_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

Future<void> _pump(WidgetTester t, Widget home) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(_Online.new),
      apiClientProvider
          .overrideWithValue(ApiClient(baseUrl: 'http://t', deviceId: 'd')),
    ],
    child: MaterialApp(home: home),
  ));
  await t.pump();
}

void main() {
  testWidgets('pushed from More: a Back button pops it', (t) async {
    await _pump(
        t,
        Builder(
            builder: (c) => TextButton(
                onPressed: () => Navigator.push(c,
                    MaterialPageRoute(builder: (_) => const SettingsScreen())),
                child: const Text('open'))));
    await t.tap(find.text('open'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Back'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(SettingsScreen), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a rail tab (nothing to pop) has no Back button', (t) async {
    await _pump(t, const SettingsScreen());
    expect(find.byTooltip('Back'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('accent swatches are labelled for VoiceOver', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, const SettingsScreen());
    expect(find.bySemanticsLabel('comic red accent'), findsOneWidget);
    handle.dispose();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('without look D there is no Old look row, and two themes',
      (t) async {
    await _pump(t, const SettingsScreen());
    expect(find.text('Old look'), findsNothing);
    expect(find.bySemanticsLabel('yellow accent'), findsNothing);
    expect(find.text('Sepia Paper'), findsOneWidget);
    await t.tap(find.text('Theme'));
    await t.pump();
    expect(find.text('OLED Black'), findsOneWidget);
    await t.tap(find.text('Theme'));
    await t.pump();
    expect(find.text('Sepia Paper'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('look D: four themes, a yellow swatch, and the way back',
      (t) async {
    newLook = true;
    addTearDown(() => newLook = false);
    final handle = t.ensureSemantics();
    await _pump(t, const SettingsScreen());
    final prefs = await SharedPreferences.getInstance();
    for (final (word, saved) in [
      ('Dark', 'oledBlack'),
      ('Auto', 'automatic'),
      ('Sepia', 'sepiaPaper'),
      ('White', 'whitePaper'),
    ]) {
      await t.tap(find.text(word));
      await t.pump();
      expect(prefs.getString('theme_scheme'), saved);
    }

    Matcher selected(bool on) => isSemantics(isSelected: on);
    final yellow = find.bySemanticsLabel('yellow accent');
    final red = find.bySemanticsLabel('comic red accent');
    expect(t.getSemantics(yellow), selected(true));
    await t.tap(red);
    await t.pump();
    await t.pump();
    expect(t.getSemantics(yellow), selected(false));
    expect(t.getSemantics(red), selected(true));
    await t.tap(yellow);
    await t.pump();
    await t.pump();
    expect(t.getSemantics(yellow), selected(true));

    await t.ensureVisible(find.text('Old look'));
    await t.tap(find.text('Old look'));
    await t.pump();
    expect(find.text('White Paper'), findsNothing);
    expect(find.text('Appearance'), findsOneWidget);
    expect(yellow, findsNothing);
    expect(find.text('Old look'), findsOneWidget, reason: 'the way back');
    handle.dispose();
    await t.pumpWidget(const SizedBox());
  });

  for (final look in [true, false]) {
    testWidgets('Count annuals starts on and stays off (${look ? 'look D' : 'old look'})',
        (t) async {
      newLook = look;
      addTearDown(() => newLook = false);
      t.view.physicalSize = const Size(800, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await _pump(t, const SettingsScreen());
      final prefs = await SharedPreferences.getInstance();
      final row = find.text(look ? 'Count annuals' : 'Count Annuals');
      expect(prefs.getBool('count_annuals'), isNull);
      final c = ProviderScope.containerOf(t.element(row));
      expect(c.read(countAnnualsProvider), isTrue);
      await t.tap(row);
      await t.pump();
      if (c.read(countAnnualsProvider)) {
        // The old row only takes taps on its switch.
        await t.tap(find
            .descendant(
                of: find.ancestor(of: row, matching: find.byType(Row)).first,
                matching: find.byType(GestureDetector))
            .last);
        await t.pump();
      }
      expect(c.read(countAnnualsProvider), isFalse);
      expect(prefs.getBool('count_annuals'), isFalse);
      await t.pumpWidget(const SizedBox());
    });
  }
}
