import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'page_cleanup.dart';

/// A comic page as the reader shows it: [page] with its empty borders cut and,
/// when it's a soft scan, sharpened. Everything that asks for the image's size
/// (fit, zoom steps, pairing) sees the cleaned page. A page with nothing to
/// clean, or that fails to clean, is [page]'s own image: no second copy.
///
/// [mate] is the page shown beside it in the two-page layout: the pair is cut
/// alike.
@immutable
class CleanPageImage extends ImageProvider<CleanPageImage> {
  const CleanPageImage(this.page, this.cleanup, {this.mate});
  final ImageProvider page;
  final PageCleanup cleanup;
  final ImageProvider? mate;

  @override
  Future<CleanPageImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  bool operator ==(Object other) =>
      other is CleanPageImage &&
      other.page == page &&
      other.mate == mate &&
      other.cleanup == cleanup;
  @override
  int get hashCode => Object.hash(page, mate, cleanup);

  @override
  ImageStreamCompleter loadImage(CleanPageImage key, ImageDecoderCallback decode) =>
      // ponytail: an animated page shows its first frame only.
      _CleanPageCompleter(_load(key, decode));

  static Future<ImageInfo> _load(
      CleanPageImage key, ImageDecoderCallback decode) async {
    // Registered before anything is awaited: the mate, asked for in the same
    // frame, finds it instead of decoding this page again.
    final looking = _looking[key.page] = Completer<PageLook?>();
    PageLook? look;
    try {
      final info = await _decode(key.page, decode);
      try {
        look = _looks[key.page] ?? await _look(info.image);
        _remember(key.page, look);
        looking.complete(look);
        var borders = key.cleanup.crop ? look.borders : null;
        if (borders != null && key.mate != null) {
          borders = matchBorders(borders, await _mateBorders(key.mate!, decode));
        }
        final softness = key.cleanup.sharpen ? look.softness : 0.0;
        if (borders == null && softness == 0) {
          return CleanPageInfo(image: info.image.clone(), scale: info.scale);
        }
        return await _clean(info, borders ?? noBorders, softness);
      } catch (e) {
        debugPrint('page cleanup: $e'); // the page as it is
        return CleanPageInfo(image: info.image.clone(), scale: info.scale);
      } finally {
        info.dispose();
      }
    } catch (_) {
      // As CachedNetworkImageProvider does: the next look tries again.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    } finally {
      if (!looking.isCompleted) looking.complete(look);
      if (identical(_looking[key.page], looking)) _looking.remove(key.page);
    }
  }

  static final _looks = <ImageProvider, PageLook>{}; // oldest first
  static final _looking = <ImageProvider, Completer<PageLook?>>{};

  static void _remember(ImageProvider page, PageLook look) {
    _looks[page] = look;
    if (_looks.length > 600) _looks.remove(_looks.keys.first);
  }

  /// Forget what was found: the reader closed, and a page's file can change.
  static void forget() => _looks.clear();

  static Future<Borders?> _mateBorders(
      ImageProvider mate, ImageDecoderCallback decode) async {
    final known = _looks[mate] ?? await _looking[mate]?.future;
    if (known != null) return known.borders;
    final info = await _decode(mate, decode);
    try {
      final look = await _look(info.image);
      _remember(mate, look);
      return look.borders;
    } finally {
      info.dispose();
    }
  }

