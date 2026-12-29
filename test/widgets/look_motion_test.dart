import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/widgets/focus_tap.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/look_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences _prefs;

Widget _app(Widget home, {bool still = false}) => ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(_prefs)],
      child: MaterialApp(
        theme: AppTheme.themeData(Scheme.whitePaper).copyWith(
          platform: TargetPlatform.iOS,
          pageTransitionsTheme: const PageTransitionsTheme(
              builders: {TargetPlatform.iOS: LookPageTransitions()}),
        ),
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: child!),
        home: home,
      ),
    );

double _opacity(WidgetTester t, Finder child) => t
    .widgetList<FadeTransition>(
        find.ancestor(of: child, matching: find.byType(FadeTransition)))
    .first
    .opacity
    .value;

class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int n = 0;
  @override
  Widget build(BuildContext context) => TextButton(
      onPressed: () => setState(() => n++), child: Text('count $n'));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  testWidgets('something new comes in, and Reduce Motion shows it at once',
      (t) async {
    const child = LookEnter(from: Offset(0, 20), child: Text('panel'));
    await t.pumpWidget(_app(const Scaffold(body: child)));
    expect(_opacity(t, find.text('panel')), 0);
    await t.pump(const Duration(milliseconds: 110));
    expect(_opacity(t, find.text('panel')), inExclusiveRange(.3, 1));
    await t.pump(lookMove);
    expect(_opacity(t, find.text('panel')), 1);

    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(_app(const Scaffold(body: child), still: true));
    expect(_opacity(t, find.text('panel')), 1);
  });

  testWidgets('tabs keep their state, and take a tap while they move',
      (t) async {
    final index = ValueNotifier(0);
    await t.pumpWidget(_app(Scaffold(
      body: ValueListenableBuilder(
        valueListenable: index,
        builder: (context, i, _) => LookTabs(
            index: i, children: const [_Counter(), Center(child: _Counter())]),
      ),
    )));
    await t.tap(find.text('count 0'));
    index.value = 1;
    await t.pump();
    await t.pump(const Duration(milliseconds: 20));
    expect(t.hasRunningAnimations, isTrue);
    await t.tap(find.text('count 0'));
    await t.pumpAndSettle();
    expect(find.text('count 1'), findsOne);
    index.value = 0;
    await t.pumpAndSettle();
    expect(find.text('count 1'), findsOne);
  });

  testWidgets('a press gives, and one that slides off does nothing',
      (t) async {
    var taps = 0;
    await t.pumpWidget(_app(Scaffold(
      body: Column(children: [
        LookPress(
            onTap: () => taps++, child: const SizedBox.square(dimension: 100)),
        LookRow('Row', onTap: () => taps++),
      ]),
    )));
    double scale() =>
        t.widget<AnimatedScale>(find.descendant(
            of: find.byType(LookPress),
            matching: find.byType(AnimatedScale))).scale;
    final press = await t.startGesture(t.getCenter(find.byType(LookPress)));
    await t.pump(const Duration(milliseconds: 150));
    expect(scale(), lessThan(1));
    await press.moveBy(const Offset(0, 300));
    await t.pump();
    expect(scale(), 1);
    await press.up();
    expect(taps, 0);
    await t.tap(find.byType(LookPress));
    await t.tap(find.text('Row'));
    await t.pumpAndSettle();
    expect(taps, 2);
    expect(t.widget<FocusTap>(find.byType(FocusTap)).pressedColor, isNotNull);
  });

  testWidgets('a cover flies from its tile into the page and back', (t) async {
    const tile = Key('tile'), page = Key('page');
    await t.pumpWidget(_app(Builder(
      builder: (context) => Scaffold(
        body: Align(
          alignment: Alignment.bottomRight,
          child: SizedBox(
            width: 100,
            height: 150,
            child: LookPress(
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 300,
                      height: 400,
                      child: LookSeriesHero(
                        seriesId: 's',
                        landing: (axis: Axis.horizontal, cut: 34, overlap: 24),
                        child: ColoredBox(key: page, color: Colors.blue),
                      ),
                    ),
                  ),
                ),
              )),
              child: const LookSeriesHero(
                  seriesId: 's',
                  child: ColoredBox(key: tile, color: Colors.red)),
            ),
          ),
        ),
      ),
    )));
    final from = t.getRect(find.byKey(tile));
    await t.tap(find.byKey(tile));
    await t.pump();
    await t.pump(const Duration(milliseconds: 190));
    final flying = t.getRect(find.byKey(tile));
    expect(flying.width, inExclusiveRange(from.width, 300));
    expect(flying.left, lessThan(from.left));
    await t.pumpAndSettle();
    expect(t.getRect(find.byKey(page)), const Rect.fromLTWH(0, 0, 300, 400));

    // Swiping back takes the cover along.
    final swipe = await t.startGesture(const Offset(5, 300));
    await swipe.moveBy(const Offset(60, 0));
    await swipe.moveBy(const Offset(300, 0));
    await t.pump();
    expect(find.byKey(tile), findsOne);
    await swipe.moveBy(const Offset(300, 0));
    await swipe.up();
    await t.pumpAndSettle();
    expect(t.getRect(find.byKey(tile)), from);
    expect(find.byKey(page), findsNothing);
  });

  testWidgets('a page has its ink edge only while it moves', (t) async {
    await t.pumpWidget(_app(Builder(
        builder: (context) => Scaffold(
            body: TextButton(
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('next')))),
                child: const Text('go'))))));
    Finder edge() => find.byWidgetPredicate((w) =>
        w is ColoredBox && w.color == Scheme.whitePaper.ink);
    expect(edge(), findsNothing);
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    expect(edge(), findsOne);
    await t.pumpAndSettle();
    expect(edge(), findsNothing);
    expect(find.text('next'), findsOne);
  });

  testWidgets('the highlight slides to the choice made', (t) async {
    var value = 0;
    Widget page({bool still = false}) => _app(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => LookSegments(
              options: const [(0, 'A'), (1, 'B'), (2, 'C')],
              value: value,
              onChanged: (v) => set(() => value = v),
            ),
          ),
        ),
        still: still);
    double left() => t
        .getTopLeft(find.descendant(
            of: find.byType(AnimatedAlign), matching: find.byType(ColoredBox)))
        .dx;
    await t.pumpWidget(page());
    final start = left();
    await t.tap(find.text('C'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    final mid = left();
    await t.pumpAndSettle();
    expect(mid, inExclusiveRange(start, left()));

    await t.pumpWidget(page(still: true));
    await t.tap(find.text('A'));
    await t.pump();
    await t.pump();
    expect(left(), start);
  });
}
