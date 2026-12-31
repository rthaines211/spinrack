import 'dart:math';
import 'dart:typed_data';

import 'package:comic_reader_app/services/page_cleanup.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Rgb = (int, int, int);
const white = (255, 255, 255), cream = (243, 236, 218), black = (12, 12, 14);

/// A small page to look at: [paper], with busy art inside the borders (in
/// pixels of the 280 x 420 page).
class Page {
  Page({this.w = 280, this.h = 420, this.paper = white}) : px = Uint8List(w * h * 4) {
    fill(0, 0, w, h, paper);
  }
  final int w, h;
  final Rgb paper;
  final Uint8List px;
  final _random = Random(3);

  void dot(int x, int y, Rgb c) => px.setAll((y * w + x) * 4, [c.$1, c.$2, c.$3, 255]);

  void fill(int l, int t, int r, int b, Rgb c) {
    for (var y = t; y < b; y++) {
      for (var x = l; x < r; x++) {
        dot(x, y, c);
      }
    }
  }

  void art(int left, int top, int right, int bottom) {
    for (var y = top; y < h - bottom; y++) {
      for (var x = left; x < w - right; x++) {
        dot(x, y, (_random.nextInt(256), 60, _random.nextInt(200)));
      }
    }
  }

  void grain(int by) {
    for (var i = 0; i < px.length; i++) {
      if (i % 4 != 3) px[i] = (px[i] + _random.nextInt(2 * by + 1) - by).clamp(0, 255);
    }
  }

  Borders? find({int? pageWidth, int? pageHeight}) => findBorders(px, w, h,
      stride: w, pageWidth: pageWidth ?? w * 7, pageHeight: pageHeight ?? h * 7);
}

