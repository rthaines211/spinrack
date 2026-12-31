import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import '../config/platform.dart';
import '../providers/providers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../services/local_pages.dart';
import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../services/scrubber_geometry.dart';
import '../services/chapter_merge.dart';
import 'look_parts.dart' show lookDisplayStyle;
import 'look_reader.dart';
import 'look_theme.dart';
import 'shimmer_box.dart';

/// Full-screen scrollable grid of every page in the current issue. Tapping a
/// thumbnail pops the route with that page index; the close button pops null.
class PageGridOverlay extends StatefulWidget {
  final int totalPages;
  final int currentPage;
  final String Function(int page) pageUrlBuilder;

  /// A downloaded comic's pages dir: thumbnails come from disk (offline too).
  final String? localPagesPath;
  final List<int> bookmarkPages;
  final List<ReaderChapter> chapters;
  final void Function(int page)? onAddChapter;
  final Color accent;

  const PageGridOverlay({
    super.key,
    required this.totalPages,
    required this.currentPage,
    required this.pageUrlBuilder,
    this.localPagesPath,
    this.bookmarkPages = const [],
    this.chapters = const [],
    this.onAddChapter,
    this.accent = AppTheme.accent,
  });

  @override
  State<PageGridOverlay> createState() => _PageGridOverlayState();
}

class _PageGridOverlayState extends State<PageGridOverlay> {
  Widget? _localThumb(BuildContext context, int page) {
    final dir = widget.localPagesPath;
    final file = dir == null ? null : localPageFile(dir, page);
    if (file == null) return null;
    return Image.file(file,
        fit: BoxFit.cover,
        cacheWidth: 300,
        errorBuilder: (_, _, _) => Container(color: context.scheme.s2));
  }

  final ScrollController _controller = ScrollController();
  bool _didInitialScroll = false;
  late final Set<int> _bookmarkSet = widget.bookmarkPages.toSet();

  static const double _spacing = 8;
  static const double _padding = 16;
  static const double _aspectRatio = 2 / 3; // comic page width / height

