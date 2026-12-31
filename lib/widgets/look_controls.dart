import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import 'focus_tap.dart';
import 'look_motion.dart';
import 'look_parts.dart';

/// Look D's controls: icon buttons, chips, segments, rows and the sheet they
/// sit in. The angled parts and the main button are in look_parts.dart.

/// Black on a highlight fill, in both themes.
const lookInk = Color(0xFF111111);

/// The [highlightProvider] color as a [LookButton] takes it, for a button on a
/// page with no cover of its own.
StripeColors highlightStripe(WidgetRef ref) {
  final fill = ref.watch(highlightProvider);
  return StripeColors(fill, Scheme.onAccent(fill));
}

/// Over a control while a finger is on it.
Color lookPressed(BuildContext context) =>
    context.scheme.tx.withValues(alpha: .12);

/// Short messages at the foot of the page: the highlight color in a black
/// frame, square.
SnackBarThemeData lookSnackBars(Color fill) {
  final on = Scheme.onAccent(fill);
  return SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    backgroundColor: fill,
    actionTextColor: on,
    closeIconColor: on,
    elevation: 0,
    shape: const RoundedRectangleBorder(
        side: BorderSide(color: lookInk, width: 2)),
    contentTextStyle: TextStyle(
        fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: on),
  );
}

/// A 44 point icon button. [disc] puts it on black, for use over a cover;
/// [active] on the highlight color.
class LookIconButton extends ConsumerWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool disc, active;
  final double size;

  const LookIconButton(this.icon,
      {super.key,
      required this.label,
      required this.onTap,
      this.disc = false,
      this.active = false,
      this.size = 25});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = active
        ? ref.watch(highlightProvider)
        : disc
            ? const Color(0xA6000000)
            : null;
    final color = active
        ? Scheme.onAccent(fill!)
        : disc
            ? Colors.white
            : context.scheme.tx;
    final tap = onTap;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        enabled: tap != null,
        label: label,
        onTap: tap,
        excludeSemantics: true,
        child: FocusTap(
          onTap: () {
            if (tap == null) return;
            HapticFeedback.selectionClick();
            tap();
          },
          ring: disc ? Colors.white : context.scheme.tx,
          radius: 0,
          pressedColor: lookPressed(context),
          child: SizedBox.square(
            dimension: 44,
            child: ColoredBox(
              color: fill ?? Colors.transparent,
              child: Icon(icon, size: size, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// A choice in a row of them: plain words, or framed in the highlight color
/// when it is on.
class LookChip extends ConsumerWidget {
  final String label;

  /// What VoiceOver says, when [label] alone isn't enough.
  final String? semanticLabel;
  final IconData? icon;
  final bool on;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const LookChip(this.label,
      {super.key,
      this.icon,
      this.semanticLabel,
      required this.on,
      required this.onTap,
      this.onLongPress});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    final color = on ? Scheme.onAccent(fill) : context.scheme.tx;
    return Semantics(
      container: true,
      button: true,
      selected: on,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: FocusTap(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          ring: context.scheme.tx,
          radius: 0,
          pressedColor: lookPressed(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              widthFactor: 1,
              child: AnimatedContainer(
                duration: lookTime(context, lookQuick),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: on ? fill : null,
                  border: Border.all(
                      color: on ? context.scheme.ink : Colors.transparent,
                      width: 2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 16, color: color),
                      const SizedBox(width: 6),
                    ],
                    Text(label,
                        style: TextStyle(
                            fontSize: 15.5,
                            height: 1.2,
                            fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                            color: color)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of a few choices, side by side in an ink frame.
class LookSegments<T> extends ConsumerWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  const LookSegments(
      {super.key,
      required this.options,
      required this.value,
      required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    final s = context.scheme;
    return Container(
      decoration: BoxDecoration(border: Border.all(color: s.ink, width: 2)),
      child: IntrinsicHeight(
        child: Stack(children: [
          // The one that is on slides from choice to choice.
          if (options.length > 1)
            Positioned.fill(
              child: AnimatedAlign(
                duration: lookTime(context, lookMove),
                curve: lookCurve,
                alignment: Alignment(
                    -1 +
                        2 *
                            options.indexWhere((o) => o.$1 == value) /
                            (options.length - 1),
                    0),
                child: FractionallySizedBox(
                    widthFactor: 1 / options.length,
                    heightFactor: 1,
                    child: ColoredBox(color: fill)),
              ),
            ),
          Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, (v, label)) in options.indexed)
              Expanded(
                child: Semantics(
                  container: true,
                  button: true,
                  selected: v == value,
                  label: label,
                  excludeSemantics: true,
                  onTap: () => onChanged(v),
                  child: FocusTap(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onChanged(v);
                    },
                    ring: s.tx,
                    radius: 0,
                    pressedColor: lookPressed(context),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 42),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: v == value && options.length == 1 ? fill : null,
                        border: i == 0
                            ? null
                            : Border(left: BorderSide(color: s.ink, width: 2)),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: v == value
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: v == value
                                    ? Scheme.onAccent(fill)
                                    : s.tx)),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        ]),
      ),
    );
  }
}

/// A second action beside or under the main one: an ink frame, plain words.
class LookPlainButton extends StatelessWidget {
  final String label;
  final IconData? icon;

  /// Null while it can't be used.
  final VoidCallback? onTap;

  /// A word in a tag after the label ("Pro").
  final String? tag;

  const LookPlainButton(this.label,
      {super.key, this.icon, this.tag, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        enabled: onTap != null,
        label: [label, ?tag].join(', '),
        excludeSemantics: true,
        onTap: onTap,
        child: FocusTap(
          onTap: () {
            if (onTap == null) return;
            HapticFeedback.selectionClick();
            onTap!();
          },
          ring: context.scheme.tx,
          radius: 0,
          pressedColor: lookPressed(context),
          child: Opacity(
            opacity: onTap == null ? .45 : 1,
            child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
                color: context.scheme.bg,
                border: Border.all(color: context.scheme.ink, width: 2)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: context.scheme.tx),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 16.5,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: context.scheme.tx)),
                ),
                if (tag case final tag?) ...[
                  const SizedBox(width: 10),
                  LookTag(tag),
                ],
              ],
            ),
          ),
          ),
        ),
      );
}

