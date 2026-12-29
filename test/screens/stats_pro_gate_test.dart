import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/providers/read_tab_provider.dart';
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

  testWidgets('look D without Pro: the week and streak still show', (t) async {
    isStore = true;
    newLook = true;
    addTearDown(() {
      isStore = false;
      newLook = false;
    });
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        proStoreProvider.overrideWithValue(FakeProStore()),
        readTabProvider.overrideWith((ref) => Stream.value(ReadTabData(
                continueReading: const [],
                recentSeries: const [],
                stats: StatsSummary.fromJson({
                  'all_time': const <String, dynamic>{},
                  'this_week': const <String, dynamic>{},
                  'this_month': const <String, dynamic>{},
                  'pages_per_day': [
                    {'date': '2026-12-01', 'pages': 500},
                    for (var d = 11; d <= 17; d++)
                      {'date': '2026-12-$d', 'pages': 10},
                  ],
                  'streak': {'current': 3},
                })))),
      ],
      child: const MaterialApp(home: StatsScreen()),
    ));
    await t.pump();
    await t.pump();
    expect(find.textContaining('70 pages this week, 3 day streak.'),
        findsOneWidget);
    expect(find.text('See SpinRack Pro'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
