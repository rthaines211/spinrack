import 'dart:math' as math;
import 'dart:typed_data';

/// A cover's Stripe color with the text color that reads on it, for white
/// paper and for the dark page. ARGB ints, so it can cross isolates and be
/// saved.
class CoverColor {
  final int light, onLight, dark, onDark;

  const CoverColor({
    required this.light,
    required this.onLight,
    required this.dark,
    required this.onDark,
  });

  /// A gray, white or missing cover: shop yellow, never a blank Stripe.
  static const none = CoverColor(
    light: 0xFFE9B44C,
    onLight: 0xFF111111,
    dark: 0xFFE9B44C,
    onDark: 0xFF111111,
  );

  List<int> toJson() => [light, onLight, dark, onDark];

  static CoverColor? fromJson(Object? json) => switch (json) {
        [final int a, final int b, final int c, final int d] =>
          CoverColor(light: a, onLight: b, dark: c, onDark: d),
        _ => null,
      };

  @override
  bool operator ==(Object other) =>
      other is CoverColor &&
      other.light == light &&
      other.onLight == onLight &&
      other.dark == dark &&
      other.onDark == onDark;

  @override
  int get hashCode => Object.hash(light, onLight, dark, onDark);
}

/// The size covers are shrunk to before [pickCoverColor] reads them.
const coverColorWidth = 48, coverColorHeight = 74;

/// Picks a cover's color from its pixels ([rgba], 4 bytes each, of the cover
/// shrunk to [coverColorWidth]×[coverColorHeight]): its strongest color that
/// covers a fair part of it, skin tones only when there is nothing else, then
/// moved to a lightness its text reads on.
///
/// Ported from the look D mockup; `test/fixtures/cover_color.json` holds the
/// mockup's covers and answers, so a change here shows up there.
CoverColor pickCoverColor(Uint8List rgba) {
  var usable = _groups(rgba).where((g) => g.n >= .03 && g.c >= .036).toList();
  final notSkin = usable.where((g) => !g.isSkin).toList();
  if (notSkin.isNotEmpty) usable = notSkin;
  if (usable.isEmpty) return CoverColor.none;
  double weight(_Group g) => g.c * math.sqrt(g.n);
  final f = usable.reduce((a, b) => weight(b) > weight(a) ? b : a);
  if (f.c < .045 && f.n < .1) return CoverColor.none;

  final hue = f.degrees;
  // A strong red stays deep: lightened, it turns pink.
  final red = (hue < 48 || hue > 340) && f.c > .1;
  final deep = f.l < .6 || (red && f.l < .74);
  final vivid = f.c.clamp(.05, .17);
  final soft = _argb(f.l.clamp(.76, .86), f.c.clamp(.05, .15), f.h);
  final onSoft = _argb(.2, .03, f.h);
  const white = 0xFFFFFFFF;
  final lit = deep && f.c > .09;
  return CoverColor(
    light: deep ? _argb(f.l.clamp(.36, .5), vivid, f.h) : soft,
    onLight: deep ? white : onSoft,
    // On the dark page a deep color is lifted to show against it.
    dark: lit ? _argb(.54, vivid, f.h) : soft,
    onDark: lit ? white : onSoft,
  );
}

/// One of the cover's colors: OKLab lightness, chroma and hue, and the share
/// of the cover it fills.
class _Group {
  final double l, c, h, n;
  const _Group(this.l, this.c, this.h, this.n);

  double get degrees => (h * 180 / math.pi + 360) % 360;

  bool get isSkin =>
      degrees > 35 && degrees < 75 && c > .03 && c < .13 && l > .5 && l < .88;
}

