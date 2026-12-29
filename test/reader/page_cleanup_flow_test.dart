import 'dart:io';
import 'dart:ui' show Size;

import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/services/clean_page_image.dart';
import 'package:comic_reader_app/services/page_cleanup.dart';
import 'package:comic_reader_app/widgets/bubble_pop_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'fake_comic_server.dart';
import 'harness.dart';

/// 500 x 750 with [border] px of paper round a grid of panels.
PageSpec bordered({int left = 50, int top = 60, int right = 50, int bottom = 90}) {
  const w = 500, h = 750;
  final p = img.fill(img.Image(width: w, height: h), color: img.ColorRgb8(244, 238, 222));
  img.fillRect(p,
      x1: left, y1: top, x2: w - right - 1, y2: h - bottom - 1,
      color: img.ColorRgb8(150, 40, 40));
  for (var y = top; y < h - bottom; y += 40) {
    img.fillRect(p,
        x1: left, y1: y, x2: w - right - 1, y2: y + 6, color: img.ColorRgb8(20, 20, 60));
  }
  return PageSpec(w, h, p);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  setUp(() => pageCleanupDefault = true);
  tearDown(() => pageCleanupDefault = const bool.fromEnvironment('CLEANUP'));
  useComicServer(
    () => FakeComicServer()
      ..settings = {'page_fit': 'fitHeight'}
      ..comics['c1'] = List.filled(6, bordered()),
    (s) => server = s,
    () => server,
  );

  /// Width / height of the page images on screen, by page.
  Map<int, Size> images(WidgetTester tester) => {
        for (final e in pageImages.evaluate())
          for (final raw in tester.widgetList<RawImage>(find.descendant(
              of: find.byWidget(e.widget), matching: find.byType(RawImage))))
            if (raw.image case final i?)
              int.parse(RegExp(r'pages/(\d+)').firstMatch(pageUrlOf(e.widget))!.group(1)!):
                  Size(i.width.toDouble(), i.height.toDouble()),
      };

  testWidgets('a bordered page opens without its borders', (tester) async {
    await pumpReader(tester, server: server, tempDir: env);
    await settlePage(tester);
    final page = images(tester)[0]!;
    expect(page.width, inInclusiveRange(400, 415));
    expect(page.height, inInclusiveRange(600, 615));
    await disposeReader(tester);
  });

  testWidgets('turned off while reading, the page is whole again; on again, cut', (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env);
    await settlePage(tester);
    final settings = h.containerOf(tester).read(settingsProvider.notifier);
    final now = h.containerOf(tester).read(settingsProvider).value!;
    expect((now.cropBorders, now.sharpenPages), (true, true), reason: 'on by default');

    settings.save(now.copyWith(cropBorders: false, sharpenPages: false)).ignore();
    await settleUntil(tester, () => images(tester)[0] == const Size(500, 750));
    expect(images(tester)[0], const Size(500, 750));
    settings.save(now).ignore();
    await settleUntil(tester, () => (images(tester)[0]?.width ?? 500) < 450);
    expect(images(tester)[0]!.width, lessThan(450));
    expect(pageReady(tester), isTrue);
    await disposeReader(tester);
  });

  testWidgets('the choice is kept on the device', (tester) async {
    final h = await pumpReader(tester, server: server, tempDir: env,
        extraPrefs: {'reader_crop_borders': false});
    await settlePage(tester);
    final s = h.containerOf(tester).read(settingsProvider).value!;
    expect((s.cropBorders, s.sharpenPages), (false, true));
    expect(images(tester)[0], const Size(500, 750));
    expect(s.toJson().keys, isNot(contains('crop_borders')));
    await disposeReader(tester);
  });

  testWidgets('scroll mode shows cut pages', (tester) async {
    server.settings = {'reading_mode': 'scroll'};
    await pumpReader(tester, server: server, tempDir: env);
    await settleUntil(tester, () => images(tester).isNotEmpty);
    await settleImages(tester, rounds: 5);
    expect(images(tester)[0]!.width, lessThan(450));
    await disposeReader(tester);
  });

  testWidgets('panels found on the whole page pop out in place on the cut one', (tester) async {
    server.settings = {'zoom_mode': 'panels', 'page_fit': 'fitHeight'};
    server.bubbles['c1'] = {
      0: {
        'v': 1, 'w': 1000, 'h': 1500, 'bubbles': [],
        'panels': [[100, 120, 500, 700], [500, 120, 900, 700], [100, 700, 900, 1320]],
      },
    };
    await pumpReader(tester, server: server, tempDir: env);
    await settlePage(tester);
    await settleImages(tester, rounds: 10);
    await tester.tapAt(const Offset(700, 300));
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
    final pop = tester.widget<BubblePopOverlay>(find.byType(BubblePopOverlay));
    expect(pop.pageImage, isA<CleanPageImage>());

    // The page shown: 800 x 600 screen, the cut page as high as the screen.
    final cut = images(tester)[0]!;
    final scale = 600 / cut.height, left = (800 - cut.width * scale) / 2;
    // The panel's corner on the original is at (50, 60) of 500 x 750, a rim
    // inside the cut page's own corner.
    final rimX = pop.onScreen.left - left, rimY = pop.onScreen.top;
    expect(rimX, inInclusiveRange(0, 8));
    expect(rimY, inInclusiveRange(0, 8));
    expect(pop.onScreen.width, closeTo(200 * scale, 1));
    expect(pop.onScreen.height, closeTo(290 * scale, 1));
    // Cut from the same place on the image. (Sidecar pixels are twice these.)
    expect(pop.parts.single.src.left / 2 * scale, closeTo(rimX, 1));
    await disposeReader(tester);
  });

  testWidgets('a balloon pops out in place on the cut page', (tester) async {
    server.settings = {'zoom_mode': 'bubbles', 'page_fit': 'fitHeight'};
    server.bubbles['c1'] = {
      0: {
        'v': 1, 'w': 1000, 'h': 1500, 'panels': [],
        'bubbles': [{'r': [300, 420, 200, 120], 'label': 1}],
      },
    };
    await pumpReader(tester, server: server, tempDir: env);
    await settlePage(tester);
    await settleImages(tester, rounds: 10);
    await tester.tapAt(const Offset(700, 300));
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
    final pop = tester.widget<BubblePopOverlay>(find.byType(BubblePopOverlay));
    final cut = images(tester)[0]!;
    final scale = 600 / cut.height, left = (800 - cut.width * scale) / 2;
    // Its middle is at (200, 240) of the 500 x 750 original; the cut page
    // starts a rim outside (50, 60).
    final mid = pop.onScreen.center;
    expect(mid.dx - left, inInclusiveRange(150 * scale, 158 * scale));
    expect(mid.dy, inInclusiveRange(180 * scale, 188 * scale));
    // And the same spot is taken from the image (sidecar pixels are double).
    final src = pop.parts.single.src.center / 2 * scale;
    expect(src.dx, closeTo(mid.dx - left, 1));
    expect(src.dy, closeTo(mid.dy, 1));
    await disposeReader(tester);
  });

  testWidgets('two pages side by side are cut to one height', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server.comics['c1'] = [
      bordered(),
      bordered(top: 20, bottom: 40),
      bordered(top: 70, bottom: 90),
      bordered(),
    ];
    await pumpReader(tester, server: server, tempDir: env, initialPage: 1,
        extraPrefs: {'reader_page_layout': 'double'});
    await settleUntil(tester, () => images(tester).length == 2);
    await settleImages(tester, rounds: 5);
    final shown = images(tester);
    expect(shown.keys, {1, 2});
    expect(shown[1]!.height, closeTo(shown[2]!.height, 1));
    expect(shown[1]!.width, closeTo(shown[2]!.width, 1));
    expect(shown[1]!.height, greaterThan(690), reason: 'only what both can lose');
    await disposeReader(tester);
  });
}
