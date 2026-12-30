import 'dart:async';
import 'dart:typed_data';

import 'package:comic_reader_app/services/clean_page_image.dart';
import 'package:comic_reader_app/services/page_cleanup.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Bars of ink and color inside [left], [top], [right], [bottom] of paper.
Uint8List page(int w, int h,
    {int left = 0, int top = 0, int right = 0, int bottom = 0, int blur = 0}) {
  var p = img.fill(img.Image(width: w, height: h), color: img.ColorRgb8(245, 240, 225));
  for (var y = top; y < h - bottom; y++) {
    for (var x = left; x < w - right; x++) {
      final ink = ((x - left) ~/ 14 + (y - top) ~/ 22).isEven;
      p.setPixelRgb(x, y, ink ? 20 : 200, ink ? 20 : 90, ink ? 30 : 60);
    }
  }
  if (blur > 0) p = img.gaussianBlur(p, radius: blur);
  return Uint8List.fromList(img.encodePng(p, level: 1));
}

Future<CleanPageInfo> load(ImageProvider p) {
  final done = Completer<CleanPageInfo>();
  p.resolve(ImageConfiguration.empty).addListener(ImageStreamListener(
        (info, _) => done.complete(info as CleanPageInfo),
        onError: done.completeError,
      ));
  return done.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const on = PageCleanup();
  setUp(() {
    PaintingBinding.instance.imageCache.clear();
    CleanPageImage.forget();
  });

  test('cuts the borders and says which part is left', () async {
    final bytes = page(600, 900, left: 60, top: 70, right: 48, bottom: 80);
    final info = await load(CleanPageImage(MemoryImage(bytes), on));
    expect(info.image.width, inInclusiveRange(492, 512));
    expect(info.image.height, inInclusiveRange(750, 768));
    expect(info.part.left * 600, inInclusiveRange(48, 60));
    expect(info.part.top * 900, inInclusiveRange(58, 70));
    expect(info.part.width * 600, closeTo(info.image.width, 0.01));
    expect(info.part.height * 900, closeTo(info.image.height, 0.01));
    expect(info.sharpened, isFalse, reason: 'sharp line art');
  });

  test('a page with nothing to clean is its own image', () async {
    final memory = MemoryImage(page(600, 900));
    final info = await load(CleanPageImage(memory, on));
    expect((info.image.width, info.image.height), (600, 900));
    expect(info.part, CleanPageInfo.wholePage);
    expect(info.sharpened, isFalse);
  });

  test('cropping off keeps the borders', () async {
    final bytes = page(600, 900, left: 60, top: 70, right: 48, bottom: 80);
    final info = await load(
        CleanPageImage(MemoryImage(bytes), const PageCleanup(crop: false)));
    expect((info.image.width, info.image.height), (600, 900));
  });

  test('a soft page gets steeper edges, unless sharpening is off', () async {
    Future<double> steps(ImageInfo i) async {
      final (px, _, _) = await CleanPageImage.lookSheet(i.image);
      return edgeSteps(px, stride: 768, offset: 768 * 420 * 4, tile: 96, count: 8)!;
    }

    final soft = MemoryImage(page(600, 900, blur: 3));
    final before = await load(CleanPageImage(soft, const PageCleanup(sharpen: false)));
    final after = await load(CleanPageImage(soft, on));
    expect(before.sharpened, isFalse);
    expect(after.sharpened, isTrue);
    expect((after.image.width, after.image.height), (600, 900));
    expect(await steps(after), greaterThan(await steps(before) * 1.3));
  });

  test('two pages shown together are cut to one size', () async {
    final a = MemoryImage(page(600, 900, left: 60, top: 70, right: 48, bottom: 80));
    final b = MemoryImage(page(600, 900, left: 40, top: 40, right: 40, bottom: 100));
    final both = await Future.wait([
      load(CleanPageImage(a, on, mate: b)),
      load(CleanPageImage(b, on, mate: a)),
    ]);
    expect(both[0].image.height, closeTo(both[1].image.height, 1));
    expect(both[0].image.width, closeTo(both[1].image.width, 1));
    expect(both[0].part.top, closeTo(both[1].part.top, 0.002));
    expect(both[0].part.top * 900, lessThan(40));
  });

  test('a pair where one page has no borders is left alone', () async {
    final a = MemoryImage(page(600, 900, left: 60, top: 70, right: 48, bottom: 80));
    final b = MemoryImage(page(600, 900));
    // The partner isn't being shown here: it's read for this.
    final info = await load(CleanPageImage(a, on, mate: b));
    expect((info.image.width, info.image.height), (600, 900));
  });

  test('a page that does not load is an error, and is tried again', () async {
    final broken = CleanPageImage(MemoryImage(Uint8List.fromList([1, 2, 3])), on);
    await expectLater(load(broken), throwsA(anything));
    await pumpEventQueue();
    expect(PaintingBinding.instance.imageCache.containsKey(broken), isFalse);
  });

  test('a page let go while it loads is dropped quietly', () async {
    final p = CleanPageImage(MemoryImage(page(600, 900, left: 60, top: 70, right: 60, bottom: 80)), on);
    final stream = p.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((_, _) => fail('was let go'));
    stream.addListener(listener);
    stream.removeListener(listener);
    PaintingBinding.instance.imageCache.clear();
    await Future<void>.delayed(const Duration(seconds: 1));
  });
}
