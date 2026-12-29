import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../providers/connectivity_provider.dart';
import '../providers/cover_color_provider.dart';
import 'cover_flight_route.dart';
import 'look_motion.dart';

/// A cover filling its box from the top, where the title is. A landscape one
/// (a wraparound) shows its right half, the front.
///
/// Tries [urls] in order and shows a plain page when none loads, then tries
/// again once the server is back. It reads the image itself rather than
/// through a widget because the flight into the reader needs its real shape.
class SplashCover extends ConsumerStatefulWidget {
  final String comicId;
  final List<String> urls;

  /// Which part shows when the box crops a tall cover; its top when null.
  final Alignment? alignment;

  /// Shown until the first picture is there; a plain page when null.
  final Widget? meanwhile;

  /// The widest it is ever shown, in image pixels.
  final int width;

  const SplashCover(
      {super.key,
      required this.comicId,
      required this.urls,
      this.alignment,
      this.meanwhile,
      this.width = 1600});

  @override
  ConsumerState<SplashCover> createState() => _SplashCoverState();
}

class _SplashCoverState extends ConsumerState<SplashCover> {
  int _at = 0;
  ImageInfo? _shown;
  ImageStream? _stream;

  /// The picture took a moment, so it fades in rather than popping up.
  bool _late = false;
  late final _listener = ImageStreamListener(_onImage, onError: _onError);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SplashCover old) {
    super.didUpdateWidget(old);
    if (old.comicId != widget.comicId) {
      _shown?.dispose();
      _shown = null;
    }
    if (old.urls.join('\n') != widget.urls.join('\n')) {
      _at = 0;
      _load();
    }
  }

  void _load() {
    _stream?.removeListener(_listener);
    _stream = null;
    if (_at >= widget.urls.length) return;
    final image = ref.read(coverImageProvider(widget.urls[_at]));
    // A page can be a 4000 px scan; no iPad shows more than this of it.
    _stream = ResizeImage(image, width: widget.width, policy: ResizeImagePolicy.fit)
        .resolve(ImageConfiguration.empty)
      ..addListener(_listener);
  }

  void _onImage(ImageInfo info, bool now) {
    if (!mounted) return info.dispose();
    setState(() {
      _late = !now;
      _shown?.dispose();
      _shown = info;
    });
  }

  void _onError(Object _, StackTrace? _) {
    if (!mounted) return;
    setState(() => _at++);
    _load();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _shown?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(connectivityProvider, (was, online) {
      if (online && was == false && _shown == null) {
        _at = 0;
        _load();
      }
    });
    final image = _shown?.image;
    final trying = _at < widget.urls.length;
    if (image == null && trying && widget.meanwhile != null) {
      return widget.meanwhile!;
    }
    if (image == null) {
      return ColoredBox(
        color: context.scheme.s2,
        child: _at < widget.urls.length
            ? null
            : Center(
                child: Icon(Icons.menu_book_rounded,
                    size: 88, color: context.scheme.t4)),
      );
    }
    final aspect = image.width / image.height;
    final from = aspect > 1
        ? Alignment.topRight
        : widget.alignment ?? Alignment.topCenter;
    return CoverAnchor(
      comicId: widget.comicId,
      imageUrl: widget.urls[_at],
      radius: 0,
      aspectRatio: aspect,
      alignment: from,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_late) widget.meanwhile ?? ColoredBox(color: context.scheme.s2),
          TweenAnimationBuilder<double>(
            key: ValueKey((widget.comicId, _late)),
            tween: Tween(begin: _late && !lookStill(context) ? 0 : 1, end: 1),
            duration: lookMove,
            child: RawImage(
              image: image,
              fit: BoxFit.cover,
              alignment: from,
              filterQuality: FilterQuality.medium,
            ),
            builder: (context, shown, child) => shown == 1
                ? child!
                : Opacity(opacity: shown, child: child),
          ),
        ],
      ),
    );
  }
}
