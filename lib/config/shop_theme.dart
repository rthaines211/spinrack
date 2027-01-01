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
        backgroundColor: _or(fill, c.well),
        foregroundColor: _or(ink, c.t2),
        overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: 0.08)),
        elevation: const WidgetStatePropertyAll(0),
        textStyle: WidgetStatePropertyAll(base.textTheme.labelLarge!.copyWith(
            fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0)),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))),
        side: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.focused)
                ? BorderSide(color: focus, width: 2)
                : border == null || states.contains(WidgetState.disabled)
                    ? BorderSide.none
                    : BorderSide(color: border)),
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
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: style(c.button, c.tx, c.accent, c.buttonBorder)),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      border: _box(c.buttonBorder),
      enabledBorder: _box(c.buttonBorder),
      disabledBorder: _box(c.hair),
      focusedBorder: _box(c.accent, 2),
      errorBorder: _box(shopError(c)),
      focusedErrorBorder: _box(shopError(c), 2),
      errorStyle: TextStyle(color: shopError(c)),
      labelStyle: TextStyle(color: c.t2),
      hintStyle: TextStyle(color: c.t2),
      floatingLabelStyle: TextStyle(color: c.tx, fontWeight: FontWeight.w600),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      side: WidgetStateBorderSide.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? BorderSide.none
              : BorderSide(color: c.buttonBorder, width: 1.5)),
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? c.accent.withValues(
                  alpha: states.contains(WidgetState.disabled) ? 0.5 : 1)
              : c.field),
      checkColor: WidgetStatePropertyAll(c.onAccent),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? c.accent : c.buttonBorder),
    ),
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

OutlineInputBorder _box(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(7),
    borderSide: BorderSide(color: color, width: width));

/// What went wrong, as text and as the outline of the field it's about.
Color shopError(ShopColors c) =>
    c.dark ? const Color(0xFFFF8A80) : const Color(0xFFA62019);

/// LCS's theme over the whole app: [shopTheme], and its short messages as
/// small notes, in the middle of the page they're about. They're ink in both
/// themes, like the closed sign.
ThemeData lcsTheme(ThemeData base, ShopColors c) =>
    shopTheme(base, c, buttons: false).copyWith(
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: 440,
        elevation: 6,
        backgroundColor: c.closedSign,
        contentTextStyle: base.textTheme.bodyMedium!
            .copyWith(fontSize: 13.5, height: 1.3, color: ShopColors.onSign),
        actionTextColor: c.sideAccent,
        closeIconColor: ShopColors.onSign,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: c.dark ? BorderSide(color: c.buttonBorder) : BorderSide.none,
        ),
      ),
    );

/// [color], or [off] while it can't be used, as a `ShopButton`.
WidgetStateProperty<Color> _or(Color color, Color off) =>
    WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? off : color);
