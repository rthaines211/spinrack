import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_sizes.dart';
import 'shop_parts.dart';

/// A sliver of [ShelfItem]s on wooden shelves, as many across as fit.
///
/// Made for a window that is being dragged wider or narrower: that only lays
/// out and paints, no item is built again. The comics at the top stay at the
/// top, and when one more or one fewer fits across, they glide to their new
/// places instead of jumping there.
class ShelfGrid extends ConsumerStatefulWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// How wide a cover is, about, at the middle [CoverSize]; see [shelfFit].
  final double target;

  /// Between covers, and from one shelf's labels to the next one's covers.
  final double gap, rowGap;

  /// The items have a title and a line under them.
  final bool labelled;

  /// Follows the [CoverSize] someone chose.
  final bool sized;

  const ShelfGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.target = 118,
    this.gap = 22,
    this.rowGap = 22,
    this.labelled = true,
    this.sized = false,
  });

  static const glide = Duration(milliseconds: 240);

  @override
  ConsumerState<ShelfGrid> createState() => ShelfGridState();
}

class ShelfGridState extends ConsumerState<ShelfGrid>
    with SingleTickerProviderStateMixin {
  late final _glide =
      AnimationController(vsync: this, duration: ShelfGrid.glide, value: 1);
  late final _motion = _Motion(_glide);

  _RenderShelves? get _shelves {
    final render = context.findRenderObject();
    return render is _RenderShelves && render._fit != null ? render : null;
  }

  /// How many stand on one shelf now.
  int get columns => _shelves?._fit!.count ?? 1;

  /// Scrolls until item [i] is whole on screen, if it isn't already.
  void reveal(int i) {
    final shelves = _shelves;
    if (shelves == null) return;
    final place = shelves._fit!.place(i);
    final position = Scrollable.of(context).position;
    final top = shelves.constraints.precedingScrollExtent + place.top;
    final room = widget.gap / 2;
    final first = top - room,
        last = top + place.height + room - position.viewportDimension;
    final to = position.pixels.clamp(math.min(first, last), first).toDouble();
    if (to != position.pixels) {
      position.jumpTo(
          to.clamp(position.minScrollExtent, position.maxScrollExtent));
    }
  }

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final w = widget;
    final rule = (
      target: w.sized
          ? w.target * ref.watch(coverSizeProvider).scale
          : w.target,
      gap: w.gap,
      rowGap: w.rowGap,
      under: w.labelled
          ? ShelfItem.labelGap + ShelfItem.labelHeight(context)
          : ShelfPlank.height,
    );
    return _Shelves(
      motion: _motion,
      rule: rule,
      plank: c.plank,
      plankEdge: c.plankEdge,
      // Behind another page the glide would wait, and play on the way back.
      still: MediaQuery.disableAnimationsOf(context) ||
          !TickerMode.valuesOf(context).enabled,
      child: SliverPadding(
        padding: EdgeInsets.fromLTRB(shelfInset, 0, shelfInset, w.rowGap),
        sliver: SliverGrid(
          gridDelegate: _ShelfDelegate(rule),
          delegate: SliverChildBuilderDelegate(
            childCount: w.itemCount,
            // Inside the glide, so a moving cover isn't painted again.
            addRepaintBoundaries: false,
            (context, i) => _Glides(
              motion: _motion,
              index: i,
              child: RepaintBoundary(child: w.itemBuilder(context, i)),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the measures of the shelves follow from, besides the width. [under] is
/// the room under a cover for its label.
typedef _Rule = ({double target, double gap, double rowGap, double under});

/// The measures of shelves of one width.
class _Fit {
  final int count;
  final double cover, coverHeight, gap, row, item;

  _Fit._(this.count, this.cover, _Rule r)
      : coverHeight = shelfCoverHeight(cover),
        gap = r.gap,
        item = shelfCoverHeight(cover) + r.under,
        row = shelfCoverHeight(cover) + r.under + r.rowGap;

  /// For covers across [width], the shelf's overhang not included.
  factory _Fit(double width, _Rule r) {
    final fit = shelfFit(width, target: r.target, gap: r.gap);
    return _Fit._(fit.count, fit.cover, r);
  }

  Rect place(int i) => Rect.fromLTWH((i % count) * (cover + gap),
      (i ~/ count) * row, cover, item);

  double plank(int r) => r * row + coverHeight;
}

class _ShelfDelegate extends SliverGridDelegate {
  final _Rule rule;
  const _ShelfDelegate(this.rule);

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final f = _Fit(constraints.crossAxisExtent, rule);
    return SliverGridRegularTileLayout(
      crossAxisCount: f.count,
      mainAxisStride: f.row,
      crossAxisStride: f.cover + f.gap,
      childMainAxisExtent: f.item,
      childCrossAxisExtent: f.cover,
      reverseCrossAxis: false,
    );
  }

  @override
  bool shouldRelayout(_ShelfDelegate old) => old.rule != rule;
}

/// The glide from one number of covers across to another. Places are measured
/// from the top of what is in view, so a shelf that scrolled along stays put.
class _Motion {
  final AnimationController controller;
  _Motion(this.controller);

  late _Fit _to;

  /// The scroll offset the resize left, [_to]'s places are seen from.
  double _scroll = 0;
  Rect Function(int item)? _from;
  double Function(int row)? _fromPlank;

  bool get gliding => controller.value < 1 && _from != null;
  double get _k => Curves.easeOutCubic.transform(controller.value);

  /// Late: by then the ones gliding by have cleared the place.
  double get _fade => const Interval(0.35, 1).transform(controller.value);

  /// The shelves are now [fit], seen from [scroll].
  void moved(_Fit fit, double scroll) {
    _to = fit;
    _scroll = scroll;
  }

  /// Glides from where everything is seen now, at [scroll], to [fit] seen from
  /// [to]. [rows] is how many shelves further down the same comics now stand.
  void begin(_Fit fit, double scroll, double to, int rows) {
    final old = _to;
    // Mid-glide, from where things are on their way.
    final from = gliding ? _from : null, fromPlank = gliding ? _fromPlank : null;
    final k = gliding ? _k : 1.0;
    final scrolled = scroll - _scroll;
    _from = (i) {
      final there = old.place(i).translate(0, -scroll);
      if (from == null) return there;
      final before = from(i).translate(0, -scrolled);
      return _wraps(before, there, old) ? there : Rect.lerp(before, there, k)!;
    };
    _fromPlank = (r) {
      final there = old.plank(r - rows) - scroll;
      if (fromPlank == null) return there;
      return there + (fromPlank(r - rows) - scrolled - there) * (1 - k);
    };
    moved(fit, to);
    controller.forward(from: 0);
  }

  /// From one end of a shelf to the other end of the next.
  static bool _wraps(Rect from, Rect to, _Fit fit) =>
      (from.left - to.left).abs() > fit.count * (fit.cover + fit.gap) / 2;

  /// Where item [i] is drawn, next to its real place: moved by [by] and
  /// [scale]d, or fading in where it is.
  ({Offset by, double scale, double opacity}) item(int i) {
    final to = _to.place(i).translate(0, -_scroll);
    final from = _from!(i);
    final k = _k;
    if (_wraps(from, to, _to)) {
      return (by: Offset.zero, scale: 1, opacity: _fade);
    }
    return (
      by: (from.topLeft - to.topLeft) * (1 - k),
      scale: 1 + (from.width / to.width - 1) * (1 - k),
      opacity: 1,
    );
  }

  /// How far plank [r] is drawn from its real place.
  double plank(int r) =>
      gliding ? (_fromPlank!(r) - (_to.plank(r) - _scroll)) * (1 - _k) : 0;
}

/// Paints the planks behind its child, and keeps the reader's place when the
/// width changes.
class _Shelves extends SingleChildRenderObjectWidget {
  final _Motion motion;
  final _Rule rule;
  final Color plank, plankEdge;
  final bool still;
  const _Shelves(
      {required this.motion,
      required this.rule,
      required this.plank,
      required this.plankEdge,
      required this.still,
      required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderShelves(motion, rule, plank, plankEdge, still);

  @override
  void updateRenderObject(BuildContext context, _RenderShelves render) => render
    ..rule = rule
    ..still = still
    ..colors = (plank, plankEdge);
}

class _RenderShelves extends RenderProxySliver {
  final _Motion motion;
  _RenderShelves(
      this.motion, this._rule, Color plank, Color plankEdge, this.still)
      : _colors = (plank, plankEdge);

  bool still;

  _Rule _rule;
  set rule(_Rule value) {
    if (value == _rule) return;
    _rule = value;
    markNeedsLayout();
  }

  (Color, Color) _colors;
  set colors((Color, Color) value) {
    if (value == _colors) return;
    _colors = value;
    markNeedsPaint();
  }

  _Fit? _fit;

  /// The first comic in view and how much of its shelf is above the edge, kept
  /// while the window is dragged back and forth, so rounding to whole shelves
  /// doesn't add up. A scroll sets a new one.
  ({int item, double part, double scroll})? _top;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    motion.controller.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    motion.controller.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void performLayout() {
    final fit = _Fit(constraints.crossAxisExtent - 2 * shelfInset, _rule);
    final old = _fit;
    _fit = fit;
    if (old == null) {
      motion.moved(fit, constraints.scrollOffset);
    } else if (fit.count != old.count || fit.row != old.row) {
      final scroll = constraints.scrollOffset;
      var to = scroll;
      var rows = 0;
      if (scroll > 0) {
        var top = _top;
        if (top == null || (top.scroll - scroll).abs() > 0.5) {
          final row = scroll ~/ old.row;
          top = (item: row * old.count, part: scroll / old.row - row, scroll: 0);
        }
        rows = top.item ~/ fit.count - scroll ~/ old.row;
        to = (top.item ~/ fit.count + top.part) * fit.row;
        _top = (item: top.item, part: top.part, scroll: to);
      }
      if (fit.count != old.count && !still) {
        motion.begin(fit, scroll, to, rows);
      } else {
        motion.moved(fit, to);
      }
      // The viewport moves there and lays this out again, in the same frame.
      if ((to - scroll).abs() > 0.01) {
        geometry = SliverGeometry(scrollOffsetCorrection: to - scroll);
        return;
      }
    }
    super.performLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final extent = geometry!.scrollExtent;
    final fit = _fit!;
    if (geometry!.visible && extent > 0) {
      final top = constraints.scrollOffset;
      final (plank, edge) = _colors;
      final width = constraints.crossAxisExtent;
      const round = Radius.circular(2);
      final first = math.max(0, top ~/ fit.row - 1);
      // The room left is endless inside another scrolling page.
      final end = math.min(extent, top + constraints.remainingPaintExtent);
      final last =
          math.min((extent / fit.row).ceil() - 1, end ~/ fit.row + 1);
      for (var r = first; r <= last; r++) {
        final y = offset.dy + fit.plank(r) - top + motion.plank(r);
        final board = Rect.fromLTWH(offset.dx, y, width, ShelfPlank.height);
        context.canvas
          ..drawRRect(
              RRect.fromRectAndRadius(board, round), Paint()..color = edge)
          ..drawRRect(
              RRect.fromRectAndCorners(
                  Rect.fromLTWH(board.left, y, width, ShelfPlank.top),
                  topLeft: round,
                  topRight: round),
              Paint()..color = plank);
      }
    }
    super.paint(context, offset);
  }
}

/// Item [index], drawn where [motion] has it on the way to its place.
class _Glides extends SingleChildRenderObjectWidget {
  final _Motion motion;
  final int index;
  const _Glides(
      {required this.motion, required this.index, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlides(motion, index);

  @override
  void updateRenderObject(BuildContext context, _RenderGlides render) =>
      render.index = index;
}

class _RenderGlides extends RenderProxyBox {
  final _Motion motion;
  int index;
  _RenderGlides(this.motion, this.index);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    motion.controller.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    motion.controller.removeListener(markNeedsPaint);
    super.detach();
  }

  Matrix4? get _transform {
    if (!motion.gliding) return null;
    final m = motion.item(index);
    return Matrix4.translationValues(m.by.dx, m.by.dy, 0)
      ..scaleByDouble(m.scale, m.scale, 1, 1);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_transform case final t?) transform.multiply(t);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final t = _transform;
    if (t == null) return super.paint(context, offset);
    final opacity = motion.item(index).opacity;
    if (opacity < 1) {
      context.pushOpacity(offset, (opacity * 255).round(), super.paint);
    } else {
      context.pushTransform(needsCompositing, offset, t, super.paint);
    }
  }
}

/// How big the covers on the shelves are, as a small menu.
class CoverSizeButton extends ConsumerWidget {
  const CoverSizeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ShopIconButton(
        Icons.photo_size_select_large_rounded,
        'Cover size',
        onPressed: (at) async {
          final now = ref.read(coverSizeProvider);
          final size = await showShopMenu<CoverSize>(context, at, [
            for (final s in CoverSize.values)
              ShopMenuItem(s, s.label, checked: s == now),
          ]);
          if (size != null) ref.read(coverSizeProvider.notifier).set(size);
        },
      );
}
