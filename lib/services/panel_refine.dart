import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

/// Second look at the panel model's boxes, on the small picture the model was
/// given: the gutters say where a panel really ends and which one the model
/// passed over. Pure, so it can run off the UI isolate. Measured in
/// `docs/guided-zoom.md`; tune it there, not by eye on one page.

/// How much of a line is paper in a gutter, and at most beside it, and how wide
/// a gutter inside a box may be.
const _gutter = 0.88, _art = 0.6, _wideGutter = 16;

/// How much of its box a panel fills when the gutters are dark. Dark art runs
/// into them and comes out in pieces, so there only whole panels count.
const _whole = 0.85;

/// The least a panel takes of the page's area, when only one of the two finds
/// it, and of its sides.
const _minPanel = 0.03, _minSide = 0.06;

/// The size of a leftover's grid square, in picture pixels.
const _cell = 8;

/// The panels on a page, unordered, in picture pixels: what [_found] finds,
/// cut where a straight dark gutter runs right through. [rgba] is [stride]
/// pixels wide; the page is its top-left [w] x [h]. [boxes] are the model's,
/// best first, overlapping ones already dropped.
List<Rect> refinePanels(
  Uint8List rgba, {
  required int stride,
  required int w,
  required int h,
  required List<Rect> boxes,
}) {
  final page = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  final area = _area(page);
  final model = [for (final b in boxes) if (_inter(b, page) > 0) b.intersect(page)];
  final paper = _paperOf(rgba, stride, w, h, model);
  final ink = paper == null ? null : _inkMap(rgba, stride, w, h, paper);
  if (paper == null || ink == null) {
    // No gutters to go by: a little more than the model says, since its boxes
    // often stop short of the frame and would cut words off.
    final pad = 0.012 * math.max(w, h);
    return [for (final b in model) b.inflate(pad).intersect(page)];
  }

  var found = _found(ink, w, h, model, dark: paper.dark);
  // Only dark gutters: on light paper a pale sky or a caption passes for one.
  if (paper.dark) found = [for (final b in found) ..._cut(rgba, stride, b, paper, area)];
  // A few small pieces of a page aren't its panels: a caption or two on a
  // full-page picture.
  if (model.length < 2 && found.fold(0.0, (n, b) => n + _area(b)) < 0.4 * area) return model;
  return found;
}

/// [b], or the panels it holds: a straight line of paper from one side to the
/// other (a balloon may cross it), with art along both sides.
List<Rect> _cut(Uint8List rgba, int stride, Rect b, _Paper paper, double page) {
  for (final down in const [true, false]) {
    final from = (down ? b.left : b.top).ceil(), to = (down ? b.right : b.bottom).floor();
    final start = (down ? b.top : b.left).ceil() + 3, end = (down ? b.bottom : b.right).floor() - 3;
    if (end - start < 20 || to - from < 40) continue;
    double clear(int at) {
      var n = 0;
      for (var i = start; i < end; i++) {
        if (paper.distance(rgba, down ? i * stride + at : at * stride + i) <= paper.tolerance) n++;
      }
      return n / (end - start);
    }

    final line = [for (var i = from; i < to; i++) clear(i)];
    final edge = (line.length * 0.18).ceil();
    for (var i = edge; i < line.length - edge; i++) {
      if (line[i] < _gutter) continue;
      var last = i;
      while (last + 1 < line.length && line[last + 1] >= _gutter) {
        last++;
      }
      if (last - i < _wideGutter && line[i - 4] < _art && line[last + 4] < _art) {
        final cut = from + i.toDouble(), next = from + last + 1.0;
        final one = down ? Rect.fromLTRB(b.left, b.top, cut, b.bottom) : Rect.fromLTRB(b.left, b.top, b.right, cut);
        final two = down ? Rect.fromLTRB(next, b.top, b.right, b.bottom) : Rect.fromLTRB(b.left, next, b.right, b.bottom);
        if (_area(one) >= _minPanel * page && _area(two) >= _minPanel * page) {
          return [..._cut(rgba, stride, one, paper, page), ..._cut(rgba, stride, two, paper, page)];
        }
      }
      i = last;
    }
  }
  return [b];
}

