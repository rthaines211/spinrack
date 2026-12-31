import 'dart:io';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/widgets/look_nav.dart';
import 'package:comic_reader_app/widgets/spinrack_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Net extends ConnectivityNotifier {
  _Net(this.online);
  final bool online;
  @override
  bool build() => online;
}

Future<void> _pump(WidgetTester t, Widget child,
    {double text = 1, bool online = true, Size size = const Size(320, 568)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(() => _Net(online)),
      gutterFeaturesProvider.overrideWithValue(true),
      reviewCountProvider.overrideWithValue(12),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: Scaffold(body: child),
    ),
  ));
  await t.pump();
}

void main() {
  setUp(() => newLook = true);
  tearDown(() => newLook = false);

  // The floating bar overflowed at the largest text sizes.
  for (final text in [1.0, 3.1]) {
    testWidgets('five tabs fit the smallest phone at text size $text',
        (t) async {
      final taps = <int>[];
      await _pump(
        t,
        Align(
          alignment: Alignment.bottomCenter,
          child: LookTabBar(currentIndex: 1, onTap: taps.add, reviewCount: 12),
        ),
        text: text,
      );
      expect(t.takeException(), isNull);
      for (final tab in ['Read', 'Library', 'Creators', 'Review', 'More']) {
        await t.tap(find.text(tab));
      }
      expect(taps, [0, 1, 2, 3, 4]);
      expect(t.getSize(find.byType(LookTabBar)).height, lessThan(80));
    });

    testWidgets('the rail fits at text size $text and goes where it says',
        (t) async {
      await _pump(t, const Row(children: [LookRail()]),
          text: text, size: const Size(1024, 600));
      expect(t.takeException(), isNull);
      await t.tap(find.text('Library'));
      await t.pump();
      final c = ProviderScope.containerOf(t.element(find.byType(LookRail)));
      expect(c.read(navigationProvider), NavDestination.library);
      expect(find.text('12'), findsOneWidget);
    });
  }

  testWidgets('without a Gutter server there are three tabs', (t) async {
    await _pump(
        t, LookTabBar(currentIndex: 4, onTap: (_) {}, serverTabs: false));
    expect(find.text('Creators'), findsNothing);
    expect(find.text('Review'), findsNothing);
    expect(find.text('More'), findsOneWidget);
  });

  testWidgets('the mark in the rail is the app icon, blue comic and all',
      (t) async {
    await _pump(t, const Row(children: [LookRail()]),
        size: const Size(1194, 834));
    final mark = t.widget<SpinRackMark>(find.byType(SpinRackMark));
    final icon = File('assets/brand/spinrack-mark.svg').readAsStringSync();
    for (final c in [mark.accent, mark.rackColor, mark.background!]) {
      final hex = (c.toARGB32() & 0xFFFFFF).toRadixString(16).toUpperCase();
      expect(icon, contains('#${hex.padLeft(6, '0')}'));
    }
  });

  testWidgets('offline the rail hides what needs the server', (t) async {
    await _pump(t, const Row(children: [LookRail()]),
        online: false, size: const Size(1024, 900));
    expect(find.text('Stats'), findsNothing);
    expect(find.text('Downloads'), findsOneWidget);
  });

  // The rail's line cut between the time and the date, and over Read's cover
  // the time was white on the white rail.
  testWidgets('the iPad clock has a strip of its own, in the theme\'s color',
      (t) async {
    t.view.padding = const FakeViewPadding(top: 32);
    const cover = Key('cover');
    late double inset;
    await _pump(
        t,
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark,
          child: BelowClock(
            on: true,
            child: Row(children: [
              const LookRail(),
              Expanded(
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle.light,
                  child: Builder(builder: (context) {
                    inset = MediaQuery.paddingOf(context).top;
                    return const SizedBox.expand(key: cover);
                  }),
                ),
              ),
            ]),
          ),
        ),
        size: const Size(1032, 1376));
    expect(t.getTopLeft(find.byType(LookRail)).dy, 32);
    expect(t.getTopLeft(find.byKey(cover)).dy, 32);
    expect(inset, 0, reason: 'pages must not leave the room twice');
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.light);
  });
}
