import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';

/// A page of the reader's own comic for [GuidedZoomPreview]: a small copy of
/// it, and its panels in reading order as fractions of the page. Whoever asks
/// for one disposes [page].
class ZoomSample {
  final ui.Image page;
  final List<Rect> panels;
  const ZoomSample(this.page, this.panels);

  /// Copies [page] small enough to keep: a panel is shown about a third of a
  /// phone's width across. Takes [page] over.
  static Future<ZoomSample> of(ui.Image page, List<Rect> panels) async {
    const tall = 1200.0;
    final scale = page.height > tall ? tall / page.height : 1.0;
    final size = Size(page.width * scale, page.height * scale);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
        page,
        Offset.zero & Size(page.width.toDouble(), page.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium);
    final picture = recorder.endRecording();
    try {
      return ZoomSample(
          await picture.toImage(size.width.round(), size.height.round()),
          panels);
    } finally {
      picture.dispose();
      page.dispose();
    }
  }
}

/// Where the Pro page asks for a page of the comic that is open. The reader
/// leaves its answer here while it is on screen; null = no comic is open.
class ZoomSampleSource {
  Future<ZoomSample?> Function()? ask;
}

final zoomSampleProvider = Provider((_) => ZoomSampleSource());

/// A picture of guided zoom for the Pro sheet: a page whose frame steps panel
/// by panel, and the screen showing that panel big. The page is the one being
/// read ([zoomSampleProvider]); without one, or until its panels are found, it
/// is a drawing. Still when the system asks for reduced motion.
class GuidedZoomPreview extends ConsumerStatefulWidget {
  final Color accent;
  const GuidedZoomPreview({super.key, required this.accent});

  @override
  ConsumerState<GuidedZoomPreview> createState() => _GuidedZoomPreviewState();
}

/// The drawn page's panels, in reading order, as fractions of the page.
const _panels = [
  Rect.fromLTWH(0.07, 0.05, 0.86, 0.27),
  Rect.fromLTWH(0.07, 0.36, 0.41, 0.28),
  Rect.fromLTWH(0.52, 0.36, 0.41, 0.28),
  Rect.fromLTWH(0.07, 0.68, 0.86, 0.27),
];

const _pageSize = Size(92, 132);
const _screenSize = Size(150, 104);

class _GuidedZoomPreviewState extends ConsumerState<GuidedZoomPreview> {
  int _step = 0;
  Timer? _timer;
  ZoomSample? _own;

  List<Rect> get _shown => _own?.panels ?? _panels;

  @override
  void initState() {
    super.initState();
    _askForPage();
  }

  Future<void> _askForPage() async {
    ZoomSample? own;
    try {
      own = await ref.read(zoomSampleProvider).ask?.call();
    } catch (e) {
      debugPrint('zoom preview: $e'); // the drawing stays
    }
    if (own == null) return;
    if (!mounted) return own.page.dispose();
    setState(() {
      _own = own;
      _step = 0;
    });
    // The first panel gets its full time.
    if (_timer != null) {
      _timer!.cancel();
      _start();
    }
  }