/// The panels as the art's pieces and the model's boxes give them.
List<Rect> _found(Uint8List ink, int w, int h, List<Rect> model, {required bool dark}) {
  final area = w * h.toDouble();
  var blocks = [
    for (final b in _components(_opened(ink, w, h), w, h, diagonal: false))
      if (_area(b.box) >= 0.012 * area && b.box.shortestSide >= _minSide * math.min(w, h)) b,
  ];
  // A block inside another is part of it.
  blocks = [
    for (final a in blocks)
      if (!blocks.any((b) => _area(b.box) > _area(a.box) && _inter(a.box, b.box) > 0.8 * _area(a.box))) a,
  ];

  final inside = [for (final _ in blocks) <Rect>[]];
  final split = <int>{}, taken = <int>{};
  final loose = <Rect>[];
  for (final m in model) {
    final hit = [for (var i = 0; i < blocks.length; i++) if (_inter(m, blocks[i].box) >= 0.6 * _area(blocks[i].box)) i];
    final solid = [for (final i in hit) if (blocks[i].fill >= (dark ? _whole : 0.5) && _area(blocks[i].box) >= 0.12 * _area(m)) i];
    if (solid.length >= 2) {
      split.addAll(solid); // one box over panels with a gutter between them
      continue;
    }
    var best = -1;
    for (var i = 0; i < blocks.length; i++) {
      if (best < 0 || _inter(m, blocks[i].box) > _inter(m, blocks[best].box)) best = i;
    }
    if (best >= 0 && _inter(m, blocks[best].box) >= 0.6 * _area(m)) {
      inside[best].add(m);
    } else {
      loose.add(hit.fold(m, (u, i) => u.expandToInclude(blocks[i].box)));
      taken.addAll(hit);
    }
  }

  final out = <Rect>[], fresh = <_Blob>[];
  for (var i = 0; i < blocks.length; i++) {
    final b = blocks[i].box, ms = inside[i];
    if (split.contains(i)) {
      out.add(b);
    } else if (ms.length == 1 && _iou(ms.single, b) >= 0.6) {
      out.add(dark && blocks[i].fill < _whole ? b.expandToInclude(ms.single) : b);
    } else if (ms.isNotEmpty) {
      out.addAll(dark && blocks[i].fill < _whole ? ms : _share(ms, b, area));
    } else if (!taken.contains(i)) {
      fresh.add(blocks[i]);
    }
  }
  out.addAll(loose);
  // Panels the model passed over, often the biggest on the page.
  final known = [...out];
  for (final f in fresh) {
    if (f.fill >= (dark ? _whole : 0.6) && _area(f.box) >= _minPanel * area && !known.any((o) => _inter(f.box, o) > 0.5 * _area(f.box))) {
      out.add(f.box);
    }
  }
  if (dark) return out;
  out.addAll([
    for (final b in _leftovers(ink, w, h, out))
      if (_area(b) >= _minPanel * area &&
          b.height >= _minSide * h &&
          b.width >= _minSide * w &&
          out.fold(0.0, (n, o) => n + _inter(b, o)) <= 0.15 * _area(b))
        b,
  ]);
  return out;
}

/// The model's boxes inside one block [b] (panels that touch): their outer
/// edges go out to the block's, and what is left of it is one more panel when
/// it is big enough.
List<Rect> _share(List<Rect> boxes, Rect b, double page) {
  double edge(double v, double to, double size) => (v - to).abs() <= 0.05 * size + 4 ? to : v;
  final ms = [
    for (final m in boxes)
      Rect.fromLTRB(
        math.max(edge(m.left, b.left, b.width), b.left),
        math.max(edge(m.top, b.top, b.height), b.top),
        math.min(edge(m.right, b.right, b.width), b.right),
        math.min(edge(m.bottom, b.bottom, b.height), b.bottom),
      ),
  ];
  // Two boxes that make up the block, one of them small: a caption, not a panel.
  if (ms.length == 2) {
    final small = math.min(_area(ms[0]), _area(ms[1]));
    if (small < 0.3 * _area(b) && _area(ms[0]) + _area(ms[1]) - _inter(ms[0], ms[1]) >= 0.7 * _area(b)) return [b];
  }
  final all = ms.reduce((x, y) => x.expandToInclude(y));
  Rect? rest;
  for (final c in [
    Rect.fromLTRB(b.left, b.top, b.right, all.top),
    Rect.fromLTRB(b.left, all.bottom, b.right, b.bottom),
    Rect.fromLTRB(b.left, b.top, all.left, b.bottom),
    Rect.fromLTRB(all.right, b.top, b.right, b.bottom),
  ]) {
    if (c.width <= 0 || c.height <= 0 || _area(c) < 0.2 * _area(b) || _area(c) < _minPanel * page) continue;
    if (rest == null || _area(c) > _area(rest)) rest = c;
  }
  return [...ms, ?rest];
}

