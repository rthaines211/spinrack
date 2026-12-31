import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../models/series.dart';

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
      {super.key, required SeriesDrag drag, required Widget cover, required super.child})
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
