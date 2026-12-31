import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/config/shop_colors.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/reader_menu_provider.dart';
import 'package:comic_reader_app/widgets/desktop_sidebar.dart';
import 'package:comic_reader_app/widgets/mac_title_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FirstRun extends MacFirstRunNotifier {
  _FirstRun(this.value);
  final bool? value;
  @override
  bool? build() => value;
}

Route<void> macSettingsLike() => RawDialogRoute<void>(
    barrierColor: null, pageBuilder: (_, _, _) => const Text('settings'));

void main() {
  final titles = <String>[];
  setUp(() {
    isMac = true;
    titles.clear();
  });
  tearDown(() => isMac = false);

  Future<(List<Map>, NavigatorState, ProviderContainer)> pump(WidgetTester t,
      {Size size = const Size(1200, 800),
      Scheme scheme = Scheme.macPaper,
      bool? firstRun = false}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sent = <Map>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        MacTitleBar.channel, (call) async {
      if (call.method == 'titleBar') sent.add(call.arguments as Map);
      if (call.method == 'title') titles.add(call.arguments as String);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(MacTitleBar.channel, null));
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        macFirstRunProvider.overrideWith(() => _FirstRun(firstRun)),
      ],
      child: MaterialApp(
        navigatorKey: nav,
        theme: AppTheme.themeData(scheme),
        navigatorObservers: [MacTitleBar.observer],
        builder: (_, child) => MacTitleBar(child: child!),
        home: const Text('home'),
      ),
    ));
    await t.pumpAndSettle();
    return (
      sent,
      nav.currentState!,
      ProviderScope.containerOf(t.element(find.byType(MacTitleBar)))
    );
  }

  final paper = Scheme.macPaper.bg.toARGB32();

  testWidgets('ink over the sidebar, paper over the rest', (t) async {
    final (sent, _, _) = await pump(t);
    expect(sent, hasLength(1));
    expect(sent.single, {
      'split': desktopSidebarWidth,
      'left': 0xFF1B1720,
      'right': paper,
      'dark': false,
    });
  });

  testWidgets('hidden or narrow, the ink is as wide as the rail', (t) async {
    final (sent, _, c) = await pump(t);
    c.read(sidebarVisibleProvider.notifier).toggle();
    await t.pump();
    expect((sent.last['split'], sent.last['right']), (DesktopRail.width, paper));
    c.read(sidebarVisibleProvider.notifier).toggle();
    await t.pump();
    expect(sent.last['split'], desktopSidebarWidth);
    t.view.physicalSize = const Size(800, 800); // the narrow rail
    await t.pump();
    expect(sent.last['split'], DesktopRail.width);
  });

  for (final firstRun in [true, null]) {
    testWidgets('first run $firstRun has no sidebar', (t) async {
      final (sent, _, _) = await pump(t, firstRun: firstRun);
      expect(sent.single['split'], 0.0);
    });
  }

  testWidgets('black over the reader, back to ink and paper after', (t) async {
    final (sent, nav, _) = await pump(t);
    nav.push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/reader'),
        builder: (_) => const Text('reader')));
    await t.pumpAndSettle();
    expect((sent.last['split'], sent.last['right'], sent.last['dark']),
        (0.0, 0xFF000000, true));
    nav.pop();
    await t.pumpAndSettle();
    expect((sent.last['split'], sent.last['dark']), (desktopSidebarWidth, false));
  });

  testWidgets("a comic's name and the color around its pages, while it is open",
      (t) async {
    final (sent, nav, c) = await pump(t);
    expect(titles, isEmpty);
    nav.push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/reader'),
        builder: (_) => const Text('reader')));
    final window = c.read(readerWindowProvider);
    for (final (color, dark) in const [
      (Color(0xFF000000), true),
      (Color(0xFFF4ECD8), false),
      (Color(0xFFFFFFFF), false),
    ]) {
      window.show(1, (title: 'Saga #1', background: color));
      await t.pumpAndSettle();
      expect((sent.last['split'], sent.last['right'], sent.last['dark']),
          (0.0, color.toARGB32(), dark));
    }
    // The next issue takes over before this one is gone.
    window.show(2, (title: 'Saga #2', background: Colors.black));
    window.leave(1);
    await t.pumpAndSettle();
    expect(titles, ['Saga #1', 'Saga #2']);
    nav.pop();
    window.leave(2);
    await t.pumpAndSettle();
    expect(titles.last, '');
    expect((sent.last['right'], sent.last['dark']), (paper, false));
  });

  for (final scheme in [Scheme.macPaper, Scheme.macInk]) {
    testWidgets('${scheme.dark ? 'ink' : 'paper'}: the bar dims with the page '
        'under a question', (t) async {
      final (sent, nav, _) = await pump(t, scheme: scheme);
      final before = sent.single;
      showDialog<void>(
          context: nav.context, builder: (_) => const AlertDialog());
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      final barrier = find.byType(ModalBarrier).last;
      Color over() => t
          .widget<ColoredBox>(find.descendant(
              of: barrier, matching: find.byType(ColoredBox)))
          .color;
      void same() {
        for (final (key, color) in [
          ('left', const Color(0xFF1B1720)),
          ('right', scheme.bg),
        ]) {
          final own = key == 'left' ? Color(before['left'] as int) : color;
          expect(sent.last[key], Color.alphaBlend(over(), own).toARGB32(),
              reason: key);
        }
        expect(sent.last['dark'], scheme.dark);
        expect(sent.last['split'], desktopSidebarWidth);
      }

      expect(over().a, greaterThan(0));
      expect(over().a, lessThan(Colors.black54.a));
      same(); // half way
      await t.pumpAndSettle();
      expect(over().a, closeTo(Colors.black54.a, 0.01));
      same();
      nav.pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      same(); // on its way out
      await t.pumpAndSettle();
      expect(sent.last, before);
    });
  }

  testWidgets('a panel that lets the page show leaves the bar alone', (t) async {
    final (sent, nav, _) = await pump(t);
    nav.push(macSettingsLike());
    await t.pumpAndSettle();
    expect(sent, hasLength(1));
  });

  testWidgets('two boxes dim twice, and taking them away brings it back',
      (t) async {
    final (sent, nav, _) = await pump(t);
    final before = sent.single;
    for (var i = 0; i < 2; i++) {
      showDialog<void>(
          context: nav.context, builder: (_) => const AlertDialog());
      await t.pumpAndSettle();
    }
    expect(
        sent.last['right'],
        Color.alphaBlend(Colors.black54,
                Color.alphaBlend(Colors.black54, Scheme.macPaper.bg))
            .toARGB32());
    nav.popUntil((r) => r.isFirst);
    await t.pumpAndSettle();
    expect(sent.last, before);
  });

  testWidgets('an unanswered channel is fine', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        macFirstRunProvider.overrideWith(() => _FirstRun(false)),
      ],
      child: const MaterialApp(home: MacTitleBar(child: SizedBox())),
    ));
    await t.pump();
    expect(t.takeException(), isNull);
  });

  group('ShopColors', () {
    for (final scheme in [Scheme.macPaper, Scheme.macInk]) {
      for (final accent in AppTheme.accentPresets.entries) {
        test('${scheme.dark ? 'ink' : 'paper'}, ${accent.key}: all text reads', () {
          final c = ShopColors.of(scheme, accent.value);
          final pairs = <String, (Color, Color)>{
            'text on the page': (c.tx, c.bg),
            'second text on the page': (c.t2, c.bg),
            'text on a card': (c.tx, c.card),
            'second text on a card': (c.t2, c.card),
            'text on a button': (c.tx, c.button),
            'shelf label': (c.t2, c.strip),
            'sidebar': (ShopColors.onSideDim, c.side),
            'selected row': (ShopColors.onSide, c.sideSelected),
            'selected icon': (c.sideAccent, c.sideSelected),
            'open sign': (ShopColors.onSign, c.sign),
            'open sign, second line': (ShopColors.onSignDim, c.sign),
            'closed sign': (ShopColors.onSign, c.closedSign),
            'primary button': (c.onAccent, c.accent),
          };
          for (final p in pairs.entries) {
            expect(Scheme.contrast(p.value.$1, p.value.$2),
                greaterThanOrEqualTo(4.5),
                reason: p.key);
          }
        });
      }
    }

    test('the default blue is the design\'s', () {
      final light = ShopColors.of(Scheme.macPaper, AppTheme.accent);
      expect(HSLColor.fromColor(light.sign).hue,
          closeTo(HSLColor.fromColor(const Color(0xFF0B5FBF)).hue, 4));
    });
  });
}