/// A framed choice with a line about it; [main] is the likely one.
class LookChoice extends ConsumerWidget {
  final String title, line;
  final bool main;
  final VoidCallback? onTap;
  final IconData icon;

  const LookChoice(this.title,
      {super.key,
      required this.line,
      this.main = false,
      this.icon = Icons.arrow_downward_rounded,
      required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final off = onTap == null;
    final fill = main && !off ? ref.watch(highlightProvider) : null;
    final color = fill == null ? s.tx : Scheme.onAccent(fill);
    return Semantics(
      container: true,
      button: true,
      enabled: !off,
      label: '$title, $line',
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: off ? .5 : 1,
        child: FocusTap(
          onTap: onTap ?? () {},
          ring: s.tx,
          radius: 0,
          pressedColor: lookPressed(context),
          child: Container(
            constraints: const BoxConstraints(minHeight: 66),
            padding: const EdgeInsets.fromLTRB(15, 9, 12, 9),
            decoration: BoxDecoration(
                color: fill, border: Border.all(color: s.ink, width: 2)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 17,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                              color: color)),
                      Text(line,
                          style: TextStyle(
                              fontSize: 14.5, height: 1.35, color: color)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(icon, size: 23, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A square tick box, on or off.
class LookTick extends ConsumerWidget {
  final bool on;
  final double size;
  const LookTick(this.on, {super.key, this.size = 24});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    return AnimatedContainer(
      duration: lookTime(context, lookQuick),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: on ? fill : context.scheme.bg,
        border: Border.all(
            color: on ? context.scheme.ink : context.scheme.t2, width: 2),
      ),
      child: LookPop(
        child: on
            ? Icon(Icons.check_rounded,
                key: const ValueKey(true),
                size: size - 7,
                color: Scheme.onAccent(fill))
            : const SizedBox.shrink(key: ValueKey(false)),
      ),
    );
  }
}

/// One line of a list or sheet, a hairline under it.
class LookRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? leading, trailing;
  final bool bold, selected;
  final Color? color;
  final VoidCallback? onTap;

  const LookRow(this.title,
      {super.key,
      this.subtitle,
      this.icon,
      this.leading,
      this.trailing,
      this.bold = true,
      this.selected = false,
      this.color,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final row = Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: s.hair))),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 14)],
          if (icon != null) ...[
            Icon(icon, size: 24, color: color ?? s.tx),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 16.5,
                        height: 1.25,
                        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
                        color: color ?? s.tx)),
                if (subtitle != null)
                  Text(subtitle!,
                      style:
                          TextStyle(fontSize: 14, height: 1.3, color: s.t2)),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
    final tap = onTap;
    if (tap == null) return row;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: FocusTap(
          onTap: () {
            HapticFeedback.selectionClick();
            tap();
          },
          ring: s.tx,
          radius: 0,
          pressedColor: lookPressed(context),
          child: row),
    );
  }
}

