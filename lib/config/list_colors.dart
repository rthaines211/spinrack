import 'package:flutter/material.dart' show Color;

/// The colors a collection can have, and what they are called. The first is
/// what it gets without a choice, also in SpinRack.
const listColors = [
  ('#FFB74D', 'Orange'),
  ('#E57373', 'Red'),
  ('#F06292', 'Pink'),
  ('#BA68C8', 'Purple'),
  ('#64B5F6', 'Blue'),
  ('#4DB6AC', 'Teal'),
  ('#81C784', 'Green'),
  ('#FFF176', 'Yellow'),
];

/// The first color none of [used] has; the first again once all are taken.
String freeListColor(Iterable<String> used) {
  final taken = {for (final c in used) c.toUpperCase()};
  return [for (final (hex, _) in listColors) if (!taken.contains(hex)) hex]
          .firstOrNull ??
      listColors.first.$1;
}

/// "#FFB74D" as a color; null when it isn't one.
Color? parseListColor(String hex) {
  final digits = hex.replaceFirst('#', '');
  final value = int.tryParse(digits, radix: 16);
  return digits.length == 6 && value != null
      ? Color(0xFF000000 | value)
      : null;
}
