import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/stats_provider.dart';
import 'package:comic_reader_app/screens/stats_screen.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;

void main() {
  testWidgets('store without Pro: Stats offers Pro and loads nothing', (t) async {
    isStore = true;
    addTearDown(() => isStore = false);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var loaded = false;
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        proStoreProvider.overrideWithValue(FakeProStore()),
        statsSummaryProvider.overrideWith((ref) {
          loaded = true;
          return Completer<Never>().future;
        }),
      ],
      child: const MaterialApp(home: StatsScreen()),
    ));
    await t.pump();
    expect(find.text('Reading stats are part of Pro.'), findsOneWidget);
    expect(loaded, isFalse);
    await t.tap(find.text('See SpinRack Pro'));
    await t.pumpAndSettle();
    expect(find.text('Restore Purchases'), findsOneWidget);
  });

  // Pushed from More on the phone, Stats must offer a way back (it had none);
  // as a rail tab it has nothing to go back to.
  for (final pro in [false, true]) {
    testWidgets('pushed Stats has a Back button (pro: $pro)', (t) async {
      isStore = !pro;
      addTearDown(() => isStore = false);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          proStoreProvider.overrideWithValue(FakeProStore()),
          statsSummaryProvider.overrideWith((ref) => Completer<Never>().future),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const StatsScreen())),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(StatsScreen), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(StatsScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  }

  testWidgets('Stats as a root screen shows no Back button', (t) async {
    isStore = true;
    addTearDown(() => isStore = false);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        proStoreProvider.overrideWithValue(FakeProStore()),
      ],
      child: const MaterialApp(home: StatsScreen()),
    ));
    await t.pump();
    expect(find.byTooltip('Back'), findsNothing);
  });
}
