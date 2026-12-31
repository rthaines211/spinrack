import 'dart:ui';

import 'package:comic_reader_app/services/spread_pairing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const p = Size(650, 1000);
  const l = Size(1300, 1000);

  test('cover alone then pairs', () {
    expect(pairPages([p, p, p, p, p]), [[0], [1, 2], [3, 4]]);
  });
  test('spread alone', () {
    expect(pairPages([p, p, p, l, p, p]), [[0], [1, 2], [3], [4, 5]]);
  });
  test('portrait page before a spread stays alone', () {
    expect(pairPages([p, p, l, p]), [[0], [1], [2], [3]]);
  });
  test('unknown sizes count as portrait', () {
    expect(pairPages([null, null, null]), [[0], [1, 2]]);
  });
  test('odd tail, empty, unitOf', () {
    expect(pairPages([p, p, p, p]), [[0], [1, 2], [3]]);
    expect(pairPages([]), <List<int>>[]);
    expect(unitOf([[0], [1, 2], [3]], 2), 1);
  });
  test('unitRects: two pages meet in the middle, each as large as fits', () {
    const view = Size(1200, 800);
    expect(unitRects([p, p], view), const [
      Rect.fromLTWH(80, 0, 520, 800),
      Rect.fromLTWH(600, 0, 520, 800),
    ]);
    // Wide pages are held to their half; different sizes each fit their own.
    expect(unitRects([const Size(600, 600), p], view), const [
      Rect.fromLTWH(0, 100, 600, 600),
      Rect.fromLTWH(600, 0, 520, 800),
    ]);
  });
  test('unitRects: one page is centered, an unknown one fills its share', () {
    const view = Size(1200, 800);
    expect(unitRects([l], view), const [Rect.fromLTWH(80, 0, 1040, 800)]);
    expect(unitRects([null, null], view), const [
      Rect.fromLTWH(0, 0, 600, 800),
      Rect.fromLTWH(600, 0, 600, 800),
    ]);
  });
  test('a page put alone shifts the pairs after it, up to a landscape page', () {
    expect(shiftPoint([p, p, p, p, p], 4), 1);
    expect(pairPages([p, p, p, p, p], alone: {1}), [[0], [1], [2, 3], [4]]);
    final sizes = [p, p, p, l, p, p, p];
    expect(shiftPoint(sizes, 1), 1);
    expect(shiftPoint(sizes, 5), 4);
    expect(pairPages(sizes, alone: {4}), [[0], [1, 2], [3], [4], [5, 6]]);
  });
}
