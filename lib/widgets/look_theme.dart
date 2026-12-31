import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../providers/new_look_provider.dart';
import 'look_controls.dart';
import 'look_parts.dart';
import 'look_shelf.dart' show LookSign;

/// Whether look D is on, for a widget or a function with no `ref`. It isn't
/// watched: a change of look changes the theme, which rebuilds its readers.
bool lookOn(BuildContext context) =>
    NewLookNotifier.available &&
    ProviderScope.containerOf(context, listen: false).read(newLookProvider);

/// [base] with Flutter's own controls drawn as look D's: square, in ink, the
/// highlight ([fill]) on what is on. It is what the few dialogs, menus and
/// fields without a look D part of their own show.
ThemeData lookTheme(ThemeData base, Color fill) {
  final s = base.extension<Scheme>()!;
  final on = Scheme.onAccent(fill);
  const square = RoundedRectangleBorder();
  const words = TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700);
  WidgetStateProperty<T> selected<T>(T yes, T no) =>
      WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? yes : no);
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: s.tx,
      onPrimary: s.bg,
      secondary: fill,
      onSecondary: on,
      surface: s.bg,
      onSurface: s.tx,
      onSurfaceVariant: s.t2,
      outline: s.ink,
      error: lookBad(s),
    ),
    snackBarTheme: lookSnackBars(fill),
    dialogTheme: DialogThemeData(
      backgroundColor: s.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: Border.all(color: s.ink, width: 3),
      titleTextStyle: lookDisplayStyle('A', fontSize: 29, color: s.tx),
      contentTextStyle: TextStyle(fontSize: 16.5, height: 1.35, color: s.tx),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: s.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: Border(top: BorderSide(color: s.ink, width: 3)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: on,
        minimumSize: const Size(44, 50),
        textStyle: words,
        shape: square,
        side: BorderSide(color: s.ink, width: 2),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: s.tx,
        minimumSize: const Size(44, 50),
        textStyle: words,
        shape: square,
        side: BorderSide(color: s.ink, width: 2),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: s.tx,
        minimumSize: const Size(44, 44),
        textStyle: words,
        shape: square,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      border: lookBox(s),
      enabledBorder: lookBox(s),
      disabledBorder: lookBox(s, 2, s.t4),
      focusedBorder: lookBox(s, 3),
      errorBorder: lookBox(s, 3, lookBad(s)),
      focusedErrorBorder: lookBox(s, 3, lookBad(s)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      hintStyle: TextStyle(color: s.t2),
      labelStyle: TextStyle(color: s.t2),
      floatingLabelStyle: TextStyle(color: s.tx, fontWeight: FontWeight.w700),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: s.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: Border.all(color: s.ink, width: 2),
      textStyle: TextStyle(fontSize: 16.5, color: s.tx),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: square,
      side: BorderSide(color: s.t2, width: 2),
      fillColor: selected(fill, null),
      checkColor: WidgetStatePropertyAll(on),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: selected(on, s.t2),
      trackColor: selected(fill, s.bg),
      trackOutlineColor: selected(s.ink, s.t2),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(square),
        side: WidgetStatePropertyAll(BorderSide(color: s.ink, width: 2)),
        backgroundColor: selected(fill, s.bg),
        foregroundColor: selected(on, s.tx),
      ),
    ),
    progressIndicatorTheme:
        ProgressIndicatorThemeData(color: s.tx, linearTrackColor: s.hair),
    dividerTheme: DividerThemeData(color: s.hair, space: 1, thickness: 1),
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: s.tx,
        selectionColor: fill.withValues(alpha: .5),
        selectionHandleColor: s.ink),
    splashFactory: NoSplash.splashFactory,
    highlightColor: s.tx.withValues(alpha: .1),
  );
}

/// The frame around a text field.
OutlineInputBorder lookBox(Scheme s, [double width = 2, Color? color]) =>
    OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: color ?? s.ink, width: width));

/// The color of what went wrong, readable on the page.
Color lookBad(Scheme s) =>
    s.dark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E);

/// A bottom sheet as the look on screen draws one: [showLookSheet]'s panel in
/// look D, else a plain one in [color] with [shape].
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder,
        {Color? color,
        ShapeBorder? shape,
        bool isScrollControlled = true,
        bool useRootNavigator = false}) =>
    lookOn(context)
        ? showLookSheet<T>(context, builder, useRootNavigator: useRootNavigator)
        : showModalBottomSheet<T>(
            context: context,
            useRootNavigator: useRootNavigator,
            isScrollControlled: isScrollControlled,
            backgroundColor: color,
            shape: shape,
            builder: builder,
          );

/// A message at the foot of the page. [bad] is something that failed.
SnackBar noteBar(BuildContext context, String text,
    {bool bad = false, VoidCallback? undo}) {
  final look = lookOn(context);
  final themed = isMac && !bad; // lcsTheme's note
  final color = bad ? Colors.white : context.scheme.tx;
  return SnackBar(
    behavior: SnackBarBehavior.floating,
    // One with a button stays until it's closed, unless told not to.
    duration: Duration(seconds: undo == null ? 4 : 10),
    persist: false,
    action: undo == null
        ? null
        : SnackBarAction(label: 'Undo', onPressed: undo),
    backgroundColor: themed
        ? null
        : look
        ? bad
            ? LookSign.red
            : null
        : bad
            ? (isMac ? ShopColors.danger : Colors.red.shade800)
            : context.scheme.s2,
    content: Text(text,
        style: themed || look && !bad
            ? null
            : TextStyle(
                color: color, fontWeight: look ? FontWeight.w600 : null)),
  );
}
