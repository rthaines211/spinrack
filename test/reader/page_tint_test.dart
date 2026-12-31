import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/series_direction_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/widgets/reader_aa_panel.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

/// Aa's Page tint and "Direction just for this series", in the real reader.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(5, portraitPage)
      ..settings = {'page_fit': 'fitHeight', 'theme': 'white'},
    (s) => server = s,
    () => server,
  );

  final tint = find.byKey(const Key('reader.tint'));

  /// The color on screen at [at], as the reader paints it.
  Future<Color> colorAt(WidgetTester tester, Offset at) async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    late ByteData bytes;
    late int width;
    await tester.runAsync(() async {
      final ui.Image image = await layer.toImage(const Rect.fromLTWH(0, 0, 800, 600));
      width = image.width;
      bytes = (await image.toByteData())!;
    });
    final i = (at.dy.round() * width + at.dx.round()) * 4;
    return Color.fromARGB(255, bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
  }

  Future<void> openAa(WidgetTester tester) async {
    tester.state<ReaderScreenState>(find.byType(ReaderScreen)).showChrome();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.bySemanticsLabel('Reader settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> pick(WidgetTester tester, String label) async {
    final f = find.descendant(
        of: find.byType(ReaderAaPanel),
        matching: label == 'Direction just for this series'
            ? find.byType(Switch)
            : find.text(label)).at(label == 'Off' ? 1 : 0); // ZOOM's Off is first
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settleImages(tester);
  }

  testWidgets('no tint unless picked', (tester) async {
    await pumpReader(tester, server: server, tempDir: env);
    await settlePage(tester);
    expect(tint, findsNothing);
    await disposeReader(tester);
  });

  testWidgets('warm and night color what is white, night more', (tester) async {
    await pumpReader(tester,
        server: server, tempDir: env, extraPrefs: {'reader_page_tint': 'warm'});
    await settlePage(tester);
    // Beside the page, where the background is white.
    const at = Offset(12, 40);
    final warm = await colorAt(tester, at);
    expect(warm.r, greaterThan(.98));
    expect(warm.b, lessThan(.85));
    await openAa(tester);
    await pick(tester, 'More reader settings');
    await pick(tester, 'Night');
    expect(
        (tester.widget<DecoratedBox>(tint).decoration as BoxDecoration)
            .color!
            .computeLuminance(),
        lessThan(warm.computeLuminance()));
    await pick(tester, 'Off');
    expect(tint, findsNothing);
    await disposeReader(tester);
  });

  testWidgets('the tint is kept on the device and never sent', (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settlePage(tester);
    await openAa(tester);
    await pick(tester, 'More reader settings');
    await pick(tester, 'Night');
    final s = h.containerOf(tester).read(settingsProvider).value!;
    expect(s.pageTint, 'night');
    expect(s.toJson().values, isNot(contains('night')));
    h.containerOf(tester).invalidate(settingsProvider);
    await settleImages(tester);
    expect(h.containerOf(tester).read(settingsProvider).value!.pageTint, 'night');
    await disposeReader(tester);
  });

  testWidgets('the Mac shows no tint', (tester) async {
    isMac = true;
    addTearDown(() => isMac = false);
    await pumpReader(tester,
        server: server, tempDir: env, extraPrefs: {'reader_page_tint': 'night'});
    await settlePage(tester);
    expect(tint, findsNothing);
    await disposeReader(tester);
  });

  testWidgets('RTL, then just for this series: just this one turns right to left',
      (tester) async {
    final h = await pumpReader(tester,
        server: server, tempDir: env, seriesId: 'S');
    await settlePage(tester);
    final c = h.containerOf(tester);
    String everywhere() => c.read(settingsProvider).value!.readingDirection;
    await openAa(tester);
    final only = find.text('Direction just for this series');
    expect(only, findsNothing, reason: 'nothing new for left to right');
    await pick(tester, 'RTL');
    expect(everywhere(), 'rtl', reason: 'as before');
    await pick(tester, 'Direction just for this series');
    expect(c.read(seriesDirectionProvider), {'S': 'rtl'});
    expect(everywhere(), 'ltr');
    // Direction is now this series' alone.
    await pick(tester, 'LTR');
    await pick(tester, 'RTL');
    expect(c.read(seriesDirectionProvider), {'S': 'rtl'});
    expect(everywhere(), 'ltr');
    expect(only, findsOneWidget);
    await pick(tester, 'Direction just for this series');
    expect(c.read(seriesDirectionProvider), isEmpty);
    expect(everywhere(), 'ltr');
    await disposeReader(tester);
  });
}
