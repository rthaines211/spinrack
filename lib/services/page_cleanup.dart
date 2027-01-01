import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

/// Page cleanup is on until it's turned off in Aa. Tests run with it off and
/// turn it on where it's what they test: it reads every page's pixels.
bool pageCleanupDefault = true;

/// What the reader does to a page before showing it: cut empty borders,
/// sharpen a soft scan. Each page decides for itself, and one that isn't
/// clearly bordered, or clearly soft, is shown as it is.
class PageCleanup {
  const PageCleanup({this.crop = true, this.sharpen = true});
  final bool crop;
  final bool sharpen;

  @override
  bool operator ==(Object other) =>
      other is PageCleanup && other.crop == crop && other.sharpen == sharpen;
  @override
  int get hashCode => Object.hash(crop, sharpen);
}

/// A page's empty borders, as fractions of its width and height.
typedef Borders = ({double left, double top, double right, double bottom});

const Borders noBorders = (left: 0, top: 0, right: 0, bottom: 0);

/// The part of the page (0 to 1 both ways) left when [b] is cut away.
Rect keptPart(Borders b) =>
    Rect.fromLTRB(b.left, b.top, 1 - b.right, 1 - b.bottom);

/// What [analyzePage] found.
class PageLook {
  const PageLook({required this.borders, required this.softness});
  final Borders? borders;

  /// 0 (sharp, or not sure) to 1 (very soft).
  final double softness;
}

/// Empty rows past this share of the page aren't a border: a title page or
/// the last page of a chapter, which would blow up if it was cut.
const _mostBorder = 0.22;

/// Border left standing, so art and lettering don't touch the screen's edge.
const _rim = 0.006;

/// Taller than this (height / width) is a webtoon strip, whose empty space is
/// the pause between pictures.
const stripAspect = 2.2;

/// The borders to cut from a page [pageWidth] x [pageHeight], found on a small
/// copy of it: [rgba] from byte [offset], [w] x [h], [stride] pixels a row.
///
/// Null when it isn't clearly a bordered page. A border is flat paper (white,
/// cream, yellowed; never a blue sky) or near-black scanner bed, and three
/// sides must have one, or two facing sides of pure white or black (the bars a
/// converter adds). Anything drawn or printed out there, a page number too,
/// ends it.
Borders? findBorders(
  Uint8List rgba,
  int w,
  int h, {
  required int stride,
  int offset = 0,
  required int pageWidth,
  required int pageHeight,
}) {
  if (w < 60 || h < 60 || pageHeight > stripAspect * pageWidth) return null;

  // Each side reads as lines running along it, from the edge inward.
  _Side side(int lines, int length, int first, int along, int inward) =>
      _side(rgba, lines, length, offset + first * 4, along * 4, inward * 4);
  final top = side(h, w, 0, 1, stride);
  final bottom = side(h, w, (h - 1) * stride, 1, -stride);
  final left = side(w, h, 0, stride, 1);
  final right = side(w, h, w - 1, stride, -1);

  double share(_Side s, int lines) => s.lines / lines;
  final t = share(top, h), b = share(bottom, h);
  final l = share(left, w), r = share(right, w);
  if ([t, b, l, r].any((v) => v > _mostBorder)) return null;

  const some = 0.004;
  final sides = [t, b, l, r].where((v) => v >= some).length;
  bool bars(_Side a, _Side z, double av, double zv) =>
      a.pure && z.pure && av >= some && zv >= some && (av - zv).abs() < 0.01;
  if (sides < 3 && !bars(top, bottom, t, b) && !bars(left, right, l, r)) {
    return null;
  }

  // One line of the small copy back from the art, then the rim. The rim is the
  // same width all round.
  final rimX = _rim, rimY = _rim * pageWidth / pageHeight;
  var out = (
    left: math.max(0.0, l - 1 / w - rimX),
    top: math.max(0.0, t - 1 / h - rimY),
    right: math.max(0.0, r - 1 / w - rimX),
    bottom: math.max(0.0, b - 1 / h - rimY),
  );

  // A single page stays taller than wide and a spread wider than tall: the
  // two-page layout and a spread's steps go by the shape.
  final kx = 1 - out.left - out.right, ky = 1 - out.top - out.bottom;
  final aspect = pageWidth / pageHeight, cut = aspect * kx / ky;
  if (aspect < 1 && cut > 0.95) {
    final f = _scaleFor(out.top + out.bottom, 1 - aspect * kx / 0.95);
    out = (
      left: out.left,
      top: out.top * f,
      right: out.right,
      bottom: out.bottom * f
    );
  } else if (aspect > 1 && cut < 1.05) {
    final f = _scaleFor(out.left + out.right, 1 - 1.05 * ky / aspect);
    out = (
      left: out.left * f,
      top: out.top,
      right: out.right * f,
      bottom: out.bottom
    );
  }

  // Not worth a second copy of the page.
  if (out.left + out.right < 0.012 && out.top + out.bottom < 0.012) return null;
  return out;
}

