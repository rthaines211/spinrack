import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import '../config/platform.dart';
import '../providers/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:path/path.dart' as p;
import 'retry_page.dart';
import 'sharp_page.dart';
import 'zoom_wrapper.dart';
import '../services/clean_page_image.dart';
import '../services/page_cleanup.dart';
import '../services/page_prefetcher.dart';
import '../services/turned_page_image.dart';

class ScrollReader extends StatefulWidget {
  final int pageCount;
  final String Function(int page) pageUrlBuilder;
  final ScrollController? scrollController;
  final PagePrefetcher? prefetcher;

  /// If set, pages are read from this local directory instead of network URLs.
  final String? localPagesPath;

  /// When non-null, an extra virtual page is appended at index pageCount.
  /// Used to render an end-of-issue card. Mirrors PageReader's endCardBuilder.
  final WidgetBuilder? endCardBuilder;

  /// Called when the page covering the top of the view changes.
  final ValueChanged<int>? onPageChanged;

  /// If > 0 and no external scrollController is supplied, the list opens
  /// with this page at the top.
  final int initialPage;

  /// Width / height of a page not loaded yet. Its placeholder takes that
  /// shape so pages above don't shift what's on screen as they load.
  final double pageAspect;

  /// Cut borders and sharpen soft scans; null shows every page as it is.
  final PageCleanup? cleanup;

  /// How much of the window's width the pages take, in the middle of it.
  final double widthFactor;

  /// Mac: the space between two pages.
  final double gap;

  /// Mac: the quarter turns pages are shown with.
  final Map<int, int> turned;

  /// Mac: where to get a page drawn larger, and how wide it comes without
  /// that. Null when there is no such thing.
  final String Function(int page)? sharpUrl;
  final double? Function(int page)? pageWidth;

  const ScrollReader({
    super.key,
    required this.pageCount,
    required this.pageUrlBuilder,
    this.scrollController,
    this.prefetcher,
    this.localPagesPath,
    this.endCardBuilder,
    this.onPageChanged,
    this.initialPage = 0,
    this.pageAspect = 2 / 3,
    this.cleanup,
    this.widthFactor = 1,
    this.gap = 0,
    this.turned = const {},
    this.sharpUrl,
    this.pageWidth,
  });

  @override
  State<ScrollReader> createState() => ScrollReaderState();
}