  void _start() =>
      _timer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
        if (mounted) setState(() => _step = (_step + 1) % _shown.length);
      });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _timer?.cancel();
      _timer = null;
    } else if (_timer == null) {
      _start();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _own?.page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    final own = _own;
    final panels = _shown;
    final panel = panels[_step];
    // A page of its own shape, in the drawn one's place.
    final page = own == null
        ? _pageSize
        : applyBoxFit(
                BoxFit.contain,
                Size(own.page.width.toDouble(), own.page.height.toDouble()),
                _pageSize)
            .destination;
    Widget art(int i) => own == null
        ? _PanelArt(index: i, accent: widget.accent)
        : _OwnPanel(own.page, panels[i]);
    const motion = Duration(milliseconds: 350);
    return Semantics(
      label: 'Guided zoom: the reader steps through a page panel by panel.',
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The page, with the current panel framed.
            Container(
              width: page.width,
              height: page.height,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: scheme.s3,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Stack(
                children: [
                  if (own != null)
                    Positioned.fill(
                      key: const Key('zoomPreview.ownPage'),
                      child: Opacity(
                        opacity: 0.35,
                        child: _OwnPanel(
                            own.page, const Rect.fromLTWH(0, 0, 1, 1)),
                      ),
                    ),
                  for (var i = 0; i < panels.length; i++)
                    Positioned.fromRect(
                      rect: _scale(panels[i], page),
                      child: AnimatedOpacity(
                        duration: motion,
                        opacity: i == _step ? 1 : own == null ? 0.35 : 0,
                        child: art(i),
                      ),
                    ),
                  AnimatedPositioned.fromRect(
                    duration: motion,
                    curve: Curves.easeInOut,
                    rect: _scale(panel, page).inflate(own == null ? 2 : 0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: widget.accent, width: 2),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Icon(Icons.arrow_forward_rounded, color: scheme.t3),
            ),
            // The screen: the current panel, as big as it fits.
            Container(
              width: _screenSize.width,
              height: _screenSize.height,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: scheme.bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.hairStrong, width: 2),
              ),
              child: Center(
                child: AnimatedSwitcher(
                  duration: motion,
                  child: AspectRatio(
                    key: ValueKey((own, _step)),
                    aspectRatio: (panel.width * page.width) /
                        (panel.height * page.height),
                    child: art(_step),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Rect _scale(Rect r, Size s) =>
      Rect.fromLTWH(r.left * s.width, r.top * s.height, r.width * s.width,
          r.height * s.height);
}

/// The [part] (fractions) of a page of the reader's own comic.
class _OwnPanel extends StatelessWidget {
  final ui.Image page;
  final Rect part;
  const _OwnPanel(this.page, this.part);

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _OwnPanelPainter(page, part),
        child: const SizedBox.expand(),
      );
}

class _OwnPanelPainter extends CustomPainter {
  final ui.Image page;
  final Rect part;
  _OwnPanelPainter(this.page, this.part);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
      page,
      _GuidedZoomPreviewState._scale(
          part, Size(page.width.toDouble(), page.height.toDouble())),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium);

  @override
  bool shouldRepaint(_OwnPanelPainter old) =>
      old.page != page || old.part != part;
}

/// One panel's drawing: a sky, a figure, and a balloon in some.
class _PanelArt extends StatelessWidget {
  final int index;
  final Color accent;
  const _PanelArt({required this.index, required this.accent});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: CustomPaint(
          painter: _PanelPainter(index, accent, context.scheme),
          child: const SizedBox.expand(),
        ),
      );
}

class _PanelPainter extends CustomPainter {
  final int index;
  final Color accent;
  final Scheme scheme;
  _PanelPainter(this.index, this.accent, this.scheme);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final sky = Color.lerp(scheme.s1, accent, 0.12 + 0.08 * index)!;
    canvas.drawRect(Offset.zero & size, Paint()..color = sky);
    // Ground.
    canvas.drawRect(Rect.fromLTWH(0, h * 0.78, w, h * 0.22),
        Paint()..color = Color.lerp(scheme.s2, accent, 0.25)!);
    // A figure: head and body, placed differently per panel.
    final x = w * const [0.3, 0.5, 0.45, 0.7][index];
    final r = h * 0.11;
    final ink = Paint()..color = scheme.t2;
    canvas.drawCircle(Offset(x, h * 0.42), r, ink);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(x, h * 0.66), width: r * 2.2, height: h * 0.26),
            Radius.circular(r * 0.6)),
        ink);
    // A balloon in panels 1 and 4.
    if (index == 0 || index == 3) {
      final balloon = Rect.fromLTWH(
          index == 0 ? w * 0.5 : w * 0.12, h * 0.1, w * 0.34, h * 0.24);
      canvas.drawOval(balloon, Paint()..color = Colors.white.withValues(alpha: 0.92));
    }
  }

  @override
  bool shouldRepaint(_PanelPainter old) =>
      old.index != index || old.accent != accent || old.scheme != scheme;
}
