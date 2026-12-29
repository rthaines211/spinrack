import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/widgets/look_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _red = CoverColor(
    light: 0xFFAF2C21, onLight: 0xFFFFFFFF, dark: 0xFFBD3A2D, onDark: 0xFFFFFFFF);

Future<void> _pump(WidgetTester t, Widget child,
    {Scheme scheme = Scheme.whitePaper, Map<String, Object> saved = const {}}) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      coverColorProvider.overrideWith((ref, id) => _red),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(scheme),
      home: Scaffold(body: Center(child: child)),
    ),
  ));
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  test('Bangers for titles it can write, the system font for the rest', () {
    String? font(String s) => lookDisplayStyle(s, fontSize: 40).fontFamily;
    for (final s in [
      'Saga #54', 'Pokémon', 'Astérix – Tome 1', '“Año Uno” & Łódź', '',
      'Batman/Superman: World’s Finest…',
    ]) {
      expect(font(s), 'Bangers', reason: s);
    }
    for (final s in ['ワンピース 1', 'Бэтмен #1', 'Αστερίξ', 'One Piece ワンピース']) {
      expect(font(s), isNull, reason: s);
    }
  });

  testWidgets('the cover\'s corner beside the cut taps the cover', (t) async {
    final taps = <String>[];
    await _pump(
      t,
      SizedBox(
        width: 300,
        height: 300,
        child: Stack(children: [
          Positioned.fill(
              child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps.add('cover'))),
          Positioned(
            left: 0, right: 0, bottom: 0, height: 150,
            child: CutPanel.below(
              color: Colors.red,
              child: const SizedBox.expand(),
            ),
          ),
        ]),
      ),
    );
    final panel = t.getRect(find.byType(CutPanel));
    // The cut runs from 64 down on the left to the top on the right.
    await t.tapAt(panel.topLeft + const Offset(5, 5));
    expect(taps, ['cover']);
    await t.tapAt(panel.topRight + const Offset(-5, 10));
    await t.tapAt(panel.center);
    expect(taps, ['cover'], reason: 'the panel itself is not the cover');
  });

  testWidgets('the Stripe takes the cover\'s color for the page it is on',
      (t) async {
    late StripeColors got;
    Widget stripe() => CoverStripe(
        comicId: 'a',
        builder: (_, s) {
          got = s;
          return const SizedBox();
        });
    await _pump(t, stripe());
    expect(got, const StripeColors(Color(0xFFAF2C21), Color(0xFFFFFFFF)));
    await t.pumpWidget(const SizedBox());
    await _pump(t, stripe(), scheme: Scheme.nightPage);
    expect(got, const StripeColors(Color(0xFFBD3A2D), Color(0xFFFFFFFF)));
    await t.pumpWidget(const SizedBox());
    await _pump(
        t,
        CoverStripe(
            comicId: null,
            builder: (_, s) {
              got = s;
              return const SizedBox();
            }));
    expect(got.fill, AppTheme.shopYellow);
  });

  testWidgets('the main button is one labelled button, 58 high, and grows',
      (t) async {
    final handle = t.ensureSemantics();
    var taps = 0;
    Widget button(double scale) => MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: SizedBox(
            width: 500, // the test font is wide
            child: LookButton(
                label: 'Turn the page',
                semanticLabel: 'Read Saga #54',
                colors: const StripeColors(Colors.red, Colors.white),
                onTap: () => taps++)));
    await _pump(t, button(1));
    expect(t.getSize(find.byType(LookButton)).height, 58);
    expect(find.bySemanticsLabel('Read Saga #54'), findsOneWidget);
    await t.tap(find.byType(LookButton));
    expect(taps, 1);
    await _pump(t, button(3));
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byType(LookButton)).height, greaterThan(100));
    handle.dispose();
  });

  testWidgets('the tag is yellow, or the picked accent with text that reads',
      (t) async {
    Color fill() => ((t
                .widget<Container>(find.descendant(
                    of: find.byType(LookTag), matching: find.byType(Container)))
                .decoration as BoxDecoration)
            .color)!;
    await _pump(t, const LookTag('Offline'));
    expect(fill(), AppTheme.shopYellow);
    await t.pumpWidget(const SizedBox());
    await _pump(t, const LookTag('Offline'), saved: {'accent_preset': 'navy'});
    await t.pump();
    expect(fill(), AppTheme.accentPresets['navy']);
    expect(t.widget<Text>(find.text('Offline')).style!.color, Colors.white);
  });
}
