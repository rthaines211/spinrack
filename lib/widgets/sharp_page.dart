import 'package:flutter/material.dart';

import '../services/clean_page_image.dart';

/// Lays the same page drawn larger over [child], in exactly its place, once it
/// is there (a PDF that is zoomed in). [child] goes on giving the page its size,
/// so nothing moves. [sharp] null = nothing over it; [on] false leaves the tree
/// as it is where there never is anything.
class SharpPage extends StatelessWidget {
  final bool on;
  final ImageProvider shown;
  final ImageProvider? sharp;
  final Alignment alignment;
  final Widget child;
  const SharpPage({
    super.key,
    required this.on,
    required this.shown,
    required this.sharp,
    this.alignment = Alignment.center,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => !on
      ? child
      : Stack(children: [
          child,
          if (sharp case final sharp?)
            Positioned.fill(
              child: _Sharp(
                key: ValueKey(sharp),
                shown: shown,
                sharp: sharp,
                alignment: alignment,
              ),
            ),
        ]);
}

class _Sharp extends StatefulWidget {
  final ImageProvider shown, sharp;
  final Alignment alignment;
  const _Sharp(
      {super.key,
      required this.shown,
      required this.sharp,
      required this.alignment});

  @override
  State<_Sharp> createState() => _SharpState();
}

class _SharpState extends State<_Sharp> {
  /// The size of the page as shown, and which part of the whole it is.
  (Size, Rect)? _fit;
  ImageInfo? _image;
  final _listening = <(ImageStream, ImageStreamListener)>[];

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_Sharp old) {
    super.didUpdateWidget(old);
    // Cleaning was switched, so another part of the page may show.
    if (old.shown != widget.shown) {
      _stop();
      _listen();
    }
  }

  void _listen() {
    _on(widget.shown, (info) {
      _fit = (
        Size(info.image.width.toDouble(), info.image.height.toDouble()),
        CleanPageInfo.partOf(info),
      );
      info.dispose();
    });
    _on(widget.sharp, (info) {
      _image?.dispose();
      _image = info;
    });
  }

  void _on(ImageProvider image, void Function(ImageInfo) got) {
    final stream = image.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, sync) {
      if (!mounted) return info.dispose();
      sync ? got(info) : setState(() => got(info));
    }, onError: (_, _) {}); // the page as it was stays
    _listening.add((stream, listener));
    stream.addListener(listener);
  }

  void _stop() {
    for (final (stream, listener) in _listening) {
      stream.removeListener(listener);
    }
    _listening.clear();
  }

  @override
  void dispose() {
    _stop();
    _image?.dispose();
    // Four times the memory of any other page: not kept for later.
    widget.sharp.evict().ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fit = _fit, image = _image;
    if (fit == null || image == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        key: const Key('reader.sharpPage'),
        painter: _SharpPainter(image, fit.$1, fit.$2, widget.alignment),
      ),
    );
  }
}

class _SharpPainter extends CustomPainter {
  final ImageInfo image;
  final Size shown;
  final Rect part;
  final Alignment alignment;
  _SharpPainter(this.image, this.shown, this.part, this.alignment);

  @override
  void paint(Canvas canvas, Size size) {
    final w = image.image.width, h = image.image.height;
    canvas.drawImageRect(
      image.image,
      Rect.fromLTRB(
          part.left * w, part.top * h, part.right * w, part.bottom * h),
      alignment.inscribe(applyBoxFit(BoxFit.contain, shown, size).destination,
          Offset.zero & size),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_SharpPainter old) =>
      old.image != image ||
      old.shown != shown ||
      old.part != part ||
      old.alignment != alignment;
}
