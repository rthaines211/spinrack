import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../providers/cache_providers.dart';
import '../providers/lock_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/source_provider.dart';
import 'look_controls.dart';
import 'look_shelf.dart';

/// How many covers a wall can hold.
const _wallSize = 20;

/// The covers already on this device, the ones being read first: what a wall
/// is made of. Never the network.
final wallCoversProvider = FutureProvider.autoDispose<List<File>>((ref) async {
  try {
    final docs = await ref.watch(docsDirProvider.future);
    final source = ref.watch(activeSourceProvider);
    if (source.baseUrl.isEmpty) return const [];
    final hidden = ref.watch(hiddenSeriesProvider).ids;
    final found = <File>[];
    for (final id in await ref.read(mirrorDbProvider).recentSeriesIds()) {
      if (hidden.contains(id)) continue;
      final file = File(p.join(docs, 'covers', source.id, '$id.jpg'));
      if (await file.exists()) found.add(file);
      if (found.length == _wallSize) break;
    }
    return found;
  } catch (_) {
    return const [];
  }
});

/// A wall of covers, hung a little askew, behind the pages that have none of
/// their own: the welcome, Pro. Too few covers leave drawn ones between them.
class LookWall extends ConsumerWidget {
  final int rows;
  const LookWall({super.key, this.rows = 3});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final files = ref.watch(wallCoversProvider).value ?? const <File>[];
    // The same few covers over and over would look like a mistake.
    final real = files.length >= 6 ? files : const <File>[];
    return ExcludeSemantics(
      child: ClipRect(
        child: ColoredBox(
          color: lookInk,
          child: LayoutBuilder(builder: (context, box) {
            final height = box.maxHeight * 1.12;
            final tall = (height - (rows - 1) * 4) / rows;
            final across =
                math.max(4, (box.maxWidth * 1.16 / (tall / 1.5)).round() + 1);
            // Room for the tilt and for every other row's step to the left.
            final width = box.maxWidth * 1.16 + tall / 1.5;
            return OverflowBox(
              maxWidth: width,
              minWidth: width,
              maxHeight: height,
              minHeight: height,
              child: Transform.rotate(
                angle: -.07,
                child: Column(children: [
                  for (var r = 0; r < rows; r++) ...[
                    if (r > 0) const SizedBox(height: 4),
                    Expanded(
                      child: Transform.translate(
                        offset: Offset(r.isOdd ? -tall / 6 : tall / 6, 0),
                        child: Row(children: [
                          for (var c = 0; c < across; c++) ...[
                            if (c > 0) const SizedBox(width: 4),
                            Expanded(
                              child: SizedBox.expand(
                                child: real.isEmpty
                                    ? CustomPaint(
                                        painter: DrawnCover(r * across + c))
                                    : LookPicture('',
                                        file: real[
                                            (r * across + c) % real.length]),
                              ),
                            ),
                          ],
                        ]),
                      ),
                    ),
                  ],
                ]),
              ),
            );
          }),
        ),
      ),
    );
  }
}

/// A made-up cover, flat shapes in the shop's colors, for a wall with no
/// comics yet.
class DrawnCover extends CustomPainter {
  final int number;
  const DrawnCover(this.number);

  static const _colors = [
    (Color(0xFF17423B), Color(0xFFE9B44C), Color(0xFFF4F1E8)),
    (Color(0xFFC8401F), Color(0xFFF4F1E8), Color(0xFF17233F)),
    (Color(0xFFE9B44C), Color(0xFF17423B), Color(0xFFC8401F)),
    (Color(0xFF24528A), Color(0xFFF2A08A), Color(0xFFF4F1E8)),
    (Color(0xFF7C2236), Color(0xFFE9B44C), Color(0xFFF2A08A)),
    (Color(0xFF17233F), Color(0xFF8EC5E8), Color(0xFFE9B44C)),
    (Color(0xFFF4F1E8), Color(0xFFC8401F), Color(0xFF24528A)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final (page, first, second) = _colors[number * 3 % _colors.length];
    final w = size.width, h = size.height;
    final a = Paint()..color = first, b = Paint()..color = second;
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = page);
    // A title's place, so that it reads as a cover.
    canvas.drawRect(Rect.fromLTWH(w * .09, h * .07, w * .62, h * .055), b);
    canvas.drawRect(Rect.fromLTWH(w * .09, h * .145, w * .4, h * .055), b);
    switch (number * 5 % 6) {
      case 0: // A sun over water.
        canvas.drawCircle(Offset(w * .5, h * .56), w * .3, a);
        for (var i = 0; i < 4; i++) {
          canvas.drawRect(
              Rect.fromLTWH(0, h * (.62 + i * .1), w, h * .045), b);
        }
      case 1: // Hills.
        canvas.drawCircle(Offset(w * .7, h * .42), w * .16, b);
        canvas.drawPath(
            Path()
              ..moveTo(0, h)
              ..lineTo(0, h * .74)
              ..lineTo(w * .36, h * .46)
              ..lineTo(w * .66, h * .74)
              ..lineTo(w * .82, h * .62)
              ..lineTo(w, h * .76)
              ..lineTo(w, h)
              ..close(),
            a);
      case 2: // Rays.
        final center = Offset(w * .5, h * .62);
        for (var i = 0; i < 12; i++) {
          final from = i * math.pi / 6;
          canvas.drawPath(
              Path()
                ..moveTo(center.dx, center.dy)
                ..lineTo(center.dx + math.cos(from) * h,
                    center.dy + math.sin(from) * h)
                ..lineTo(center.dx + math.cos(from + .26) * h,
                    center.dy + math.sin(from + .26) * h)
                ..close(),
              a);
        }
        canvas.drawCircle(center, w * .22, b);
        canvas.drawRect(
            Rect.fromLTWH(0, 0, w, h * .25), Paint()..color = page);
        canvas.drawRect(Rect.fromLTWH(w * .09, h * .07, w * .62, h * .055), b);
      case 3: // Windows.
        for (var y = 0; y < 4; y++) {
          for (var x = 0; x < 3; x++) {
            canvas.drawRect(
                Rect.fromLTWH(w * (.12 + x * .28), h * (.3 + y * .165),
                    w * .19, h * .115),
                (x + y * 2) % 3 == 0 ? b : a);
          }
        }
      case 4: // Arches.
        for (final (i, r) in const [.42, .3, .17].indexed) {
          canvas.drawRRect(
              RRect.fromRectAndCorners(
                  Rect.fromLTRB(w * (.5 - r), h * (.88 - r * 1.25), w * (.5 + r),
                      h * 1.1),
                  topLeft: Radius.circular(w * r),
                  topRight: Radius.circular(w * r)),
              i == 1 ? (Paint()..color = page) : (i == 0 ? a : b));
        }
      default: // A moon and stripes.
        canvas.drawCircle(Offset(w * .6, h * .46), w * .24, a);
        canvas.drawCircle(
            Offset(w * .5, h * .42), w * .2, Paint()..color = page);
        for (var i = 0; i < 3; i++) {
          canvas.drawPath(
              Path()
                ..moveTo(0, h * (.78 + i * .13))
                ..lineTo(w, h * (.68 + i * .13))
                ..lineTo(w, h * (.74 + i * .13))
                ..lineTo(0, h * (.84 + i * .13))
                ..close(),
              b);
        }
    }
  }

  @override
  bool shouldRepaint(DrawnCover old) => old.number != number;
}