  /// [page]'s first frame, past the image cache: it would hold the uncleaned
  /// page too. As ResizeImage does.
  static Future<ImageInfo> _decode(
      ImageProvider page, ImageDecoderCallback decode) async {
    final key = await page.obtainKey(ImageConfiguration.empty);
    // ignore: invalid_use_of_protected_member
    final stream = page.loadImage(key, decode);
    final done = Completer<ImageInfo>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      if (done.isCompleted) {
        info.dispose();
        return;
      }
      done.complete(info);
      stream.removeListener(listener);
    }, onError: (e, st) {
      if (!done.isCompleted) done.completeError(e, st);
      stream.removeListener(listener);
    });
    stream.addListener(listener);
    return done.future;
  }

  static const _small = 420, _tile = 96, _tiles = 8;

  /// Reads the page's borders and softness off one small picture: the whole
  /// page on top, eight tiles of it at reading size below.
  static Future<PageLook> _look(ui.Image image) async {
    final (rgba, w, h) = await lookSheet(image);
    return PageLook(
      borders: findBorders(rgba, w, h,
          stride: _tile * _tiles,
          pageWidth: image.width,
          pageHeight: image.height),
      softness: findSoftness(rgba,
          stride: _tile * _tiles,
          offset: _tile * _tiles * _small * 4,
          tile: _tile,
          count: _tiles),
    );
  }

  /// The picture [_look] reads, and the whole page's size on it.
  @visibleForTesting
  static Future<(Uint8List, int, int)> lookSheet(ui.Image image) async {
    final page = Size(image.width.toDouble(), image.height.toDouble());
    final k = math.min(1.0, _small / page.longestSide);
    final w = math.max(1, (page.width * k).round());
    final h = math.max(1, (page.height * k).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
    canvas.drawImageRect(image, Offset.zero & page,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..filterQuality = FilterQuality.medium);
    // A page scanned far larger than a screen is judged at the size it's seen.
    final from = _tile * _readScale(page);
    if (page.width > from && page.height > from) {
      for (var i = 0; i < _tiles; i++) {
        final x = [0.2, 0.4, 0.6, 0.8][i % 4], y = i < 4 ? 0.3 : 0.66;
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(
            ((page.width - from) * x).roundToDouble(),
            ((page.height - from) * y).roundToDouble(),
            from,
            from,
          ),
          Rect.fromLTWH(_tile * i.toDouble(), _small.toDouble(),
              _tile.toDouble(), _tile.toDouble()),
          Paint()
            ..filterQuality =
                from == _tile ? FilterQuality.none : FilterQuality.medium,
        );
      }
    }
    final picture = recorder.endRecording();
    final sheet = await picture.toImage(_tile * _tiles, _small + _tile);
    picture.dispose();
    try {
      final bytes = await sheet.toByteData();
      return (bytes!.buffer.asUint8List(), w, h);
    } finally {
      sheet.dispose();
    }
  }

  /// Page pixels to one pixel at about an iPad's full height.
  static double _readScale(Size page) => math.max(1, page.longestSide / 2700);

  static Future<ImageInfo> _clean(
      ImageInfo info, Borders borders, double softness) async {
    final image = info.image;
    final whole = Size(image.width.toDouble(), image.height.toDouble());
    final part = keptPart(borders);
    final src = Rect.fromLTRB(
      (part.left * image.width).floorToDouble(),
      (part.top * image.height).floorToDouble(),
      (part.right * image.width).ceilToDouble(),
      (part.bottom * image.height).ceilToDouble(),
    );
    final program = softness > 0 ? await SharpenShader.load() : null;
    if (program == null && src.size == whole) {
      return CleanPageInfo(image: image.clone(), scale: info.scale);
    }
    final paint = Paint();
    ui.FragmentShader? shader;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (program == null) {
      canvas.drawImageRect(image, src, Offset.zero & src.size, paint);
    } else {
      shader = program.fragmentShader()
        ..setFloat(0, src.left)
        ..setFloat(1, src.top)
        ..setFloat(2, whole.width)
        ..setFloat(3, whole.height)
        ..setFloat(4, 1.2 + 2.3 * softness)
        // Wide, very soft edges need a wider look around.
        ..setFloat(5, (_readScale(whole) * (softness > 0.6 ? 2 : 1)).roundToDouble())
        ..setImageSampler(0, image);
      canvas.drawRect(Offset.zero & src.size, paint..shader = shader);
    }
    final picture = recorder.endRecording();
    try {
      final out = await picture.toImage(src.width.round(), src.height.round());
      return CleanPageInfo(
        image: out,
        scale: info.scale,
        // As cut, to the pixel.
        part: Rect.fromLTRB(src.left / image.width, src.top / image.height,
            src.right / image.width, src.bottom / image.height),
        sharpened: program != null,
      );
    } finally {
      picture.dispose();
      shader?.dispose();
    }
  }
}

/// One image, some time from now. Unlike OneFrameImageStreamCompleter it stays
/// alive until then: a page can be let go (a fast flip, the reader closing)
/// while it's still being cleaned.
class _CleanPageCompleter extends ImageStreamCompleter {
  _CleanPageCompleter(Future<ImageInfo> page) {
    final hold = keepAlive();
    page
        .then(setImage, onError: (Object e, StackTrace st) {
          reportError(
            context: ErrorDescription('loading a comic page'),
            exception: e,
            stack: st,
            silent: true,
          );
        })
        .whenComplete(hold.dispose);
  }
}

/// The image a [CleanPageImage] resolves to, and what was done to it.
class CleanPageInfo extends ImageInfo {
  CleanPageInfo({
    required super.image,
    super.scale,
    super.debugLabel,
    this.part = wholePage,
    this.sharpened = false,
  });

  static const wholePage = Rect.fromLTRB(0, 0, 1, 1);

  /// The part of the original page this image shows, 0 to 1 both ways.
  final Rect part;
  final bool sharpened;

  /// [part] of any image: whole for one that isn't a cleaned page.
  static Rect partOf(ImageInfo info) =>
      info is CleanPageInfo ? info.part : wholePage;

  @override
  ImageInfo clone() => CleanPageInfo(
      image: image.clone(),
      scale: scale,
      debugLabel: debugLabel,
      part: part,
      sharpened: sharpened);
}

/// shaders/sharpen.frag, loaded once; null when it can't run here (the page is
/// then only cropped).
class SharpenShader {
  // The program, not a Future of it: see PageCurlShader.
  static ui.FragmentProgram? _program;
  static bool _failed = false;

  static Future<ui.FragmentProgram?> load() async {
    if (_failed) return null;
    try {
      return _program ??= await ui.FragmentProgram.fromAsset('shaders/sharpen.frag');
    } catch (e) {
      _failed = true;
      debugPrint('page cleanup: no sharpening here: $e');
      return null;
    }
  }
}
