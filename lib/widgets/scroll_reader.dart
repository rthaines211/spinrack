import 'dart:io';
import 'dart:math' as math;
import '../config/platform.dart';
import '../providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:path/path.dart' as p;
import 'retry_page.dart';
import 'zoom_wrapper.dart';
import '../services/clean_page_image.dart';
import '../services/page_cleanup.dart';
import '../services/page_prefetcher.dart';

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
  });

  @override
  State<ScrollReader> createState() => ScrollReaderState();
}

class ScrollReaderState extends State<ScrollReader> {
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
      c.jumpTo((page * pageHeight).clamp(0.0, c.position.maxScrollExtent));
    }
    _pinPage(page, 3);
  }

  /// Mac: how wide the pages were at the last build.
  double? _lastWidth;

  /// Mac: the window or the pages got another width, so every page gets
  /// another height. Moves the list before it is laid out again, so the same
  /// part of the same page stays at the top.
  void _keepPlace() {
    final width = MediaQuery.sizeOf(context).width * widget.widthFactor;
    final before = _lastWidth;
    _lastWidth = width;
    final c = _effectiveController;
    if (before == null || before <= 0 || before == width || !c.hasClients) return;
    // The list lays its pages out from the first one it has built. Below them
    // is the end page, whose height is its own.
    double? first, end;
    for (final key in _keys.values) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final at = RenderAbstractViewport.maybeOf(box)?.getOffsetToReveal(box, 0).offset;
      if (at == null) continue;
      first = math.min(first ?? at, at);
      end = math.max(end ?? 0, at + box.size.height);
    }
    if (first == null || end == null) return;
    final pixels = c.position.pixels;
    c.position.correctPixels(first +
        (math.min(pixels, end) - first) * width / before +
        math.max(0, pixels - end));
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
      if (y <= top && y + box.size.height > top) return e.key;
    }
    return null;
  }

  /// Scroll [screens] viewports (negative = up): the Mac's space and arrows.
  void scrollByScreens(double screens) {
    final c = _effectiveController;
    if (!c.hasClients) return;
    final pos = c.position;
    c.animateTo(
      (pos.pixels + pos.viewportDimension * screens)
          .clamp(pos.minScrollExtent, pos.maxScrollExtent),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isMac) _keepPlace();
    return NotificationListener<ScrollNotification>(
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
            return widget.endCardBuilder!(context);
          }
          final page = ZoomWrapper(
            key: _keys.putIfAbsent(index, GlobalKey.new),
            child: widget.localPagesPath != null
                ? _buildLocalImage(index)
                : RetryPage(builder: (context) => widget.cleanup != null
                ? _page(_networkPage(index))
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
          return widget.widthFactor >= 1
              ? page
              : Align(
                  heightFactor: 1,
                  child: FractionallySizedBox(
                      widthFactor: widget.widthFactor, child: page),
                );
        },
      ),
    );
  }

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
    return _page(FileImage(pageFile));
  }

  ImageProvider _networkPage(int index) {
    final url = widget.pageUrlBuilder(index);
    return CachedNetworkImageProvider(url, headers: imageHeadersOf(context, url));
  }

  /// [page], cleaned when that's on, keeping a page's shape while it loads:
  /// with no height until then, every page is built at once and there is
  /// nowhere to scroll to, so the comic opens at its start.
  Widget _page(ImageProvider page) => Image(
        image: switch (widget.cleanup) {
          final c? => CleanPageImage(page, c),
          null => page,
        },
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
      );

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