/// The page's paper: the color at its edges, or of its gutters.
_Paper? _paperOf(Uint8List rgba, int stride, int w, int h, List<Rect> model) {
  if (w < 16 || h < 16) return null;
  final ring = <int>[
    for (var y = 1; y < 3; y++) for (var x = 0; x < w; x++) ...[y * stride + x, (h - 1 - y) * stride + x],
    for (var x = 1; x < 3; x++) for (var y = 0; y < h; y++) ...[y * stride + x, y * stride + w - 1 - x],
  ];
  final paper = _paper(rgba, ring);
  if (paper.share < 0.5) {
    // Trimmed to the art: the gutters are what the model's panels leave, else white.
    _Paper? gutters;
    if (model.length >= 2) {
      final rest = <int>[
        for (var y = 0; y < h; y++)
          for (var x = 0; x < w; x++)
            if (!model.any((b) => x >= b.left.floor() && x <= b.right.floor() && y >= b.top.floor() && y <= b.bottom.floor()))
              y * stride + x,
      ];
      if (rest.length >= 0.01 * w * h) gutters = _paper(rgba, rest);
    }
    return gutters != null && gutters.share >= 0.35 ? gutters : const _Paper(255, 255, 255, 1, 14);
  }
  return paper;
}

/// 1 where there is art: everything the paper, followed in from the page's
/// edges, doesn't reach (so a white balloon inside a panel is art). Null when
/// no paper shows, as on a page drawn to its edges.
Uint8List? _inkMap(Uint8List rgba, int stride, int w, int h, _Paper paper) {
  final ink = Uint8List(w * h)..fillRange(0, w * h, 1);
  final todo = <int>[];
  void visit(int x, int y) {
    final i = y * w + x;
    if (ink[i] == 0 || paper.distance(rgba, y * stride + x) > paper.tolerance) return;
    ink[i] = 0;
    todo.add(i);
  }

  for (var x = 0; x < w; x++) {
    visit(x, 0);
    visit(x, h - 1);
  }
  for (var y = 0; y < h; y++) {
    visit(0, y);
    visit(w - 1, y);
  }
  var reached = 0;
  while (todo.isNotEmpty) {
    final i = todo.removeLast(), x = i % w, y = i ~/ w;
    reached++;
    if (x > 0) visit(x - 1, y);
    if (x < w - 1) visit(x + 1, y);
    if (y > 0) visit(x, y - 1);
    if (y < h - 1) visit(x, y + 1);
  }
  return reached < 0.01 * w * h ? null : ink;
}

class _Paper {
  const _Paper(this.r, this.g, this.b, this.share, this.tolerance);
  final int r, g, b;

  /// How much of what was looked at is this color.
  final double share;

  /// How far a pixel may be from it: more on a noisy scan.
  final double tolerance;

  bool get dark => math.max(r, math.max(g, b)) < 80;

  int distance(Uint8List rgba, int pixel) {
    final i = pixel * 4;
    return math.max((rgba[i] - r).abs(), math.max((rgba[i + 1] - g).abs(), (rgba[i + 2] - b).abs()));
  }
}

/// The commonest color among [pixels].
_Paper _paper(Uint8List rgba, List<int> pixels) {
  int bin(int p) => (rgba[p * 4] ~/ 24) * 121 + (rgba[p * 4 + 1] ~/ 24) * 11 + rgba[p * 4 + 2] ~/ 24;
  final count = Int32List(11 * 121);
  for (final p in pixels) {
    count[bin(p)]++;
  }
  var top = 0;
  for (var i = 1; i < count.length; i++) {
    if (count[i] > count[top]) top = i;
  }
  int median(Iterable<int> values) {
    final n = Int32List(256);
    var total = 0;
    for (final v in values) {
      n[v]++;
      total++;
    }
    var seen = 0;
    for (var v = 0; v < 256; v++) {
      seen += n[v];
      if (seen * 2 >= total) return v;
    }
    return 255;
  }

  final same = [for (final p in pixels) if (bin(p) == top) p];
  final flat = _Paper(median(same.map((p) => rgba[p * 4])), median(same.map((p) => rgba[p * 4 + 1])),
      median(same.map((p) => rgba[p * 4 + 2])), 0, 0);
  final near = [for (final p in pixels) flat.distance(rgba, p)]..removeWhere((d) => d > 40);
  return _Paper(flat.r, flat.g, flat.b, near.length / pixels.length, math.min(3 * median(near) + 10, 32));
}