double _scaleFor(double total, double allowed) =>
    total <= 0 ? 0 : (allowed / total).clamp(0.0, 1.0);

/// A mark this long either way, on the small copy, is printed: a page number
/// of one digit. Dust is smaller.
const _mark = 3;

/// Lines of flat border on one side; [pure] when they are exact white or black.
typedef _Side = ({int lines, bool pure});

_Side _side(
    Uint8List px, int lines, int length, int first, int along, int inward) {
  // Colour distance that still counts as the border: paper grain, JPEG noise.
  const near = 38;
  // The ends of a line lie in the sides next to this one, which can have an
  // edge of scanner bed.
  final skip = (0.03 * length).ceil();
  first += skip * along;
  length -= 2 * skip;

  final hist = [Uint32List(256), Uint32List(256), Uint32List(256)];
  /// The middle color of [count] lines from [from] on.
  (int, int, int) color(int from, int count) {
    for (final h in hist) {
      h.fillRange(0, 256, 0);
    }
    for (var i = from; i < from + count; i++) {
      var p = first + i * inward;
      for (var j = 0; j < length; j++, p += along) {
        hist[0][px[p]]++;
        hist[1][px[p + 1]]++;
        hist[2][px[p + 2]]++;
      }
    }
    int middle(Uint32List h) {
      var seen = 0;
      for (var v = 0; v < 256; v++) {
        seen += h[v];
        if (seen * 2 >= length * count) return v;
      }
      return 255;
    }

    return (middle(hist[0]), middle(hist[1]), middle(hist[2]));
  }

  // A thin edge of scanner bed can stand in front of the paper: step over it,
  // and over the blended line behind it. The very first line is never judged.
  var lead = 0;
  while (lead < 0.03 * lines && _isBlack(color(lead, 1))) {
    lead++;
  }
  final thin = lead > 0 && lead < 0.03 * lines;
  final from = thin ? lead + 1 : 1;
  if (from + 3 > lines) return (lines: 0, pure: false);

  final (r, g, b) = color(from, 3);
  if (!_isBorderColor(r, g, b)) return (lines: 0, pure: false);
  // For each spot along the line, how many lines a mark there has gone on for.
  var before = Uint8List(length), depth = Uint8List(length);
  var i = from;
  for (; i < lines; i++) {
    var off = 0, run = 0, start = -1;
    var p = first + i * inward;
    for (var j = 0; j < length; j++, p += along) {
      if ((px[p] - r).abs() > near ||
          (px[p + 1] - g).abs() > near ||
          (px[p + 2] - b).abs() > near) {
        off++;
        run++;
        var d = before[j];
        if (j > 0) d = math.max(d, before[j - 1]);
        if (j + 1 < length) d = math.max(d, before[j + 1]);
        depth[j] = math.min(d + 1, 255);
        if (run >= _mark || depth[j] >= _mark) {
          start = math.max(start, depth[j]);
        }
      } else {
        run = 0;
        depth[j] = 0;
      }
    }
    if (start > 0) {
      i = math.max(from, i - start + 1); // where the mark begins
      break;
    }
    if (off > 0.012 * length) break;
    (before, depth) = (depth, before);
  }
  if (i <= from + 1) return (lines: 0, pure: false);
  final exact = (r >= 250 && g >= 250 && b >= 250) || (r <= 6 && g <= 6 && b <= 6);
  return (lines: i, pure: exact && !thin);
}

