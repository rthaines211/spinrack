import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/series.dart';
import 'series_menu.dart';

/// Series being dragged off the Mac's shelves, onto a collection in the
/// sidebar.
class SeriesDrag {
  /// Which they are, once they are dropped or drawn: the cover that is dragged,
  /// or all that are selected when it is one of them.
  final List<Series> Function() series;
  const SeriesDrag(this.series);
}

/// Makes a cover one to drag. A mouse moves a little in most clicks, and
/// Flutter's own [Draggable] takes a mouse that moved one point; this waits
/// until it is clear.
class DraggableSeries extends Draggable<SeriesDrag> {
  DraggableSeries(
      {super.key, required SeriesDrag drag, required Widget cover, required super.child, super.onDragStarted})
      : super(
          data: drag,
          maxSimultaneousDrags: 1,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: _Dragged(drag: drag, cover: cover),
        );

  static const slop = 6.0;

  @override
  MultiDragGestureRecognizer createRecognizer(
          GestureMultiDragStartCallback onStart) =>
      _ClearDrag(debugOwner: this)..onStart = onStart;
}

class _ClearDrag extends MultiDragGestureRecognizer {
  _ClearDrag({required super.debugOwner})
      : super(allowedButtonsFilter: (buttons) => buttons == kPrimaryButton);

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) =>
      _ClearDragPointer(event.position, event.kind, gestureSettings);

  @override
  String get debugDescription => 'drag of a cover';
}

class _ClearDragPointer extends MultiDragPointerState {
  _ClearDragPointer(super.initialPosition, super.kind, super.gestureSettings);

  @override
  void checkForResolutionAfterMove() {
    if (pendingDelta!.distance > DraggableSeries.slop) {
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) =>
      starter(initialPosition);
}

/// What follows the pointer: the cover, small, with how many come along.
class _Dragged extends ConsumerWidget {
  final SeriesDrag drag;
  final Widget cover;
  const _Dragged({required this.drag, required this.cover});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final n = drag.series().length;
    return Padding(
      // Beside the pointer, so it doesn't hide the row it points at.
      padding: const EdgeInsets.only(left: 12, top: 10),
      child: Material(
        type: MaterialType.transparency,
        child: Stack(clipBehavior: Clip.none, children: [
          Opacity(
              opacity: 0.9, child: SizedBox(width: 58, height: 89, child: cover)),
          if (n > 1)
            Positioned(
              top: -7,
              right: -7,
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                    color: c.accent, borderRadius: BorderRadius.circular(10)),
                child: Text('$n',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.onAccent)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// A cover of a collection in its own order: what is dropped on its left half
/// goes before it, on its right half after it. A bar shows where.
class OrderTarget extends ConsumerStatefulWidget {
  final String id;
  final Widget child;
  const OrderTarget({super.key, required this.id, required this.child});

  @override
  ConsumerState<OrderTarget> createState() => _OrderTargetState();
}

class _OrderTargetState extends ConsumerState<OrderTarget> {
  /// Which side the pointer is over; null while nothing is dragged here.
  bool? _after;

  bool _isAfter(Offset pointer) {
    final box = context.findRenderObject()! as RenderBox;
    return box.globalToLocal(pointer).dx > box.size.width / 2;
  }

  void _show(bool? after) {
    if (after != _after) setState(() => _after = after);
  }

  @override
  Widget build(BuildContext context) => DragTarget<SeriesDrag>(
        onWillAcceptWithDetails: (d) =>
            !d.data.series().any((s) => s.id == widget.id),
        onMove: (d) {
          if (!d.data.series().any((s) => s.id == widget.id)) {
            _show(_isAfter(d.offset));
          }
        },
        onLeave: (_) => _show(null),
        onAcceptWithDetails: (d) {
          final after = _isAfter(d.offset);
          _show(null);
          moveInCollection(context, d.data.series(), widget.id, after: after);
        },
        builder: (context, _, _) => Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: [
            widget.child,
            if (_after case final after?)
              Positioned(
                // In the middle of the gap between two covers.
                left: after ? null : -13,
                right: after ? -13 : null,
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    key: const ValueKey('order-bar'),
                    width: 4,
                    decoration: BoxDecoration(
                        color: ShopColors.watch(ref, context).accent,
                        borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Until the button is let go, scrolls the shelves [context] is on while the
/// pointer is near their top or bottom.
void scrollAtEdges(BuildContext context) {
  final shelves = Scrollable.of(context);
  const near = 56.0, most = 16.0;
  Offset? at;
  final timer = Timer.periodic(const Duration(milliseconds: 16), (_) {
    final box = shelves.mounted ? shelves.context.findRenderObject() : null;
    if (at == null || box is! RenderBox || !box.hasSize) return;
    final here = box.globalToLocal(at!);
    if (here.dx < 0 || here.dx > box.size.width) return;
    final up = near - here.dy, down = here.dy - (box.size.height - near);
    final step = up > 0 ? -up : (down > 0 ? down : 0.0);
    final p = shelves.position;
    final to = (p.pixels + (step / near).clamp(-1, 1) * most)
        .clamp(p.minScrollExtent, p.maxScrollExtent)
        .toDouble();
    if (to != p.pixels) p.jumpTo(to);
  });
  void follow(PointerEvent e) {
    if (e is PointerMoveEvent) at = e.position;
    if (e is! PointerUpEvent && e is! PointerCancelEvent) return;
    timer.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(follow);
  }

  GestureBinding.instance.pointerRouter.addGlobalRoute(follow);
}