  /// Mac: the page the arrow keys are on, once they were used or from the
  /// start: Return opens it.
  late int _at = widget.currentPage.clamp(0, widget.totalPages - 1);
  final FocusNode _keys = FocusNode(debugLabel: 'all pages');
  final GlobalKey _atKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final width = MediaQuery.of(context).size.width;
      _scrollToCurrent(width, pageGridColumns(width));
    });
  }

  @override
  void dispose() {
    _keys.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The pages in rows, as they stand on screen: a chapter starts a new one.
  List<List<int>> _rows(int columns) => [
        for (final s in widget.chapters.isEmpty
            ? [(start: 0, end: widget.totalPages, title: null)]
            : _sections())
          for (var i = s.start; i < s.end; i += columns)
            [for (var p = i; p < s.end && p < i + columns; p++) p],
      ];

  KeyEventResult _onKey(FocusNode node, KeyEvent e, int columns) {
    if (e is KeyUpEvent || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.space) {
      if (e is KeyDownEvent) Navigator.of(context).pop(_at);
      return KeyEventResult.handled;
    }
    final last = widget.totalPages - 1;
    int rows(int by) {
      final all = _rows(columns);
      final row = all.indexWhere((r) => r.contains(_at));
      final to = all[(row + by).clamp(0, all.length - 1)];
      final column = all[row].indexOf(_at);
      return to[column.clamp(0, to.length - 1)];
    }

    final to = switch (k) {
      LogicalKeyboardKey.arrowLeft => _at - 1,
      LogicalKeyboardKey.arrowRight => _at + 1,
      LogicalKeyboardKey.arrowUp => rows(-1),
      LogicalKeyboardKey.arrowDown => rows(1),
      LogicalKeyboardKey.pageUp => rows(-3),
      LogicalKeyboardKey.pageDown => rows(3),
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => last,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    setState(() => _at = to.clamp(0, last));
    _showAt(columns);
    // The keyboard stays on the whole grid, so VoiceOver has to be told.
    SemanticsService.sendAnnouncement(
        View.of(context), 'Page ${_at + 1}', TextDirection.ltr);
    return KeyEventResult.handled;
  }

  /// Brings the picked page into view: near it by its row, for a page that
  /// isn't built yet, then exactly.
  void _showAt(int columns) {
    if (!_controller.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _showExactly()) return;
      final rows = _rows(columns);
      final view = _controller.position;
      final row = rows.indexWhere((r) => r.contains(_at));
      final share = rows.length < 2 ? 0.0 : row / (rows.length - 1);
      _controller.jumpTo(view.maxScrollExtent * share);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showExactly();
      });
    });
  }

  bool _showExactly() {
    final at = _atKey.currentContext;
    if (at == null) return false;
    for (final edge in [
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    ]) {
      Scrollable.ensureVisible(at, alignmentPolicy: edge);
    }
    return true;
  }

  void _scrollToCurrent(double width, int columns) {
    if (_didInitialScroll || !_controller.hasClients) return;
    _didInitialScroll = true;
    if (isMac) return _showAt(columns);
    final cellWidth =
        (width - 2 * _padding - (columns - 1) * _spacing) / columns;
    final cellHeight = cellWidth / _aspectRatio;
    final row = widget.currentPage ~/ columns;
    final target = row * (cellHeight + _spacing);
    _controller.jumpTo(target.clamp(0.0, _controller.position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final grid = LookChrome(builder: _build);
    if (!isMac) return grid;
    final columns = pageGridColumns(MediaQuery.sizeOf(context).width);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(),
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        onKeyEvent: (node, e) => _onKey(node, e, columns),
        child: grid,
      ),
    );
  }

  Widget _build(BuildContext context) {
    final look = lookOn(context);
    final width = MediaQuery.of(context).size.width;
    final columns = pageGridColumns(width);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: look ? Colors.transparent : null,
        centerTitle: look ? false : null,
        titleSpacing: look ? 4 : null,
        titleTextStyle: look
            ? lookDisplayStyle('pages', fontSize: 30, color: Colors.white)
            : null,
        title: Text('${widget.totalPages} pages'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: widget.chapters.isEmpty
          ? GridView.builder(
              controller: _controller,
              padding: const EdgeInsets.all(_padding),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: _spacing,
                crossAxisSpacing: _spacing,
                childAspectRatio: _aspectRatio,
              ),
              itemCount: widget.totalPages,
              itemBuilder: _pageTile,
            )
          : _sectionedBody(columns, look),
    );
  }

  // Section boundaries: [start, endExclusive, title] per chapter, plus an
  // untitled leading section for pages before the first chapter.
  List<({int start, int end, String? title})> _sections() {
    final sorted = [...widget.chapters]
      ..sort((a, b) => a.pageNum.compareTo(b.pageNum));
    final out = <({int start, int end, String? title})>[];
    if (sorted.isEmpty || sorted.first.pageNum > 0) {
      final end = sorted.isEmpty ? widget.totalPages : sorted.first.pageNum;
      out.add((start: 0, end: end, title: null));
    }
    for (var i = 0; i < sorted.length; i++) {
      final start = sorted[i].pageNum;
      final end =
          i + 1 < sorted.length ? sorted[i + 1].pageNum : widget.totalPages;
      out.add((start: start, end: end, title: sorted[i].title));
    }
    return out;
  }

  Widget _sectionedBody(int columns, bool look) {
    final sections = _sections();
    final slivers = <Widget>[];
    for (final s in sections) {
      if (s.title != null) {
        slivers.add(SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(s.title!,
                style: look
                    ? lookDisplayStyle(s.title!,
                        fontSize: 24, color: Colors.white)
                    : const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
          ),
        ));
      }
      slivers.add(SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: _spacing,
            crossAxisSpacing: _spacing,
            childAspectRatio: _aspectRatio,
          ),
          delegate: SliverChildBuilderDelegate(
            (ctx, i) => _pageTile(ctx, s.start + i),
            childCount: s.end - s.start,
          ),
        ),
      ));
    }
    return CustomScrollView(controller: _controller, slivers: slivers);
  }

  Widget _pageTile(BuildContext context, int index) {
    final look = lookOn(context);
    final corner = look ? null : BorderRadius.circular(4);
    // When parked on the end card, currentPage == totalPages (one past the last
    // index), so no cell is highlighted — intentional.
    final isCurrent = index == widget.currentPage;
    final isBookmarked = _bookmarkSet.contains(index);
    final picked = isMac && index == _at;
    final tile = GestureDetector(
      onTap: () => Navigator.of(context).pop(index),
      onLongPress: widget.onAddChapter == null
          ? null
          : () => widget.onAddChapter!(index),
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: corner ?? BorderRadius.zero,
              child: _localThumb(context, index) ?? CachedNetworkImage(
                imageUrl: widget.pageUrlBuilder(index),
                httpHeaders: imageHeadersOf(context, widget.pageUrlBuilder(index)),
                fit: BoxFit.cover,
                placeholder: (_, _) => const ShimmerBox(
                    width: double.infinity, height: double.infinity, radius: 4),
                errorWidget: (_, _, _) => Container(color: context.scheme.s2),
              ),
            ),
          ),
          if (isCurrent)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: corner,
                  border:
                      Border.all(color: widget.accent, width: look ? 5 : 3),
                ),
              ),
            ),
          // Where the arrow keys are: white, round the current page's color.
          if (picked)
            Positioned.fill(
              child: DecoratedBox(
                key: const Key('pageGrid.picked'),
                decoration: BoxDecoration(
                    border: Border.all(
                        color: Colors.white,
                        width: 3,
                        strokeAlign: isCurrent
                            ? BorderSide.strokeAlignOutside
                            : BorderSide.strokeAlignInside)),
              ),
            ),
          if (isBookmarked)
            Positioned(
              top: look ? 0 : 4,
              right: look ? 5 : 4,
              child: Container(
                padding: EdgeInsets.all(look ? 3 : 2),
                decoration: BoxDecoration(
                  color: widget.accent,
                  borderRadius: look ? null : BorderRadius.circular(3),
                ),
                child: Icon(Icons.bookmark,
                    size: look ? 16 : 12, color: Scheme.onAccent(widget.accent)),
              ),
            ),
          Positioned(
            bottom: look ? 0 : 2,
            left: look ? 0 : 4,
            child: look
                ? Container(
                    color: isCurrent ? widget.accent : Colors.black,
                    padding: const EdgeInsets.fromLTRB(6, 2, 6, 1),
                    child: Text('${index + 1}',
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.4),
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: isCurrent
                                ? Scheme.onAccent(widget.accent)
                                : Colors.white)),
                  )
                : Text('${index + 1}',
                style: context.monoCaption
                    .copyWith(fontSize: 9, color: Colors.white70)),
          ),
        ],
      ),
    );
    if (!isMac) return tile;
    return Semantics(
      key: picked ? _atKey : null,
      button: true,
      selected: picked,
      excludeSemantics: true,
      label: [
        'Page ${index + 1}',
        if (isCurrent) 'open now',
        if (isBookmarked) 'bookmarked',
      ].join(', '),
      onTap: () => Navigator.of(context).pop(index),
      child: tile,
    );
  }
}
