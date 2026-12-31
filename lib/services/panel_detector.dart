import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config/platform.dart';
import 'panel_refine.dart';

/// On-device panel detection for sources without server sidecars (Komga): the
/// bundled YOLOX-S Core ML model (Apache-2.0, `ios/Runner/PanelDetector.mlpackage`)
/// behind the `app.comic_reader/panels` channel, then the cutoff, NMS and
/// reading order the server's `panel_order.py` gives its sidecars.

/// Bump when the bundled model or the rules below change, so cached boxes redo.
/// The Mac (LCS) keeps the model's boxes as they come; iPhone and iPad check
/// them against the page's gutters ([refinePanels]).
String get panelModel => isMac ? 'yolox-s-2' : 'yolox-s-2 gutters-1';

const panelInput = 640; // the model's square input
const panelCutoff = 0.4; // panel score (objectness x class) a box needs
const _nmsIou = 0.45;
const _sameRow = 0.25; // boxes overlapping vertically by this much of the shorter one share a row

const _channel = MethodChannel('app.comic_reader/panels');

/// [image]'s panels in reading order, in page pixels; null when the model can't
/// run here (not iOS, or it failed to load).
Future<List<ui.Rect>?> detectPanels(ui.Image image) async {
  // TODO(android): port the model (TFLite/ONNX + Kotlin bridge); see docs/roadmap.md.
  if (!onDevicePanels) return null;
  final input = await letterbox(image);
  final Float32List? raw;
  try {
    raw = await _channel.invokeMethod<Float32List>('detect', input);
  } on MissingPluginException {
    return null;
  } on PlatformException catch (e) {
    debugPrint('panels: detect failed: $e');
    return null;
  }
  if (raw == null) return null;
  final width = image.width, height = image.height;
  if (isMac) return panelsFromRaw(raw, width: width, height: height);
  return compute(_checked, (raw, input, width, height));
}

List<ui.Rect> _checked((Float32List, Uint8List, int, int) a) =>
    checkedPanels(a.$1, a.$2, width: a.$3, height: a.$4);

/// The model's raw rows checked against [input], the letterboxed page they
/// were found on: panels in reading order, in page pixels.
List<ui.Rect> checkedPanels(Float32List raw, Uint8List input, {required int width, required int height}) {
  final r = panelInput / math.max(width, height);
  final page = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  final panels = refinePanels(
    input,
    stride: panelInput,
    w: (width * r).round(),
    h: (height * r).round(),
    boxes: [for (final (_, b) in _boxes(raw, panelCutoff)) b],
  );
  return orderPanels(
    [
      for (final b in panels) ui.Rect.fromLTRB(b.left / r, b.top / r, b.right / r, b.bottom / r).intersect(page),
    ],
    width: width,
    height: height,
    slanted: true,
  );
}