/// Shows [builder]'s [LookSheet]: from the bottom with an angled top on a
/// phone, as a framed panel in the middle of an iPad.
Future<T?> showLookSheet<T>(BuildContext context, WidgetBuilder builder,
    {bool useRootNavigator = false}) {
  if (LayoutBreakpoint.isTablet(context)) {
    return showDialog<T>(
      context: context,
      barrierColor: const Color(0x80000000),
      builder: (context) => LookEnter(
          from: const Offset(0, 26),
          child: Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: 480,
                maxHeight: MediaQuery.sizeOf(context).height * .84),
            child: Material(
              color: context.scheme.bg,
              shape: Border.all(color: context.scheme.ink, width: 3),
              child: Builder(builder: builder),
            ),
          ),
        ),
      )),
    );
  }
  return Navigator.of(context, rootNavigator: useRootNavigator)
      .push(lookSheetRoute<T>(context, builder,
          useRootNavigator: useRootNavigator));
}

/// A phone's look D sheet as a route, for an owner that may have to close it.
ModalBottomSheetRoute<T> lookSheetRoute<T>(
    BuildContext context, WidgetBuilder builder,
    {bool useRootNavigator = false}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return ModalBottomSheetRoute<T>(
    capturedThemes:
        InheritedTheme.capture(from: context, to: navigator.context),
    barrierLabel: MaterialLocalizations.of(context).scrimLabel,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    // The panel draws its own edge.
    shape: const RoundedRectangleBorder(),
    modalBarrierColor: const Color(0x80000000),
    sheetAnimationStyle: lookStill(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 260),
            reverseDuration: Duration(milliseconds: 180)),
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .88),
        child: CutPanel.below(
          cut: 30,
          band: 0,
          line: 2,
          color: context.scheme.ink,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Builder(builder: builder)),
          ),
        ),
      ),
    ),
  );
}

/// What a sheet holds: its title and Close, [child] (scrolling when it has to,
/// unless [scrolls] says it does that itself) and a [footer] that stays put.
class LookSheet extends StatelessWidget {
  final String title;

  /// The end of a comic's name that is never cut ("#80"), see [fitLookTitle].
  final String issue;
  final String? subtitle;
  final Widget child;
  final Widget? footer;
  final bool scrolls;

  const LookSheet(
      {super.key,
      required this.title,
      this.issue = '',
      this.subtitle,
      required this.child,
      this.footer,
      this.scrolls = false});

  Widget _comicName() => LayoutBuilder(builder: (context, box) {
        final fit = fitLookTitle(title,
            issue: issue,
            maxWidth: box.maxWidth - 1,
            size: 31,
            minSize: 23,
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context));
        return Semantics(
            container: true,
            header: true,
            label: title,
            excludeSemantics: true,
            child: LookHeading(fit.text, fontSize: fit.size, maxLines: 2));
      });

  @override
  Widget build(BuildContext context) {
    final bottom = LayoutBreakpoint.isTablet(context)
        ? 20.0
        : MediaQuery.paddingOf(context).bottom + 14;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 10, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.5,
                          child: issue.isEmpty
                              ? LookHeading(title, fontSize: 31, maxLines: 2)
                              : _comicName(),
                        ),
                        if (subtitle != null)
                          Text(subtitle!,
                              style: TextStyle(
                                  fontSize: 15,
                                  height: 1.3,
                                  color: context.scheme.t2)),
                      ],
                    ),
                  ),
                ),
                LookIconButton(Icons.close_rounded,
                    label: 'Close', onTap: () => Navigator.pop(context)),
              ],
            ),
          ),
          Flexible(
            child: scrolls
                ? child
                : SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                        20, 4, 20, footer == null ? bottom : 12),
                    child: child,
                  ),
          ),
          if (footer != null)
            Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, bottom),
                child: footer),
        ],
      ),
    );
  }
}