class ScrollReaderState extends State<ScrollReader>
    with SingleTickerProviderStateMixin {
  int _lastPrefetchedPage = -1;
  int _lastReportedPage = -1;
  ScrollController? _internalController;

  /// Built pages' keys, so the page at the top is read from real layout
  /// (pages are fit-width, often taller than the screen) rather than guessed.
  final Map<int, GlobalKey> _keys = {};
  final GlobalKey _viewKey = GlobalKey();

  /// Local page files by name ('001' → 001.jpg), listed once per directory
  /// instead of on every page build.
  (String, Map<String, File>)? _localFiles;

  ScrollController get _effectiveController =>
      widget.scrollController ?? (_internalController ??= ScrollController());

  @override
  void initState() {
    super.initState();
    if (isMac) {
      _zoomAnim = AnimationController(
          vsync: this, duration: const Duration(milliseconds: 200));
    }
    if (widget.scrollController == null && widget.initialPage > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) jumpToPage(widget.initialPage);
      });
    }
  }

  /// Put [page] at the top. Only built pages have a layout: jump near it
  /// using the placeholder height, then pin it once it's built.
  void jumpToPage(int page) {
    final c = _effectiveController;
    if (!c.hasClients) return;
    final pageHeight =
        (context.size?.width ?? 0) * widget.widthFactor / widget.pageAspect;
    if (pageHeight > 0) {
      c.jumpTo((page * (pageHeight + widget.gap)).clamp(0.0, c.position.maxScrollExtent));
    }
    _pinPage(page, 3);
  }

  /// Mac: how wide the pages were at the last build.
  double? _lastWidth;
  double _lastGap = 0;

  /// Mac: the window or the pages got another width, so every page gets
  /// another height, or the space between them changed. Moves the list before it is laid out again, so the same
  /// part of the same page stays at the top.
  void _keepPlace() {
    final width = MediaQuery.sizeOf(context).width * widget.widthFactor;
    final before = _lastWidth, gap = _lastGap;
    _lastWidth = width;
    _lastGap = widget.gap;
    final c = _effectiveController;
    if (before == null ||
        before <= 0 ||
        (before == width && gap == widget.gap) ||
        !c.hasClients) {
      return;
    }
    // The list lays its pages out from the first one it has built. The spaces
    // between them, and the end page below, don't grow with the width.
    final pages = <({int page, double top, double height})>[];
    for (final MapEntry(key: page, value: key) in _keys.entries) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final at = RenderAbstractViewport.maybeOf(box)?.getOffsetToReveal(box, 0).offset;
      if (at != null) pages.add((page: page, top: at, height: box.size.height));
    }
    if (pages.isEmpty) return;
    pages.sort((a, b) => a.top.compareTo(b.top));
    double space(int page, double gap) => page == 0 ? 0 : gap;
    final pixels = c.position.pixels;
    var top = pages.first.top - space(pages.first.page, gap);
    var to = pixels;
    for (final p in pages) {
      top += space(p.page, widget.gap);
      // In the space above a page: as far above it as before.
      final into = pixels - p.top;
      to = top +
          (into <= 0
              ? into.clamp(-space(p.page, widget.gap), 0.0)
              : math.min(into, p.height) * width / before +
                  math.max(0, into - p.height));
      top += p.height * width / before;
      if (into < p.height) break;
    }
    c.position.correctPixels(math.max(0, to));
  }

  /// Mac: the pages on screen that show larger than they came, once nothing
  /// has moved for a moment.
  Set<int> _sharp = const {};
  Timer? _sharpWait;

  void _lookCloser() {
    if (widget.sharpUrl == null) return;
    _sharpWait?.cancel();
    _sharpWait = Timer(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      final view = context.findRenderObject() as RenderBox?;
      if (view == null || !view.hasSize) return;
      final width = view.size.width *
          widget.widthFactor *
          _zoom *
          MediaQuery.devicePixelRatioOf(context);
      final window = view.localToGlobal(Offset.zero) & view.size;
      final sharp = <int>{};
      for (final MapEntry(key: page, value: key) in _keys.entries) {
        final came = widget.pageWidth?.call(page);
        if (came == null || width <= came * 1.1) continue;
        final box = key.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.attached || !box.hasSize) continue;
        final top = box.localToGlobal(Offset.zero).dy;
        final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
        if (bottom > window.top && top < window.bottom) sharp.add(page);
      }
      if (!setEquals(sharp, _sharp)) setState(() => _sharp = sharp);
    });
  }

  bool _topCheckScheduled = false;

  void _scheduleTopCheck() {
    if (_topCheckScheduled) return;
    _topCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _topCheckScheduled = false;
      if (!mounted) return;
      if (widget.prefetcher != null) _checkPrefetch(context);
      _checkPageChanged();
      _lookCloser();
    });
  }

  void _pinPage(int page, int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _keys[page]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx);
      } else if (tries > 0) {
        _pinPage(page, tries - 1);
      }
    });
  }

  /// The page covering the top of the view, from the built pages' layout.
  int? _pageAtTop() {
    final view = _viewKey.currentContext?.findRenderObject() as RenderBox?;
    if (view == null || !view.hasSize) return null;
    return pageAt(view.localToGlobal(Offset.zero).dy + 1);
  }

  /// The page at height [top] on the screen, null when none is there.
  int? pageAt(double top) {
    for (final e in _keys.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
      if (y <= top && bottom > top) return e.key;
    }
    return null;
  }

  /// Where the keys are taking the list, until it's there. Another press on the
  /// way goes on from here, so no press is lost.
  double? _goal;
  int _going = 0;

  /// Scroll [screens] viewports (negative = up): the Mac's space and arrows.
  /// A key held down ([again]) waits for each step to end.
  void scrollByScreens(double screens, {bool again = false}) {
    final c = _effectiveController;
    if (!c.hasClients || (again && _goal != null)) return;
    final pos = c.position;
    final to = ((_goal ?? pos.pixels) + pos.viewportDimension * screens)
        .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (isMac && (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return c.jumpTo(to);
    }
    _goal = to;
    final mine = ++_going;
    c
        .animateTo(to,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut)
        .whenComplete(() {
      if (mine == _going) _goal = null;
    });
  }

  // Mac: all pages zoom together, as one long sheet. [_zoom] is how much larger
  // than its width in the window it is, [_left] how far its left edge is out
  // of view (0 or less). Up and down stays the list's own scrolling.
  double _zoom = 1;
  double _left = 0;
  Size _view = Size.zero;
  static const _maxZoom = 5.0;
  late final AnimationController _zoomAnim;
  VoidCallback? _zoomStep;

  bool get zoomed => _zoom > 1.001;
  @visibleForTesting
  double get zoom => _zoom;

  /// Makes the pages [zoom] times their width, with what is at [at] in the
  /// window staying there.
  void _setZoom(double zoom, Offset at) {
    final to = zoom.clamp(1.0, _maxZoom).toDouble();
    if (to == _zoom) return;
    final c = _effectiveController;
    if (c.hasClients) {
      final pos = c.position;
      if (pos.isScrollingNotifier.value) pos.jumpTo(pos.pixels); // ends it
      pos.correctPixels(math.max(pos.minScrollExtent,
          pos.pixels + at.dy / _zoom - at.dy / to));
    }
    setState(() {
      _left = at.dx - (at.dx - _left) / _zoom * to;
      _zoom = to;
      _keepSides();
    });
    _scheduleTopCheck();
  }

  void _keepSides() => _left = _left.clamp(_view.width * (1 - _zoom), 0.0);

  /// Moves zoomed pages by [by] on the screen.
  void _move(Offset by) {
    final c = _effectiveController;
    if (by.dy != 0 && c.hasClients) c.position.pointerScroll(-by.dy / _zoom);
    final was = _left;
    _left += by.dx;
    _keepSides();
    if (_left != was) setState(() {});
  }

  void _stopZoom() {
    _zoomAnim.stop();
    if (_zoomStep case final step?) _zoomAnim.removeListener(step);
    _zoomStep = null;
    _zoomGoal = null;
  }

  double? _zoomGoal;

  void zoomTo(double zoom, [Offset? at]) {
    final to = zoom.clamp(1.0, _maxZoom).toDouble();
    final where = at ?? _view.center(Offset.zero);
    _stopZoom();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return _setZoom(to, where);
    }
    final from = _zoom;
    _zoomGoal = to;
    void step() => _setZoom(
        from + (to - from) * Curves.easeInOut.transform(_zoomAnim.value), where);
    _zoomStep = step;
    _zoomAnim.addListener(step);
    _zoomAnim.forward(from: 0).whenComplete(_stopZoom);
  }

  void zoomBy(double factor) => zoomTo((_zoomGoal ?? _zoom) * factor);

  /// A double click or a two-finger double tap at [at]: closer, or back.
  void toggleZoom(Offset at) => zoomTo(zoomed ? 1 : 2, at);

  double _pinchFrom = 1;

  /// ⌘ and the wheel zoom; on zoomed pages the wheel alone goes sideways too,
  /// at the speed the pages have on the screen.
  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final zooms = HardwareKeyboard.instance.isMetaPressed;
    if (!zooms && !zoomed) return; // the list's own
    // Asked before the list is, so it leaves this one alone.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!zooms) return _move(-event.scrollDelta);
      _stopZoom();
      final view = context.findRenderObject()! as RenderBox;
      _setZoom(_zoom * math.exp(-event.scrollDelta.dy / 200),
          view.globalToLocal(event.position));
    });
  }

  /// Mac: [list] as one sheet to zoom.
  Widget _zoomable(Widget list) => LayoutBuilder(builder: (context, box) {
        _view = box.biggest;
        _keepSides();
        return GestureDetector(
          onScaleStart: (_) {
            _stopZoom();
            _pinchFrom = _zoom;
          },
          onScaleUpdate: (d) {
            if (d.scale != 1) _setZoom(_pinchFrom * d.scale, d.localFocalPoint);
            if (zoomed) _move(d.focalPointDelta);
          },
          child: ClipRect(
            child: Transform(
              transform: Matrix4.identity()
                ..translateByDouble(_left, 0, 0, 1)
                ..scaleByDouble(_zoom, _zoom, 1, 1),
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: _view.width,
                maxWidth: _view.width,
                minHeight: _view.height / _zoom,
                maxHeight: _view.height / _zoom,
                child: list,
              ),
            ),
          ),
        );
      });

  @override
  void dispose() {
    _sharpWait?.cancel();
    if (isMac) _zoomAnim.dispose();
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isMac) _keepPlace();
    final Widget list = NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        // The notification comes before the pages it scrolled to are laid
        // out, so read the page at the top once the frame is done.
        if (notification is ScrollUpdateNotification ||
            notification is ScrollEndNotification) {
          _scheduleTopCheck();
        }
        return false;
      },
      child: ListView.builder(
        key: _viewKey,
        controller: _effectiveController,
        itemCount: widget.endCardBuilder != null
            ? widget.pageCount + 1
            : widget.pageCount,
        itemBuilder: (context, index) {
          if (widget.endCardBuilder != null && index == widget.pageCount) {
            return _forWheel(widget.endCardBuilder!(context));
          }
          final page = _onePage(
            key: _keys.putIfAbsent(index, GlobalKey.new),
            child: widget.localPagesPath != null
                ? _buildLocalImage(index)
                : RetryPage(builder: (context) => widget.cleanup != null ||
                        widget.sharpUrl != null ||
                        widget.turned.containsKey(index)
                ? _page(index, _networkPage(index))
                : CachedNetworkImage(
                    imageUrl: widget.pageUrlBuilder(index),
                    httpHeaders: imageHeadersOf(context, widget.pageUrlBuilder(index)),
                    fit: BoxFit.fitWidth,
                    width: double.infinity,
                    placeholder: (_, _) => AspectRatio(
                      aspectRatio: widget.pageAspect,
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                    errorWidget: (_, _, _) => _broken(),
                  )),
          );
          final placed = widget.widthFactor >= 1
              ? page
              : Align(
                  heightFactor: 1,
                  child: FractionallySizedBox(
                      widthFactor: widget.widthFactor, child: page),
                );
          return _forWheel(widget.gap > 0 && index > 0
              ? Padding(
                  padding: EdgeInsets.only(top: widget.gap), child: placed)
              : placed);
        },
      ),
    );
    return isMac ? _zoomable(list) : list;
  }

  /// On the Mac all pages zoom together; elsewhere each on its own.
  Widget _onePage({required Key key, required Widget child}) => isMac
      ? KeyedSubtree(key: key, child: child)
      : ZoomWrapper(key: key, child: child);

  /// Inside the list, so that the wheel is asked about here first.
  Widget _forWheel(Widget item) => isMac
      ? Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: _onWheel,
          child: item,
        )
      : item;

  Widget _buildLocalImage(int index) {
    final dirPath = widget.localPagesPath!;
    if (_localFiles?.$1 != dirPath) {
      Map<String, File> files;
      try {
        files = {
          for (final f in Directory(dirPath).listSync().whereType<File>())
            p.basenameWithoutExtension(f.path): f,
        };
      } catch (_) {
        files = {};
      }
      _localFiles = (dirPath, files);
    }
    final pageFile =
        _localFiles!.$2[(index + 1).toString().padLeft(3, '0')];
    if (pageFile == null) {
      return const SizedBox(
        height: 200,
        child: BrokenPage(),
      );
    }
    return _page(index, FileImage(pageFile));
  }

  ImageProvider _networkPage(int index) => _network(widget.pageUrlBuilder(index));

  ImageProvider _network(String url) {
    return CachedNetworkImageProvider(url, headers: imageHeadersOf(context, url));
  }

  /// [page], cleaned when that's on, keeping a page's shape while it loads:
  /// with no height until then, every page is built at once and there is
  /// nowhere to scroll to, so the comic opens at its start.
  Widget _page(int index, ImageProvider image) {
    final turns = widget.turned[index] ?? 0;
    final page = TurnedPageImage.of(image, turns);
    final shown = switch (widget.cleanup) {
      final c? => CleanPageImage(page, c),
      null => page,
    };
    return SharpPage(
      on: widget.sharpUrl != null,
      shown: shown,
      sharp: _sharp.contains(index)
          ? TurnedPageImage.of(_network(widget.sharpUrl!(index)), turns)
          : null,
      child: Image(
        image: shown,
        fit: BoxFit.fitWidth,
        width: double.infinity,
        gaplessPlayback: true,
        frameBuilder: (_, child, frame, _) => frame != null
            ? child
            : AspectRatio(
                aspectRatio: widget.pageAspect,
                child: const Center(child: CircularProgressIndicator()),
              ),
        errorBuilder: (_, _, _) => _broken(),
      ),
    );
  }

  /// As tall as the page would be, so the place holds when it loads after all.
  Widget _broken() => AspectRatio(
      aspectRatio: widget.pageAspect, child: const BrokenPage());

  void _checkPrefetch(BuildContext context) {
    final controller = _effectiveController;
    if (!controller.hasClients) return;

    final currentPage = _pageAtTop();
    if (currentPage == null) return;

    if (currentPage != _lastPrefetchedPage) {
      _lastPrefetchedPage = currentPage;
      widget.prefetcher?.onPageChanged(
        currentPage: currentPage,
        context: context,
      );
    }
  }

  void _checkPageChanged() {
    if (widget.onPageChanged == null) return;
    // At the bottom it's the end page, or the last one without an end page,
    // whatever is still at the top. The end page stays the page while most of
    // it shows: a nudge back up doesn't make the comic unfinished.
    final last =
        widget.endCardBuilder != null ? widget.pageCount : widget.pageCount - 1;
    final c = _effectiveController;
    final atEnd = c.hasClients &&
        c.position.extentAfter <
            (last == widget.pageCount && _lastReportedPage == last
                ? c.position.viewportDimension / 2
                : 1);
    final page = atEnd ? last : _pageAtTop();
    if (page == null) return;
    if (page != _lastReportedPage) {
      _lastReportedPage = page;
      widget.onPageChanged!(page);
    }
  }
}
