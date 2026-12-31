import 'package:flutter/material.dart';

import 'shop_colors.dart';

/// Flutter's own controls in LCS's colours, for boxes and forms made of them:
/// anything in the picked accent, darkened or lightened until it reads, where
/// `AppTheme.themeData` has one fixed blue. [buttons] gives them `ShopButton`'s
/// look too: a [FilledButton] is the main one, a [TextButton] a plain one.
ThemeData shopTheme(ThemeData base, ShopColors c, {bool buttons = true}) {
  ButtonStyle style(Color fill, Color ink, Color focus, Color? border) =>
      ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 28)),
        padding:
            const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        backgroundColor: _dimmed(fill),
        foregroundColor: _dimmed(ink),
        overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: 0.08)),
        elevation: const WidgetStatePropertyAll(0),
        textStyle: WidgetStatePropertyAll(base.textTheme.labelLarge!.copyWith(
            fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0)),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))),
        side: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.focused)
                ? BorderSide(color: focus, width: 2)
                : border == null
                    ? BorderSide.none
                    : BorderSide(
                        color: border.withValues(
                            alpha: states.contains(WidgetState.disabled)
                                ? 0.5
                                : 1))),
      );
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
        primary: c.accent, secondary: c.accent, onPrimary: c.onAccent),
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.3),
        selectionHandleColor: c.accent),
    filledButtonTheme: buttons
        ? FilledButtonThemeData(style: style(c.accent, c.onAccent, c.tx, null))
        : null,
    textButtonTheme: buttons
        ? TextButtonThemeData(
            style: style(c.button, c.tx, c.accent, c.buttonBorder))
        : null,
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      titleTextStyle: base.textTheme.titleLarge!.copyWith(
          fontFamily: 'Sora',
          fontSize: 17,
          fontWeight: FontWeight.w600,
          height: 1.25,
          color: c.tx),
      contentTextStyle:
          base.textTheme.bodyMedium!.copyWith(fontSize: 14, color: c.tx),
    ),
  );
}

/// As faint as a dimmed `ShopButton`.
WidgetStateProperty<Color> _dimmed(Color color) =>
    WidgetStateProperty.resolveWith((states) => color.withValues(
        alpha: states.contains(WidgetState.disabled) ? 0.5 : 1));