/// Asks before something that can't be undone: [body], then [action] and
/// [cancel]. True only for [action].
Future<bool> confirmLook(BuildContext context,
        {required String title,
        required String body,
        required String action,
        String cancel = 'Cancel'}) async =>
    await showLookSheet<bool>(
      context,
      (sheet) => LookSheet(
        title: title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(body,
                style: TextStyle(
                    fontSize: 16.5, height: 1.35, color: sheet.scheme.tx)),
            const SizedBox(height: 18),
            LookPlainButton(action, onTap: () => Navigator.pop(sheet, true)),
            const SizedBox(height: 10),
            LookPlainButton(cancel, onTap: () => Navigator.pop(sheet)),
          ],
        ),
      ),
    ) ??
    false;

/// Asks for a name. Null when it is closed, or left empty unless [canBeEmpty].
Future<String?> askLookName(BuildContext context,
        {required String title,
        required String action,
        String hint = 'Name',
        String value = '',
        bool canBeEmpty = false}) =>
    showLookSheet<String>(
        context,
        (_) => _NameSheet(
            title: title,
            action: action,
            hint: hint,
            value: value,
            canBeEmpty: canBeEmpty));

class _NameSheet extends StatefulWidget {
  final String title, action, hint, value;
  final bool canBeEmpty;
  const _NameSheet(
      {required this.title,
      required this.action,
      required this.hint,
      required this.value,
      required this.canBeEmpty});

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.value)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.value.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isNotEmpty || widget.canBeEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => LookSheet(
        title: widget.title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LookNameBox(
                controller: _name, hint: widget.hint, onSubmitted: _done),
            const SizedBox(height: 12),
            LookPlainButton(widget.action, onTap: _done),
          ],
        ),
      );
}

/// A framed box to type a name in.
class LookNameBox extends StatelessWidget {
  final TextEditingController controller;
  final String hint;

  /// Stays after what is typed, like a file's ending.
  final String suffix;

  /// What is wrong with the name, under it.
  final String? error;
  final ValueChanged<String>? onChanged;
  final VoidCallback onSubmitted;

  /// Takes the keyboard as it opens.
  final bool autofocus;
  const LookNameBox(
      {super.key,
      required this.controller,
      required this.hint,
      this.suffix = '',
      this.error,
      this.onChanged,
      this.autofocus = true,
      required this.onSubmitted});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final bad = s.dark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E);
    OutlineInputBorder box(Color color, double width) => OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: color, width: width));
    return TextField(
      controller: controller,
      autofocus: autofocus,
      textCapitalization: TextCapitalization.sentences,
      cursorColor: s.tx,
      style: TextStyle(fontSize: 17, color: s.tx),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 17, color: s.t2),
        suffixText: suffix.isEmpty ? null : suffix,
        suffixStyle: TextStyle(fontSize: 17, color: s.t2),
        errorText: error,
        errorStyle: TextStyle(
            fontSize: 15, fontWeight: FontWeight.w600, color: bad),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        enabledBorder: box(s.ink, 2),
        focusedBorder: box(s.ink, 2),
        errorBorder: box(bad, 3),
        focusedErrorBorder: box(bad, 3),
      ),
      onChanged: onChanged,
      onSubmitted: (_) => onSubmitted(),
    );
  }
}

/// A word to tap, in a header or at the end of a row.
class LookWord extends StatelessWidget {
  final String label;

  /// What VoiceOver says, when [label] alone isn't enough.
  final String? semanticLabel;
  final VoidCallback onTap;
  const LookWord(this.label,
      {super.key, this.semanticLabel, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: semanticLabel ?? label,
        excludeSemantics: true,
        onTap: onTap,
        child: FocusTap(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          ring: context.scheme.tx,
          radius: 0,
          pressedColor: lookPressed(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(label,
                    textScaler: MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.6),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: context.scheme.tx)),
              ),
            ),
          ),
        ),
      );
}

/// A setting that is on or off: the whole line taps.
class LookSwitchRow extends ConsumerWidget {
  final String title;
  final String? subtitle;
  final bool value;

  /// Before the switch.
  final Widget? tag;