bool _isBlack((int, int, int) c) =>
    0.3 * c.$1 + 0.59 * c.$2 + 0.11 * c.$3 < 45;

/// Paper (light, neutral to warm) or a scanner's black. A pale sky is light
/// too, but blue.
bool _isBorderColor(int r, int g, int b) {
  final high = math.max(r, math.max(g, b)), low = math.min(r, math.min(g, b));
  final light = 0.3 * r + 0.59 * g + 0.11 * b;
  if (_isBlack((r, g, b))) return true;
  return light > 150 && high - low < 85 && b <= r + 10 && g <= r + 12;
}

/// Borders for two pages shown side by side: both lose the same height and the
/// same width in all, so they stay the same size and art across the fold
/// lines up.
Borders? matchBorders(Borders? mine, Borders? other) {
  if (mine == null || other == null) return null;
  final width =
      math.min(mine.left + mine.right, other.left + other.right);
  final f = _scaleFor(mine.left + mine.right, width);
  final out = (
    left: mine.left * f,
    top: math.min(mine.top, other.top),
    right: mine.right * f,
    bottom: math.min(mine.bottom, other.bottom),
  );
  return out.left + out.right < 0.012 && out.top + out.bottom < 0.012
      ? null
      : out;
}

/// How soft the page is, from [count] square tiles of it side by side in
/// [rgba], each [tile] pixels, at about the size it's read at.
///
/// Printed line art steps from ink to paper within a pixel or two; a soft scan
/// takes several. For each strong edge this asks how much of the change its
/// steepest pixel makes. Too few edges to tell = 0.
double findSoftness(
  Uint8List rgba, {
  required int stride,
  required int offset,
  required int tile,
  required int count,
}) {
  final steps = edgeSteps(rgba,
      stride: stride, offset: offset, tile: tile, count: count);
  if (steps == null) return 0;
  return ((sharpStep - steps) / (sharpStep - softStep)).clamp(0.0, 1.0);
}

/// An edge whose steepest pixel makes this much of the change is sharp...
const sharpStep = 0.42;

/// ...and this much is as soft as sharpening can help.
const softStep = 0.20;

/// The typical steepest step of the tiles' strong edges, as a share of the
/// whole change; null with too few edges to say.
double? edgeSteps(
  Uint8List rgba, {
  required int stride,
  required int offset,
  required int tile,
  required int count,
}) {
  const reach = 5, strong = 90;
  final shares = <double>[];
  final light = Int32List(tile * tile);
  for (var n = 0; n < count; n++) {
    for (var y = 0; y < tile; y++) {
      var p = offset + (y * stride + n * tile) * 4;
      for (var x = 0; x < tile; x++, p += 4) {
        light[y * tile + x] =
            (77 * rgba[p] + 150 * rgba[p + 1] + 29 * rgba[p + 2]) >> 8;
      }
    }
    // Rows, then columns.
    for (final (line, step) in [(tile, 1), (1, tile)]) {
      for (var a = 0; a < tile; a += 2) {
        for (var i = reach; i < tile - reach - 1; i++) {
          final at = a * line + i * step;
          final d = (light[at + step] - light[at]).abs();
          if (d < 12) continue;
          var low = 255, high = 0, steepest = true;
          for (var k = -reach; k <= reach; k++) {
            final v = light[at + k * step];
            if (v < low) low = v;
            if (v > high) high = v;
            if (k < reach && k != 0) {
              if ((light[at + (k + 1) * step] - v).abs() > d) {
                steepest = false;
                break;
              }
            }
          }
          if (steepest && high - low >= strong) shares.add(d / (high - low));
        }
      }
    }
  }
  if (shares.length < 80) return null;
  shares.sort();
  // The sharper edges speak for the page: art has soft shading in it too.
  return shares[(shares.length * 0.7).floor()];
}
