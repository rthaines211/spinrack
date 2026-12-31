import 'dart:typed_data';
import 'dart:ui';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/services/panel_detector.dart';
import 'package:comic_reader_app/services/panel_refine.dart';
import 'package:flutter_test/flutter_test.dart';

const w = 440, h = 640;

/// A page in the model's 640 square: [art] in a mid grey on [paper].
Uint8List picture(List<Rect> art, {int paper = 255, List<Rect> white = const []}) {
  final px = Uint8List(640 * 640 * 4)..fillRange(0, 640 * 640 * 4, 114);
  void fill(Rect r, int v) {
    for (var y = r.top.toInt(); y < r.bottom; y++) {
      px.fillRange((y * 640 + r.left.toInt()) * 4, (y * 640 + r.right.toInt()) * 4, v);
    }
  }

  fill(const Rect.fromLTWH(0, 0, 440, 640), paper);
  for (final a in art) {
    fill(a, 90);
  }
  for (final a in white) {
    fill(a, paper);
  }
  return px;
}

/// Art from edge to edge: no color of it is a paper's.
Uint8List fullBleed() {
  final px = picture(const []);
  for (var y = 0; y < 640; y++) {
    for (var x = 0; x < 440; x++) {
      px[(y * 640 + x) * 4] = (x ~/ 20 * 53) % 250;
      px[(y * 640 + x) * 4 + 1] = (y ~/ 20 * 71) % 250;
    }
  }
  return px;
}

List<Rect> refine(Uint8List px, List<Rect> boxes) =>
    refinePanels(px, stride: 640, w: w, h: h, boxes: boxes)..sort((a, b) => a.top == b.top ? a.left.compareTo(b.left) : a.top.compareTo(b.top));

void main() {
  const top = Rect.fromLTRB(20, 20, 420, 300);
  const left = Rect.fromLTRB(20, 312, 210, 620), right = Rect.fromLTRB(222, 312, 420, 620);

  test("a panel goes out to its gutters, so its edges aren't cut off", () {
    final out = refine(picture([top, left, right]), [
      const Rect.fromLTRB(32, 26, 410, 290),
      const Rect.fromLTRB(12, 320, 200, 612),
      const Rect.fromLTRB(230, 318, 414, 626),
    ]);
    expect(out, [top, left, right]);
  });

  test('a big panel the model passed over is found', () {
    expect(refine(picture([top, left, right]), [left, right]), [top, left, right]);
  });

  test('the same on black gutters', () {
    expect(refine(picture([top, left, right], paper: 5), [left, right]), [top, left, right]);
  });

  test('one box over two panels becomes two', () {
    expect(refine(picture([top, left, right]), [top, left.expandToInclude(right)]), [top, left, right]);
  });

  test('panels that touch stay the two the model saw, and none of the art is left out', () {
    const both = Rect.fromLTRB(20, 312, 420, 620);
    final out = refine(picture([top, both]), [top, const Rect.fromLTRB(26, 318, 220, 614)]);
    expect(out, [top, const Rect.fromLTRB(20, 312, 220, 620), const Rect.fromLTRB(220, 312, 420, 620)]);
  });

  test('a white balloon in a panel is not a gutter', () {
    final px = picture([top, left, right], white: [const Rect.fromLTRB(100, 60, 340, 140)]);
    expect(refine(px, [left, right]), [top, left, right]);
  });

  test("a page number or a signature isn't a panel", () {
    final px = picture([top, left, right, const Rect.fromLTRB(210, 626, 230, 636)]);
    expect(refine(px, [top, left, right]), [top, left, right]);
  });

  test('a drawing with no frame, in pieces, is one step', () {
    const cat = Rect.fromLTRB(80, 440, 140, 560), mouse = Rect.fromLTRB(300, 460, 360, 560);
    final out = refine(picture([top, cat, mouse]), [top]);
    expect(out, hasLength(2));
    expect(out.last.expandToInclude(cat.expandToInclude(mouse)), out.last);
    expect(out.last.top, greaterThan(top.bottom));
  });

  test('art to every edge and no gutters: the model, with room to spare', () {
    final px = fullBleed();
    final out = refine(px, [const Rect.fromLTRB(20, 20, 420, 300), const Rect.fromLTRB(20, 330, 420, 620)]);
    expect(out.first.top, lessThan(20));
    expect(out, hasLength(2));
  });

  test('dark art that runs into black gutters leaves no pieces', () {
    // A night scene: the model's one panel, with lit bits in the dark around it.
    const moon = Rect.fromLTRB(60, 340, 150, 450), lamp = Rect.fromLTRB(260, 470, 380, 600);
    expect(refine(picture([top, moon, lamp, const Rect.fromLTRB(110, 400, 290, 520)], paper: 5), [top, left, right]), [top, left, right]);
  });

  test('a caption or two on a full-page picture is no panel', () {
    final px = picture([const Rect.fromLTRB(20, 20, 260, 70), const Rect.fromLTRB(180, 560, 420, 610)], paper: 5);
    expect(refine(px, const []), isEmpty);
  });

  test('a box over a row is cut at its black gutters, also where a balloon crosses one', () {
    final px = picture([top, left, right, const Rect.fromLTRB(180, 330, 250, 350)], paper: 5);
    final out = refine(px, [top, left.expandToInclude(right)]);
    expect(out, hasLength(3));
    expect(out[1].right, closeTo(left.right, 1));
    expect(out[2].left, closeTo(right.left, 1));
  });

  group('order', () {
    test('slanted panels keep their row', () {
      // Boxes round four slanted panels over a row of two (Pepper&Carrot 6, page 4).
      final row = [
        const Rect.fromLTRB(41, 184, 319, 687), const Rect.fromLTRB(238, 216, 497, 678),
        const Rect.fromLTRB(502, 184, 791, 687), const Rect.fromLTRB(728, 200, 951, 678),
        const Rect.fromLTRB(41, 720, 500, 1300), const Rect.fromLTRB(520, 720, 951, 1300),
      ];
      expect(orderPanels(row.reversed.toList(), width: 992, height: 1401, slanted: true), row);
      final mirrored = [for (final r in row) Rect.fromLTRB(992 - r.right, r.top, 992 - r.left, r.bottom)];
      expect(orderPanels(mirrored.reversed.toList(), width: 992, height: 1401, slanted: true, rtl: true), mirrored);
    });

    test('a wide page with a panel across its middle is one page', () {
      const a = Rect.fromLTRB(0, 0, 480, 200), b = Rect.fromLTRB(500, 0, 990, 200), c = Rect.fromLTRB(0, 220, 990, 600);
      expect(orderPanels([c, b, a], width: 992, height: 629, slanted: true), [a, b, c]);
    });

    test('two pages side by side still read one page at a time', () {
      const l1 = Rect.fromLTRB(0, 0, 480, 300), l2 = Rect.fromLTRB(0, 320, 480, 600);
      const r1 = Rect.fromLTRB(500, 0, 990, 300), r2 = Rect.fromLTRB(500, 320, 990, 600);
      expect(orderPanels([r2, l2, r1, l1], width: 992, height: 629, slanted: true), [l1, l2, r1, r2]);
    });
  });

  test("the Mac keeps the model's own boxes, and its saved ones", () {
    expect(panelModel, isNot('yolox-s-2'));
    isMac = true;
    addTearDown(() => isMac = false);
    expect(panelModel, 'yolox-s-2');
  });
}