  /// Null locks the switch.
  final ValueChanged<bool>? onChanged;
  const LookSwitchRow(this.title,
      {super.key,
      this.subtitle,
      this.tag,
      required this.value,
      required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider), s = context.scheme;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final change = onChanged;
    return MergeSemantics(
      child: Semantics(
        toggled: value,
        enabled: change != null,
        child: Opacity(
          opacity: change == null ? .5 : 1,
          child: LookRow(
          title,
          subtitle: subtitle,
          onTap: change == null ? null : () => change(!value),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (tag != null) ...[tag!, const SizedBox(width: 10)],
          Container(
            width: 52,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: value ? fill : null,
                border:
                    Border.all(color: value ? s.ink : s.t2, width: 2)),
            child: AnimatedAlign(
              duration:
                  still ? Duration.zero : const Duration(milliseconds: 140),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: SizedBox.square(
                dimension: 20,
                child: ColoredBox(color: value ? Scheme.onAccent(fill) : s.t2),
              ),
            ),
          ),
          ]),
          ),
        ),
      ),
    );
  }
}

/// One of many: what is picked in an ink frame, and a menu of the rest.
class LookPick<T> extends StatelessWidget {
  /// What it picks, for VoiceOver.
  final String label;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  const LookPick(
      {super.key,
      required this.label,
      required this.options,
      required this.value,
      required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final now = options.where((o) => o.$1 == value).firstOrNull?.$2 ?? '';
    return Semantics(
      container: true,
      button: true,
      label: '$label, $now',
      excludeSemantics: true,
      child: PopupMenuButton<(T, String)>(
        tooltip: '',
        padding: EdgeInsets.zero,
        position: PopupMenuPosition.under,
        color: s.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: Border.all(color: s.ink, width: 2),
        popUpAnimationStyle:
            lookStill(context) ? AnimationStyle.noAnimation : null,
        onSelected: (o) => onChanged(o.$1),
        itemBuilder: (_) => [
          for (final o in options)
            PopupMenuItem(
              value: o,
              child: Text(o.$2,
                  style: TextStyle(
                      fontSize: 16.5,
                      fontWeight:
                          o.$1 == value ? FontWeight.w700 : FontWeight.w400,
                      color: s.tx)),
            ),
        ],
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.fromLTRB(11, 6, 6, 6),
          decoration: BoxDecoration(border: Border.all(color: s.ink, width: 2)),
          child: Row(children: [
            Expanded(
              child: Text(now,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, color: s.tx)),
            ),
            Icon(Icons.expand_more_rounded, size: 21, color: s.tx),
          ]),
        ),
      ),
    );
  }
}

/// A setting's name over what it can be, a hairline under both.
class LookSetting extends StatelessWidget {
  final String title;
  final Widget child;

  /// After the title ("Pro").
  final Widget? tag;
  const LookSetting(this.title, {super.key, this.tag, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.only(top: 11, bottom: 13),
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: context.scheme.hair))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            lookTagged(
                tag,
                Text(title,
                    style: TextStyle(
                        fontSize: 16.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: context.scheme.tx))),
            const SizedBox(height: 7),
            child,
          ],
        ),
      );
}

/// [text], with [tag] after it when there is one.
Widget lookTagged(Widget? tag, Widget text) => tag == null
    ? text
    : Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [text, tag]);

/// A line under a heading, as ink.
class LookRule extends StatelessWidget {
  const LookRule({super.key});

  @override
  Widget build(BuildContext context) =>
      Container(height: 2, color: context.scheme.ink);
}

/// An empty or failed page: a heading, a line, and what to do about it.
class LookMessage extends StatelessWidget {
  final String title, line;
  final List<Widget> actions;
  const LookMessage(
      {super.key,
      required this.title,
      required this.line,
      this.actions = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.5, child: LookHeading(title)),
                const SizedBox(height: 6),
                Text(line,
                    style: TextStyle(
                        fontSize: 16.5, height: 1.35, color: context.scheme.t2)),
                for (final a in actions) ...[const SizedBox(height: 16), a],
              ],
            ),
          ),
        ),
      );
}

/// A slider's square handle.
class LookSliderThumb extends SliderComponentShape {
  const LookSliderThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(24, 28);

  @override
  void paint(PaintingContext context, Offset center,
          {required Animation<double> activationAnimation,
          required Animation<double> enableAnimation,
          required bool isDiscrete,
          required TextPainter labelPainter,
          required RenderBox parentBox,
          required SliderThemeData sliderTheme,
          required TextDirection textDirection,
          required double value,
          required double textScaleFactor,
          required Size sizeWithOverflow}) =>
      context.canvas.drawRect(
          Rect.fromCenter(center: center, width: 20, height: 28),
          Paint()..color = sliderTheme.thumbColor ?? lookInk);
}
