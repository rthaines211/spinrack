import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'spread_detector.dart';

/// Groups pages into reading units of 1-2 page indices: the cover alone, a
/// landscape page alone, the rest paired in order. A portrait page that would
/// pair across a landscape page stays alone. Unknown sizes count as portrait.
/// A page in [alone] gets no partner either, so the pairs after it shift by one.
List<List<int>> pairPages(List<Size?> sizes, {Set<int> alone = const {}}) {
  bool wide(int i) {
    final s = sizes[i];
    return s != null && isSpread(s.width.round(), s.height.round());
  }

  final units = <List<int>>[];
  var i = 0;
  while (i < sizes.length) {
    if (i == 0 || alone.contains(i) || wide(i) || i + 1 >= sizes.length || wide(i + 1)) {
      units.add([i]);
      i++;
    } else {
      units.add([i, i + 1]);
      i += 2;
    }
  }
  return units;
}

/// The page to put alone, or to pair again, to shift the pairs around [page] by
/// one: the first after the cover or after the landscape page before it. A
/// landscape page starts the pairs again, so those on its other side stay.
int shiftPoint(List<Size?> sizes, int page) {
  for (var i = page; i > 0; i--) {
    final s = sizes[i];
    if (s != null && isSpread(s.width.round(), s.height.round())) return i + 1;
  }
  return 1;
}

/// Index of the unit holding [page] (0 when none does).
int unitOf(List<List<int>> units, int page) {
  final i = units.indexWhere((u) => u.contains(page));
  return i < 0 ? 0 : i;
}

/// Where a unit's pages sit in [viewport], given their sizes left to right as
/// shown: one page centered, two meeting at the middle, each as large as its
/// half allows. An unknown size counts as filling its share.
List<Rect> unitRects(List<Size?> shown, Size viewport) {
  final w = viewport.width / shown.length;
  return [
    for (final (i, s) in shown.indexed)
      if (s == null || s.isEmpty)
        Rect.fromLTWH(i * w, 0, w, viewport.height)
      else
        () {
          final k = math.min(w / s.width, viewport.height / s.height);
          final pw = s.width * k, ph = s.height * k;
          final left = shown.length == 1
              ? (w - pw) / 2
              : i == 0
                  ? w - pw
                  : w;
          return Rect.fromLTWH(left, (viewport.height - ph) / 2, pw, ph);
        }(),
  ];
}