/// [ink] without its threads: what a 3 x 3 square fits in.
Uint8List _opened(Uint8List ink, int w, int h) {
  final core = Uint8List(w * h), out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var all = 1;
      for (var j = math.max(0, y - 1); all == 1 && j <= math.min(h - 1, y + 1); j++) {
        for (var i = math.max(0, x - 1); i <= math.min(w - 1, x + 1); i++) {
          if (ink[j * w + i] == 0) {
            all = 0;
            break;
          }
        }
      }
      core[y * w + x] = all;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (core[y * w + x] == 0) continue;
      for (var j = math.max(0, y - 1); j <= math.min(h - 1, y + 1); j++) {
        out.fillRange(j * w + math.max(0, x - 1), j * w + math.min(w, x + 2), 1);
      }
    }
  }
  return out;
}

class _Blob {
  _Blob(this.box, this.count);
  final Rect box;
  final int count;
  double get fill => count / _area(box);
}

/// The connected pieces of [map]. Uses it up.
List<_Blob> _components(Uint8List map, int w, int h, {required bool diagonal}) {
  final out = <_Blob>[], todo = <int>[];
  for (var start = 0; start < map.length; start++) {
    if (map[start] == 0) continue;
    map[start] = 0;
    todo.add(start);
    var l = w, t = h, r = 0, b = 0, n = 0;
    while (todo.isNotEmpty) {
      final i = todo.removeLast(), x = i % w, y = i ~/ w;
      n++;
      l = math.min(l, x);
      t = math.min(t, y);
      r = math.max(r, x);
      b = math.max(b, y);
      for (var j = math.max(0, y - 1); j <= math.min(h - 1, y + 1); j++) {
        for (var k = math.max(0, x - 1); k <= math.min(w - 1, x + 1); k++) {
          if (map[j * w + k] == 0 || (!diagonal && j != y && k != x)) continue;
          map[j * w + k] = 0;
          todo.add(j * w + k);
        }
      }
    }
    out.add(_Blob(Rect.fromLTRB(l.toDouble(), t.toDouble(), r + 1.0, b + 1.0), n));
  }
  return out;
}

/// Art no panel shows, such as a drawing with no frame: gathered on a coarse
/// grid, and pieces side by side are one.
List<Rect> _leftovers(Uint8List ink, int w, int h, List<Rect> panels) {
  final gw = (w + _cell - 1) ~/ _cell, gh = (h + _cell - 1) ~/ _cell;
  final count = Int32List(gw * gh);
  final shown = [for (final p in panels) Rect.fromLTRB(p.left.floor() - 3, p.top.floor() - 3, p.right.floor() + 4, p.bottom.floor() + 4)];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (ink[y * w + x] == 1 && !shown.any((p) => x >= p.left && x < p.right && y >= p.top && y < p.bottom)) {
        count[y ~/ _cell * gw + x ~/ _cell]++;
      }
    }
  }
  final grid = Uint8List(gw * gh);
  for (var i = 0; i < grid.length; i++) {
    if (count[i] >= 4) grid[i] = 1;
  }
  final pieces = [
    for (final b in _components(grid, gw, gh, diagonal: true))
      if (b.count >= 3)
        Rect.fromLTRB(b.box.left * _cell, b.box.top * _cell, math.min(w.toDouble(), b.box.right * _cell),
            math.min(h.toDouble(), b.box.bottom * _cell)),
  ];
  bool join() {
    for (var i = 0; i < pieces.length; i++) {
      for (var j = i + 1; j < pieces.length; j++) {
        final a = pieces[i], b = pieces[j];
        if (math.min(a.bottom, b.bottom) - math.max(a.top, b.top) < 0.2 * math.min(a.height, b.height)) continue;
        final both = a.expandToInclude(b);
        if (panels.any((p) => _inter(both, p) > 0.1 * math.min(_area(both), _area(p)))) continue;
        pieces
          ..removeAt(j)
          ..removeAt(i)
          ..add(both);
        return true;
      }
    }
    return false;
  }

  while (join()) {}
  return pieces;
}

double _area(Rect a) => a.width * a.height;

double _inter(Rect a, Rect b) =>
    math.max(0.0, math.min(a.right, b.right) - math.max(a.left, b.left)) *
    math.max(0.0, math.min(a.bottom, b.bottom) - math.max(a.top, b.top));

double _iou(Rect a, Rect b) {
  final i = _inter(a, b), u = _area(a) + _area(b) - i;
  return u > 0 ? i / u : 0;
}
