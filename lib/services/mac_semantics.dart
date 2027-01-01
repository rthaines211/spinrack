import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The binding LCS runs with. Flutter doesn't pass a tooltip on to VoiceOver on
/// the Mac, so a button that is only an icon had no name there: here such a
/// button is named by its tooltip.
///
/// And what floats over the page (an [OverlayPortal]: every Slider has one,
/// tooltips too) is told as a child of the overlay it is drawn in. Flutter
/// tells it as a child of what opened it, and the Mac's engine then refuses the
/// whole change ("Failed to update ui::AXTree", flutter/flutter#187198):
/// VoiceOver never heard of the reader's bar. Once Flutter has that fixed,
/// [_drawnIn] can go.
class MacWidgetsBinding extends WidgetsFlutterBinding {
  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      NamedByTooltip(super.createSemanticsUpdateBuilder());
}

class NamedByTooltip implements ui.SemanticsUpdateBuilder {
  final ui.SemanticsUpdateBuilder _to;
  NamedByTooltip(this._to);

  @override
  ui.SemanticsUpdate build() => _to.build();

  @override
  void updateCustomAction(
          {required int id, String? label, String? hint, int overrideId = -1}) =>
      _to.updateCustomAction(
          id: id, label: label, hint: hint, overrideId: overrideId);

  /// `updateNode`, which takes some forty values and gets new ones with Flutter:
  /// all go on as they came.
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName != #updateNode) return super.noSuchMethod(call);
    final values = {...call.namedArguments};
    if (values[#label] == '' &&
        values[#value] == '' &&
        (values[#flags] as ui.SemanticsFlags).isButton) {
      values[#label] = values[#tooltip];
    }
    _drawnIn(values);
    return Function.apply(_to.updateNode, const [], values);
  }

  static void _drawnIn(Map<Symbol, dynamic> values) {
    final inOrder = values[#childrenInTraversalOrder] as Int32List;
    final drawn = values[#childrenInHitTestOrder] as Int32List;
    final here = drawn.toSet();
    final kept = inOrder.where(here.contains).toList();
    final known = kept.toSet();
    values[#childrenInTraversalOrder] = Int32List.fromList(
        [...kept, ...drawn.where((id) => !known.contains(id))]);
    values[#transform] = values[#hitTestTransform];
    values[#traversalParent] = -1;
  }
}
