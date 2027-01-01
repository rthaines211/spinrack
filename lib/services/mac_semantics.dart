import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The binding LCS runs with. Flutter doesn't pass a tooltip on to VoiceOver on
/// the Mac, so a button that is only an icon had no name there: here such a
/// button is named by its tooltip.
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
    return Function.apply(_to.updateNode, const [], values);
  }
}
