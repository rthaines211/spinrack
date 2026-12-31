import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:path/path.dart' as p;

import '../providers/providers.dart';
import '../services/clean_page_image.dart';
import '../services/page_cleanup.dart';
import '../services/turned_page_image.dart';
import 'retry_page.dart';
import 'sharp_page.dart';
import 'zoom_wrapper.dart';

/// The two-page layout (the Mac, and an iPad held sideways): one PageView over
/// spread units (1-2 page indices each, from `pairPages`), each unit fit to
/// the window and pinch-zoomable. Zoom steps, curl and guided view stay in
/// PageReader.
class SpreadReader extends StatefulWidget {
  const SpreadReader({
    super.key,
    required this.controller,
    required this.units,
    required this.pageUrlBuilder,
    this.localPagesPath,
    required this.rtl,
    required this.onPageChanged,
    this.onImageLoaded,
    this.background = Colors.black,
    this.endCardBuilder,
    this.onPageFailed,
    this.onPageProvider,
    this.cleanup,
    this.onPagePart,
    this.turned = const {},
    this.sharpUrl,
    this.onSwipe,
    this.transformationController,
    this.isZoomed = false,
    this.onZoomChanged,
    this.onTransformEnd,
    this.allowPan,
    this.onWheel,
  });

  /// As PageReader's: the provider each page was drawn with.
  final void Function(int page, ImageProvider provider)? onPageProvider;

  /// As PageReader's. The two pages of a unit are cut alike.
  final PageCleanup? cleanup;
  final void Function(int page, Rect part)? onPagePart;

  /// As PageReader's.
  final Map<int, int> turned;
  final String? Function(int page)? sharpUrl;

  /// Mac, with Reduce Motion on: a swipe turns the pages at once (1 on, -1
  /// back) instead of dragging them along.
  final ValueChanged<int>? onSwipe;

  /// The reader's zoom, shared by every unit as PageReader's pages share it.
  /// While [isZoomed], a drag pans and the PageView holds still.
  final TransformationController? transformationController;
  final bool isZoomed;
  final ValueChanged<bool>? onZoomChanged;
  final ValueChanged<Matrix4>? onTransformEnd;
  final bool Function()? allowPan;

  /// Mac: see [ZoomWrapper.onWheel].
  final ValueChanged<Offset>? onWheel;

  /// A page couldn't be shown (load error, missing local file): the reader
  /// still has to hand over from the cover flight.
  final VoidCallback? onPageFailed;

  /// When non-null, an end card follows the last unit; landing on it reports
  /// the page count, as PageReader's end card does.
  final WidgetBuilder? endCardBuilder;

  /// Indexes units, not pages.
  final PageController controller;
  final List<List<int>> units;
  final String Function(int page) pageUrlBuilder;

  /// If set, pages are read from this local directory instead of the network.
  final String? localPagesPath;

  /// The PageView runs right to left and a unit's lower page is on the right.
  final bool rtl;

  /// The page to report for the unit now shown: its first page, except the
  /// last unit, which reports its last page (so finishing reads as finished).
  final ValueChanged<int> onPageChanged;
  final void Function(int page, int width, int height)? onImageLoaded;
  final Color background;

  @override
  State<SpreadReader> createState() => _SpreadReaderState();
}

class _SpreadReaderState extends State<SpreadReader> {
  /// Size listeners still waiting for their first frame.
  final Map<int, (ImageStream, ImageStreamListener)> _listeners = {};

  /// The image each page's size was asked for with (once per image: cleanup
  /// being switched, or a new partner, makes another).
  final Map<int, ImageProvider> _sized = {};

  /// Local page files by name ('001' → 001.jpg), listed once per directory.
  (String, Map<String, File>)? _localFiles;

  @override
  void dispose() {
    for (final (stream, listener) in _listeners.values) {
      stream.removeListener(listener);
    }
    super.dispose();
  }

  ImageProvider? _provider(int page) => switch (_untouched(page)) {
        final image? => TurnedPageImage.of(image, widget.turned[page] ?? 0),
        null => null,
      };

  ImageProvider? _untouched(int page) {
    final dir = widget.localPagesPath;
    if (dir == null) {
      final url = widget.pageUrlBuilder(page);
      return CachedNetworkImageProvider(url,
          headers: imageHeadersOf(context, url));
    }
    if (_localFiles?.$1 != dir) {
      Map<String, File> files;
      try {
        files = {
          for (final f in Directory(dir).listSync().whereType<File>())
            p.basenameWithoutExtension(f.path): f,
        };
      } catch (_) {
        files = {};
      }
      _localFiles = (dir, files);
    }
    final f = _localFiles!.$2[(page + 1).toString().padLeft(3, '0')];
    return f == null ? null : FileImage(f);
  }