void main() {
  group('borders', () {
    void expectCut(Borders? b, double l, double t, double r, double bottom) {
      expect(b, isNotNull);
      // Never into the art, and close to it.
      for (final (got, art) in [(b!.left, l), (b.top, t), (b.right, r), (b.bottom, bottom)]) {
        expect(got, lessThan(art));
        expect(got, greaterThan(art - 0.016));
      }
    }

    test('white margins go, down to a thin rim', () {
      final p = Page()..art(28, 30, 20, 42);
      expectCut(p.find(), 28 / 280, 30 / 420, 20 / 280, 42 / 420);
    });

    test('yellowed, grainy paper is a border too', () {
      final p = Page(paper: (214, 192, 145))
        ..art(28, 30, 20, 42)
        ..grain(14);
      expectCut(p.find(), 28 / 280, 30 / 420, 20 / 280, 42 / 420);
    });

    test('an edge of scanner bed in front of the paper goes with it', () {
      final p = Page(paper: cream)..art(28, 30, 28, 42);
      p.fill(0, 0, 280, 4, black);
      p.fill(0, 0, 5, 420, black);
      p.fill(276, 0, 280, 420, black);
      expectCut(p.find(), 28 / 280, 30 / 420, 28 / 280, 42 / 420);
    });

    test('a page number in the margin stays', () {
      final p = Page()..art(28, 30, 28, 42);
      p.fill(136, 400, 144, 406, black);
      final b = p.find()!;
      expect(1 - b.bottom, greaterThan(406 / 420));
      expect(b.top, greaterThan(0.05));
    });

    test('so does one of a single thin digit', () {
      // A "1" is a pixel wide on the small copy.
      final p = Page()..art(28, 30, 28, 42);
      p.fill(140, 400, 141, 403, black);
      expect(1 - p.find()!.bottom, greaterThan(403 / 420));
      // In the corner, beside the art as well as under it.
      final q = Page()..art(28, 30, 28, 42);
      q.fill(262, 390, 263, 393, black);
      final b = q.find()!;
      expect(1 - b.right, greaterThan(263 / 280));
      expect(1 - b.bottom, greaterThan(393 / 420));
    });

    test('a speck of dust does not hold the border', () {
      final p = Page()..art(28, 30, 28, 42);
      p.dot(100, 10, black);
      p.fill(180, 12, 182, 14, black);
      expect(p.find()!.top, greaterThan(0.05));
    });

    test('art to the edge is left alone', () {
      expect((Page()..art(0, 0, 0, 0)).find(), isNull);
    });

    test('art that runs off two sides is left alone', () {
      expect((Page(paper: cream)..art(0, 30, 28, 0)).find(), isNull);
      expect((Page(paper: cream)..art(28, 0, 28, 0)).find(), isNull);
    });

    test('a flat blue sky is not a border', () {
      expect((Page(paper: (176, 208, 240))..art(28, 40, 28, 0)).find(), isNull);
      expect((Page(paper: (176, 208, 240))..art(28, 40, 28, 40)).find(), isNull);
    });

    test('white bars down both sides go', () {
      final b = (Page()..art(20, 0, 20, 0)).find()!;
      expect(b.left, greaterThan(0.05));
      expect(b.right, greaterThan(0.05));
      expect(b.top + b.bottom, 0);
    });

    test('a page that is mostly empty is left alone', () {
      expect(Page().find(), isNull);
      expect((Page()..art(110, 180, 110, 180)).find(), isNull);
      // The last page of a chapter: art on the top half only.
      expect((Page()..art(28, 30, 28, 210)).find(), isNull);
    });

    test('margins too thin to matter are not worth cutting', () {
      expect((Page()..art(3, 3, 3, 3)).find(), isNull);
    });

    test('a webtoon strip keeps its pauses', () {
      final p = Page()..art(28, 60, 28, 60);
      expect(p.find(pageWidth: 800, pageHeight: 2400), isNull);
    });

    test('a page stays taller than wide, a spread wider than tall', () {
      final tall = Page(w: 380)..art(4, 80, 4, 80);
      final a = tall.find()!;
      expect(380 / 420 * keptPart(a).width / keptPart(a).height, lessThan(0.96));
      final wide = Page(w: 460)..art(90, 4, 90, 4);
      final b = wide.find()!;
      expect(460 / 420 * keptPart(b).width / keptPart(b).height, greaterThan(1.04));
    });
  });

  group('two pages side by side', () {
    test('lose the same height and width', () {
      const a = (left: 0.10, top: 0.08, right: 0.02, bottom: 0.05);
      const b = (left: 0.01, top: 0.03, right: 0.05, bottom: 0.09);
      final x = matchBorders(a, b)!, y = matchBorders(b, a)!;
      expect((x.top, x.bottom), (0.03, 0.05));
      expect((y.top, y.bottom), (0.03, 0.05));
      expect(x.left + x.right, closeTo(0.06, 1e-9));
      expect(y.left + y.right, closeTo(0.06, 1e-9));
      expect(x.left / x.right, closeTo(5, 1e-9));
    });

    test('are left alone when one has no borders', () {
      const a = (left: 0.10, top: 0.08, right: 0.02, bottom: 0.05);
      expect(matchBorders(a, null), isNull);
      expect(matchBorders(null, a), isNull);
    });
  });

  group('softness', () {
    /// Tiles of black bars on white, each edge spread over [spread] pixels.
    double softness(double spread) {
      const tile = 96, count = 8, w = tile * count;
      final px = Uint8List(w * tile * 4);
      for (var y = 0; y < tile; y++) {
        for (var x = 0; x < w; x++) {
          final at = (x % 24) - 12.0;
          final v = (127.5 + 127.5 * (6 - at.abs()) / max(0.5, spread / 2)).clamp(0, 255).round();
          px.setAll((y * w + x) * 4, [v, v, v, 255]);
        }
      }
      return findSoftness(px, stride: w, offset: 0, tile: tile, count: count);
    }

    test('sharp line art is left alone', () {
      expect(softness(1), 0);
      expect(softness(2), 0);
    });

    test('soft lines are sharpened, the softer the more', () {
      expect(softness(3.5), greaterThan(0.2));
      expect(softness(5), greaterThan(softness(3.5)));
    });

    test('a page with nothing drawn on it says nothing', () {
      final blank = Uint8List(768 * 96 * 4)..fillRange(0, 768 * 96 * 4, 250);
      expect(findSoftness(blank, stride: 768, offset: 0, tile: 96, count: 8), 0);
    });
  });
}