/// [image] scaled to fit [panelInput] square and pinned top-left on grey 114,
/// as RGBA bytes: the letterbox the model was trained on.
Future<Uint8List> letterbox(ui.Image image) async {
  final r = panelInput / math.max(image.width, image.height);
  final rec = ui.PictureRecorder();
  ui.Canvas(rec)
    ..drawColor(const ui.Color(0xFF727272), ui.BlendMode.src)
    ..drawImageRect(
      image,
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      ui.Rect.fromLTWH(0, 0, image.width * r, image.height * r),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  final boxed = await rec.endRecording().toImage(panelInput, panelInput);
  try {
    return (await boxed.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
  } finally {
    boxed.dispose();
  }
}

/// The model's raw rows (cx, cy, w, h, objectness, panel score in input pixels)
/// to panels in reading order: score cutoff, NMS, scaled to the page and kept
/// inside it.
List<ui.Rect> panelsFromRaw(
  Float32List raw, {
  required int width,
  required int height,
  double cutoff = panelCutoff,
  bool fold = false,
}) {
  final r = panelInput / math.max(width, height);
  final kept = [
    for (final (_, b) in _boxes(raw, cutoff)) ui.Rect.fromLTRB(b.left / r, b.top / r, b.right / r, b.bottom / r),
  ];
  final page = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  return orderPanels([for (final k in kept) k.intersect(page)], width: width, height: height, fold: fold);
}

/// The model's boxes scoring [cutoff] or more, best first, in its input's
/// pixels, without the ones that repeat a better one.
List<(double, ui.Rect)> _boxes(Float32List raw, double cutoff) {
  final found = <(double, ui.Rect)>[];
  for (var i = 0; i + 5 < raw.length; i += 6) {
    final score = raw[i + 4] * raw[i + 5];
    if (score < cutoff) continue;
    final cx = raw[i], cy = raw[i + 1], w = raw[i + 2], h = raw[i + 3];
    found.add((score, ui.Rect.fromLTRB(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)));
  }
  found.sort((a, b) => b.$1.compareTo(a.$1));
  final kept = <(double, ui.Rect)>[];
  for (final f in found) {
    if (kept.every((k) => _iou(k.$2, f.$2) <= _nmsIou)) kept.add(f);
  }
  return kept;
}

/// `panel_order.ordered_panels`: insets folded into their host ([fold]), then
/// reading order, a spread's left page before its right. [rtl] is the same order
/// on the mirrored page: right to left in a row, a spread's right page first.
/// [slanted] is for panels found on this device (not a server's, whose order
/// has a twin there): slanted panels, whose boxes overlap, keep their row, and
/// a wide page with a panel across its middle isn't read as two pages.
List<ui.Rect> orderPanels(
  List<ui.Rect> panels, {
  required int width,
  required int height,
  bool fold = false,
  bool rtl = false,
  bool slanted = false,
}) {
  if (rtl) {
    ui.Rect flip(ui.Rect a) => ui.Rect.fromLTRB(width - a.right, a.top, width - a.left, a.bottom);
    final mirrored = orderPanels(panels.map(flip).toList(), width: width, height: height, fold: fold, slanted: slanted);
    return mirrored.map(flip).toList();
  }
  var p = panels;
  if (fold) {
    p = [
      for (final a in p)
        if (!p.any((q) => _area(q) > _area(a) && _inter(a, q) > 0.8 * _area(a))) a,
    ];
  }
  final before = slanted ? _beforeSlanted : _before;
  if (width <= height) return _order(p, before);
  bool onLeft(ui.Rect a) => a.left + a.right < width;
  List<ui.Rect> pages(Iterable<ui.Rect> a) =>
      [..._order(a.where(onLeft).toList(), before), ..._order(a.where((b) => !onLeft(b)).toList(), before)];
  if (!slanted) return pages(p);
  final mid = width / 2;
  final across = p.where((a) => math.min(mid - a.left, a.right - mid) >= 0.2 * a.width).toList()
    ..sort((a, b) => a.top.compareTo(b.top));
  if (across.any((c) => p.any((a) => !identical(a, c) && _overlap(a.top, a.bottom, c.top, c.bottom) >= _slantedRow))) {
    return _order(p, before); // one page, with a panel in its middle
  }
  // What is above a panel across both pages reads before it.
  var rest = p.where((a) => !across.contains(a)).toList();
  final out = <ui.Rect>[];
  for (final c in across) {
    bool above(ui.Rect a) => a.top + a.bottom < c.top + c.bottom;
    out
      ..addAll(pages(rest.where(above)))
      ..add(c);
    rest = rest.where((a) => !above(a)).toList();
  }
  return out..addAll(pages(rest));
}

/// How much two spans share, of the shorter one.
double _overlap(double a1, double a2, double b1, double b2) =>
    math.max(0.0, math.min(a2, b2) - math.max(a1, b1)) / math.max(1.0, math.min(a2 - a1, b2 - b1));

const _slantedRow = 0.3;

/// [_before] for boxes round slanted panels, which overlap both ways: the way
/// they overlap less says how they lie.
bool _beforeSlanted(ui.Rect a, ui.Rect b) {
  final h = _overlap(a.left, a.right, b.left, b.right), v = _overlap(a.top, a.bottom, b.top, b.bottom);
  if (math.min(h, v) > 0.8) return false;
  if (v < _slantedRow || (v < h && v < 0.6)) return a.top + a.bottom < b.top + b.bottom;
  if (h < _slantedRow || (h < v && h < 0.6)) return a.left + a.right < b.left + b.right;
  return false;
}

/// True if [a] reads before [b]: left first when side by side, else upper first.
/// Nested or heavily overlapping boxes get no call and fall to the tie-break.
bool _before(ui.Rect a, ui.Rect b) {
  final h = math.max(0.0, math.min(a.right, b.right) - math.max(a.left, b.left)) / math.max(1.0, math.min(a.width, b.width));
  final v = math.max(0.0, math.min(a.bottom, b.bottom) - math.max(a.top, b.top)) / math.max(1.0, math.min(a.height, b.height));
  if (v >= _sameRow && h < _sameRow) return a.left + a.right < b.left + b.right;
  if (v < _sameRow) return a.top + a.bottom < b.top + b.bottom;
  return false;
}

/// Everything a box must follow comes first; ties go top then left, and a cycle
/// (a staggered row) takes the box waiting on fewest others, then the leftmost.
/// ponytail: O(n^2) pairs, fine for the dozen panels a page has.
List<ui.Rect> _order(List<ui.Rect> boxes, bool Function(ui.Rect, ui.Rect) before) {
  final n = boxes.length;
  final after = [
    for (var i = 0; i < n; i++) {for (var j = 0; j < n; j++) if (j != i && before(boxes[j], boxes[i])) j},
  ];
  final done = <int>{}, out = <ui.Rect>[];
  while (out.length < n) {
    final left = [for (var i = 0; i < n; i++) if (!done.contains(i)) i];
    final ready = left.where((i) => done.containsAll(after[i])).toList();
    int? pick;
    if (ready.isNotEmpty) {
      for (final i in ready) {
        final a = boxes[i], b = pick == null ? null : boxes[pick];
        if (b == null || a.top < b.top || (a.top == b.top && a.left < b.left)) pick = i;
      }
    } else {
      int waits(int i) => after[i].difference(done).length;
      for (final i in left) {
        if (pick == null || waits(i) < waits(pick) || (waits(i) == waits(pick) && boxes[i].left < boxes[pick].left)) pick = i;
      }
    }
    done.add(pick!);
    out.add(boxes[pick]);
  }
  return out;
}

double _area(ui.Rect a) => a.width * a.height;

double _inter(ui.Rect a, ui.Rect b) =>
    math.max(0.0, math.min(a.right, b.right) - math.max(a.left, b.left)) *
    math.max(0.0, math.min(a.bottom, b.bottom) - math.max(a.top, b.top));

double _iou(ui.Rect a, ui.Rect b) {
  final i = _inter(a, b), u = _area(a) + _area(b) - i;
  return u > 0 ? i / u : 0;
}