  Widget _page(int page, Alignment alignment, {int? mate}) {
    var provider = _provider(page);
    if (provider == null) return _broken();
    if (widget.cleanup case final cleanup?) {
      provider = CleanPageImage(provider, cleanup,
          mate: mate == null ? null : _provider(mate));
    }
    final shown = provider;
    if (widget.onImageLoaded != null && _sized[page] != shown) {
      _sized[page] = shown;
      if (_listeners.remove(page) case (final stream, final listener)?) {
        stream.removeListener(listener);
      }
      widget.onPageProvider?.call(page, provider);
      final stream = provider.resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      // One size is enough; a held listener keeps the decoded page alive
      // outside the image cache's limit. Removed here, not in dispose: an
      // evicted completer throws on a second removeListener.
      void done() {
        if (identical(_listeners[page]?.$2, listener)) _listeners.remove(page);
        stream.removeListener(listener);
      }
      listener = ImageStreamListener((info, _) {
        done();
        final w = info.image.width, h = info.image.height;
        final part = CleanPageInfo.partOf(info);
        info.dispose(); // the listener's own clone
        // Can arrive synchronously (cached) while building.
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _sized[page] != shown) return;
          widget.onPagePart?.call(page, part);
          widget.onImageLoaded!(page, w, h);
        });
      }, onError: (_, _) {
        done();
        if (_sized[page] == shown) _sized.remove(page); // ask again
      });
      // Before addListener: a cached hit calls back inside it.
      _listeners[page] = (stream, listener);
      stream.addListener(listener);
    }
    final sharp = widget.sharpUrl?.call(page);
    return SharpPage(
      on: widget.sharpUrl != null,
      shown: shown,
      sharp: sharp == null
          ? null
          : TurnedPageImage.of(
              CachedNetworkImageProvider(sharp,
                  headers: imageHeadersOf(context, sharp)),
              widget.turned[page] ?? 0),
      alignment: alignment,
      child: Image(
        image: provider,
        fit: BoxFit.contain,
        alignment: alignment,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _broken(),
      ),
    );
  }

  /// A page from the server, asked for again if it failed (see [RetryPage]).
  Widget _retried(Widget Function() page) => widget.localPagesPath != null
      ? page()
      : RetryPage(builder: (_) => page());

  Widget _broken() {
    widget.onPageFailed?.call(); // CoverReveal.ready() is safe during build
    return const BrokenPage();
  }

  @override
  Widget build(BuildContext context) {
    final units = widget.units;
    final onSwipe = widget.onSwipe;
    final pages = ColoredBox(
      color: widget.background,
      child: PageView.builder(
        controller: widget.controller,
        reverse: widget.rtl,
        physics: widget.isZoomed || onSwipe != null ? const NeverScrollableScrollPhysics() : null,
        itemCount: units.length + (widget.endCardBuilder != null ? 1 : 0),
        onPageChanged: (i) => widget.onPageChanged(i >= units.length
            ? units.last.last + 1
            : i == units.length - 1
                ? units[i].last
                : units[i].first),
        itemBuilder: (context, i) {
          if (i >= units.length) return widget.endCardBuilder!(context);
          final unit = units[i];
          // Left to right on screen: in RTL the lower page goes on the right.
          final shown = widget.rtl ? unit.reversed.toList() : unit;
          return ZoomWrapper(
            key: ValueKey(unit.join(',')),
            externalController: widget.transformationController,
            onZoomChanged: widget.onZoomChanged,
            onTransformEnd: widget.onTransformEnd,
            allowPan: widget.allowPan,
            onWheel: widget.onWheel,
            child: Row(
              children: [
                for (var j = 0; j < shown.length; j++)
                  Expanded(
                    child: _retried(() => _page(
                        shown[j],
                        // The two pages meet at the gutter.
                        shown.length == 1
                            ? Alignment.center
                            : j == 0
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                        mate: shown.length == 1 ? null : shown[1 - j],
                        )),
                  ),
              ],
            ),
          );
        },
      ),
    );
    if (onSwipe == null) return pages;
    return GestureDetector(
      onHorizontalDragEnd: widget.isZoomed
          ? null
          : (d) {
              final v = d.primaryVelocity ?? 0;
              if (v.abs() >= 200) onSwipe((v < 0) == widget.rtl ? -1 : 1);
            },
      child: pages,
    );
  }
}