/// k-means in OKLab, seeded the same way every time so a cover always gives
/// the same color.
List<_Group> _groups(Uint8List px) {
  const k = 10, rounds = 14;
  final count = px.length ~/ 4;
  if (count == 0) return const [];
  final lab = Float64List(count * 3);
  for (var i = 0; i < count; i++) {
    _toLab(px[i * 4], px[i * 4 + 1], px[i * 4 + 2], lab, i * 3);
  }

  var seed = 7;
  double random() => (seed = seed * 16807 % 2147483647) / 2147483647;

  final centers = Float64List(k * 3);
  double distance(int p, int c) {
    final a = lab[p * 3] - centers[c * 3];
    final b = lab[p * 3 + 1] - centers[c * 3 + 1];
    final d = lab[p * 3 + 2] - centers[c * 3 + 2];
    return a * a + b * b + d * d;
  }

  void setCenter(int c, int p) =>
      centers.setRange(c * 3, c * 3 + 3, lab, p * 3);

  setCenter(0, (random() * count).floor());
  final near = Float64List(count);
  for (var i = 0; i < count; i++) {
    near[i] = distance(i, 0);
  }
  for (var c = 1; c < k; c++) {
    var total = 0.0;
    for (final d in near) {
      total += d;
    }
    var r = random() * total;
    var j = 0;
    while (j < count - 1 && (r -= near[j]) > 0) {
      j++;
    }
    setCenter(c, j);
    for (var i = 0; i < count; i++) {
      final d = distance(i, c);
      if (d < near[i]) near[i] = d;
    }
  }

  final size = Int32List(k);
  final sums = Float64List(k * 3);
  for (var round = 0; round < rounds; round++) {
    size.fillRange(0, k, 0);
    sums.fillRange(0, k * 3, 0);
    for (var i = 0; i < count; i++) {
      var best = 0;
      var bestD = 9.0;
      for (var c = 0; c < k; c++) {
        final d = distance(i, c);
        if (d < bestD) {
          bestD = d;
          best = c;
        }
      }
      size[best]++;
      for (var x = 0; x < 3; x++) {
        sums[best * 3 + x] += lab[i * 3 + x];
      }
    }
    for (var c = 0; c < k; c++) {
      if (size[c] == 0) continue;
      for (var x = 0; x < 3; x++) {
        centers[c * 3 + x] = sums[c * 3 + x] / size[c];
      }
    }
  }
  return [
    for (var c = 0; c < k; c++)
      if (size[c] > 0)
        _Group(
          centers[c * 3],
          math.sqrt(centers[c * 3 + 1] * centers[c * 3 + 1] +
              centers[c * 3 + 2] * centers[c * 3 + 2]),
          math.atan2(centers[c * 3 + 2], centers[c * 3 + 1]),
          size[c] / count,
        ),
  ];
}

double _linear(int v) {
  final c = v / 255;
  return c <= 0.04045
      ? c / 12.92
      : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

double _cbrt(double v) => math.pow(v, 1 / 3).toDouble();

void _toLab(int r8, int g8, int b8, Float64List out, int at) {
  final r = _linear(r8), g = _linear(g8), b = _linear(b8);
  final l = _cbrt(.4122214708 * r + .5363325363 * g + .0514459929 * b);
  final m = _cbrt(.2119034982 * r + .6806995451 * g + .1073969566 * b);
  final s = _cbrt(.0883024619 * r + .2817188376 * g + .6299787005 * b);
  out[at] = .2104542553 * l + .793617785 * m - .0040720468 * s;
  out[at + 1] = 1.9779984951 * l - 2.428592205 * m + .4505937099 * s;
  out[at + 2] = .0259040371 * l + .7827717662 * m - .808675766 * s;
}

/// OKLCH to sRGB, giving up chroma until the color fits the screen's range.
int _argb(double l, double chroma, double h) {
  var c = chroma;
  double cube(double v) => v * v * v;
  while (true) {
    final a = c * math.cos(h), b = c * math.sin(h);
    final p = cube(l + .3963377774 * a + .2158037573 * b);
    final q = cube(l - .1055613458 * a - .0638541728 * b);
    final s = cube(l - .0894841775 * a - 1.291485548 * b);
    final rgb = [
      4.0767416621 * p - 3.3077115913 * q + .2309699292 * s,
      -1.2684380046 * p + 2.6097574011 * q - .3413193965 * s,
      -.0041960863 * p - .7034186147 * q + 1.707614701 * s,
    ];
    if (rgb.every((x) => x > -.001 && x < 1.001) || c < .004) {
      return rgb.fold(0xFF, (argb, x) {
        final v = x.clamp(0.0, 1.0);
        final e = v <= .0031308
            ? 12.92 * v
            : 1.055 * math.pow(v, 1 / 2.4) - .055;
        return argb << 8 | (e * 255).round();
      });
    }
    c *= .95;
  }
}
