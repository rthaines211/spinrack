import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'clean_page_image.dart';

/// [sizes] of a comic's pages as they are shown, with its [turned] pages.
List<Size?> turnSizes(List<Size?> sizes, Map<int, int>? turned) =>
    turned == null || turned.isEmpty
        ? sizes
        : [
            for (final (i, size) in sizes.indexed)
              (turned[i] ?? 0).isOdd ? size?.flipped : size,
          ];

/// [page] turned [turns] quarters to the right. The picture itself is turned,
/// so whatever asks for its size (fit, pairs, zoom steps, borders) sees the
/// page as it is shown.
@immutable
class TurnedPageImage extends ImageProvider<TurnedPageImage> {
  const TurnedPageImage(this.page, this.turns);
  final ImageProvider page;
  final int turns;

  /// [page] itself when it isn't turned.
  static ImageProvider of(ImageProvider page, int turns) =>
      turns % 4 == 0 ? page : TurnedPageImage(page, turns % 4);

  @override
  Future<TurnedPageImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  bool operator ==(Object other) =>
      other is TurnedPageImage && other.page == page && other.turns == turns;
  @override
  int get hashCode => Object.hash(page, turns);

  @override
  ImageStreamCompleter loadImage(
          TurnedPageImage key, ImageDecoderCallback decode) =>
      PageCompleter(_load(key, decode));

  static Future<ImageInfo> _load(
      TurnedPageImage key, ImageDecoderCallback decode) async {
    try {
      final info = await CleanPageImage.decodePage(key.page, decode);
      try {
        return ImageInfo(
            image: await turned(info.image, key.turns), scale: info.scale);
      } finally {
        info.dispose();
      }
    } catch (_) {
      // The next look tries again.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @visibleForTesting
  static Future<ui.Image> turned(ui.Image image, int turns) async {
    final side = turns.isOdd;
    final w = side ? image.height : image.width;
    final h = side ? image.width : image.height;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..translate(w / 2, h / 2)
      ..rotate(turns * math.pi / 2)
      ..drawImage(image, Offset(-image.width / 2, -image.height / 2), Paint());
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(w, h);
    } finally {
      picture.dispose();
    }
  }
}
