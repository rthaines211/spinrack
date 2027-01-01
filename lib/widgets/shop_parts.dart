import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_sizes.dart';
import '../providers/providers.dart';
import '../services/mirror/cover_syncer.dart';

/// [size] for what holds a line of words, as much larger as Settings' Text Size
/// makes those.
double grown(BuildContext context, double size) =>
    MediaQuery.textScalerOf(context).scale(size);

/// A heading in the wordmark's face, on the Mac's pages and cards.
class ShopHeading extends ConsumerWidget {
  final String text;
  final double size;
  const ShopHeading(this.text, {super.key, this.size = 17});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
        header: true,
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Sora',
            fontSize: size,
            fontWeight: FontWeight.w600,
            height: 1.15,
            color: ShopColors.watch(ref, context).tx,
          ),
        ),
      );
}

/// A paper card on the page.
class ShopCard extends ConsumerWidget {
  final Widget child;
  final EdgeInsets padding;
  const ShopCard(
      {super.key, required this.child, this.padding = const EdgeInsets.all(18)});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    // Material, so buttons inside show their hover above it.
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.hair),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A small Mac-sized button; [primary] fills it with the accent. A null
/// [onPressed] dims it.
class ShopButton extends ConsumerWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final double height;
  const ShopButton(this.label,
      {super.key, required this.onPressed, this.primary = false, this.height = 28});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    if (onPressed == null) {
      // Flat, without color or outline, and its word still reads.
      return ShopBareButton(
        label: label,
        onPressed: null,
        height: height,
        fill: c.well,
        ink: c.t2,
        focus: c.accent,
        fades: false,
      );
    }
    return ShopBareButton(
      label: label,
      onPressed: onPressed,
      height: height,
      fill: primary ? c.accent : c.button,
      ink: primary ? c.onAccent : c.tx,
      border: primary ? null : c.buttonBorder,
      focus: primary ? c.tx : c.accent,
    );
  }
}

/// [ShopButton]'s shape in given colours, for one on a sign.
class ShopBareButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final double height, borderWidth;
  final Color fill, ink, focus;
  final Color? border;

  /// Half as strong while it can't be used.
  final bool fades;
  const ShopBareButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.fill,
    required this.ink,
    required this.focus,
    this.border,
    this.height = 28,
    this.borderWidth = 1,
    this.fades = true,
  });

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onPressed == null && fades ? 0.5 : 1,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(0, grown(context, height))),
            maximumSize: WidgetStatePropertyAll(
                Size(double.infinity, grown(context, height))),
            padding:
                const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: WidgetStatePropertyAll(fill),
            foregroundColor: WidgetStatePropertyAll(ink),
            overlayColor: WidgetStatePropertyAll(ink.withValues(alpha: 0.08)),
            textStyle: WidgetStatePropertyAll(Theme.of(context)
                .textTheme
                .labelLarge!
                .copyWith(
                    fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0)),
            shape: WidgetStatePropertyAll(RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(height >= 30 ? 8 : 7))),
            side: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.focused)
                    ? BorderSide(color: focus, width: 2)
                    : border == null
                        ? BorderSide.none
                        : BorderSide(color: border!, width: borderWidth)),
          ),
          child: Text(label, maxLines: 1, softWrap: false),
        ),
      );
}

/// Words that go somewhere, in the accent, underlined under the pointer.
class ShopLink extends ConsumerStatefulWidget {
  final String label;
  final VoidCallback onTap;

  /// What it does, for the pointer and VoiceOver, where [label] doesn't say.
  final String? tooltip;
  const ShopLink(this.label, {super.key, required this.onTap, this.tooltip});

  @override
  ConsumerState<ShopLink> createState() => _ShopLinkState();
}

class _ShopLinkState extends ConsumerState<ShopLink> {
  bool _lit = false;

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final link = Semantics(
      link: true,
      label: widget.label,
      hint: widget.tooltip,
      excludeSemantics: true,
      onTap: widget.onTap,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (on) => setState(() => _lit = on),
        borderRadius: BorderRadius.circular(4),
        hoverColor: Colors.transparent,
        focusColor: c.accent.withValues(alpha: 0.25),
        child: Text(widget.label,
            style: TextStyle(
                fontSize: 13,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: c.accent,
                decoration: _lit ? TextDecoration.underline : null,
                decorationColor: c.accent)),
      ),
    );
    final tooltip = widget.tooltip;
    return tooltip == null
        ? link
        : Tooltip(
            message: tooltip,
            waitDuration: const Duration(milliseconds: 700),
            excludeFromSemantics: true,
            child: link);
  }
}

/// A small button with only a picture, named [name] for the mouse and VoiceOver.
/// [onPressed] gets where a menu under it goes.
class ShopIconButton extends ConsumerWidget {
  final IconData icon;
  final String name;
  final void Function(Offset under)? onPressed;
  const ShopIconButton(this.icon, this.name, {super.key, this.onPressed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final press = onPressed;
    return IconButton(
      tooltip: name,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      icon: Icon(icon,
          size: 17, color: press == null ? c.t2.withValues(alpha: 0.4) : c.t2),
      onPressed: press == null
          ? null
          : () {
              final box = context.findRenderObject()! as RenderBox;
              press(box.localToGlobal(
                  box.size.bottomLeft(const Offset(0, 4))));
            },
    );
  }
}

/// A text field on a card or the page. [icon] sits inside it on the left.
class ShopField extends ConsumerWidget {
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final bool enabled, autofocus;
  final ValueChanged<String>? onChanged, onSubmitted;
  final int maxLines;
  final List<TextInputFormatter>? formatters;
  final FocusNode? focusNode;

  /// What it is for, for VoiceOver, when nothing beside it is read with it.
  final String? semanticLabel;
  const ShopField({
    super.key,
    this.focusNode,
    this.semanticLabel,
    required this.controller,
    required this.hint,
    this.icon,
    this.enabled = true,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.formatters,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(7),
          borderSide: BorderSide(color: color, width: width),
        );
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      enabled: enabled,
      autofocus: autofocus,
      autocorrect: false,
      maxLines: maxLines,
      inputFormatters: formatters,
      style: TextStyle(fontSize: 13, color: c.tx),
      textAlignVertical: TextAlignVertical.center,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: c.field,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 13, color: c.t2),
        contentPadding:
            EdgeInsets.symmetric(vertical: 6, horizontal: icon == null ? 10 : 0),
        prefixIcon: icon == null ? null : Icon(icon, size: 16, color: c.t2),
        prefixIconConstraints: const BoxConstraints(minWidth: 30),
        enabledBorder: border(c.buttonBorder),
        disabledBorder: border(c.hair),
        focusedBorder: border(c.accent, 2),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
    return semanticLabel == null
        ? field
        : Semantics(label: semanticLabel, child: field);
  }
}

/// Something picked, and an x that drops it.
class ShopChip extends ConsumerWidget {
  final String label, semanticLabel;
  final VoidCallback onRemove;
  const ShopChip(
      {super.key,
      required this.label,
      required this.semanticLabel,
      required this.onRemove});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onRemove,
      child: Material(
        color: c.button,
        shape: StadiumBorder(side: BorderSide(color: c.buttonBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          focusColor: c.accent.withValues(alpha: 0.25),
          onTap: onRemove,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 4, 7, 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: c.tx)),
              ),
              const SizedBox(width: 5),
              Icon(Icons.close_rounded, size: 14, color: c.t2),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One line of a [ShopPopup] or [showShopMenu].
class ShopMenuItem<T> {
  final T value;
  final String label;

  /// A rule above it.
  final bool divided;

  /// Ticked or not, in a [showShopMenu] whose lines can be; null in others.
  final bool? checked;

  /// It leads to a menu of its own.
  final bool submenu;
  const ShopMenuItem(this.value, this.label,
      {this.divided = false, this.checked, this.submenu = false});
}

/// A pop-up button: shows [label] and lists [items], [checked] ones ticked.
class ShopPopup<T> extends ConsumerWidget {
  final String label;

  /// What it sets, for VoiceOver ("Sort by").
  final String semanticLabel;
  final List<ShopMenuItem<T>> items;
  final Set<T> checked;
  final ValueChanged<T> onSelected;

  /// As wide as its place, with the arrows at the end, not only its [label].
  final bool wide;
  const ShopPopup({
    super.key,
    this.wide = false,
    required this.label,
    required this.semanticLabel,
    required this.items,
    required this.checked,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.button),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 5)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: c.buttonBorder))),
      ),
      menuChildren: [
        for (final i in items) ...[
          if (i.divided) Divider(height: 9, thickness: 1, color: c.hair),
          MenuItemButton(
            onPressed: () => onSelected(i.value),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(150, 26)),
              padding: const WidgetStatePropertyAll(
                  EdgeInsets.only(left: 8, right: 16)),
              foregroundColor: WidgetStatePropertyAll(c.tx),
              textStyle: WidgetStatePropertyAll(Theme.of(context)
                  .textTheme
                  .labelLarge!
                  .copyWith(
                      fontSize: 13, fontWeight: FontWeight.w400, letterSpacing: 0)),
            ),
            leadingIcon: SizedBox(
              width: 16,
              child: checked.contains(i.value)
                  ? Icon(Icons.check_rounded, size: 15, color: c.tx)
                  : null,
            ),
            child: Semantics(
                selected: checked.contains(i.value), child: Text(i.label)),
          ),
        ],
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        label: semanticLabel,
        value: label,
        excludeSemantics: true,
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
        child: Material(
          color: c.button,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(7),
            side: BorderSide(color: c.buttonBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            focusColor: c.accent.withValues(alpha: 0.25),
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
            child: SizedBox(
              height: grown(context, 28),
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 7),
                child: Row(
                    mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
                    children: [
                  if (wide)
                    Expanded(
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: c.tx)),
                    )
                  else
                    Text(label, style: TextStyle(fontSize: 13, color: c.tx)),
                  const SizedBox(width: 8),
                  Icon(Icons.unfold_more_rounded, size: 15, color: c.t2),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A right-click menu at [at] (global); null when dismissed.
Future<T?> showShopMenu<T>(
    BuildContext context, Offset at, List<ShopMenuItem<T>> items) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  return showMenu<T>(
    context: context,
    position:
        RelativeRect.fromRect(at & Size.zero, Offset.zero & overlay.size),
    items: [
      for (final (n, i) in items.indexed) ...[
        if (i.divided && n > 0) const PopupMenuDivider(height: 9),
        PopupMenuItem(
          value: i.value,
          height: grown(context, 30),
          child: Semantics(
            label: [
              i.label,
              if (i.checked ?? false) 'ticked',
              if (i.submenu) 'more choices',
            ].join(', '),
            excludeSemantics: true,
            child: Row(children: [
              if (i.checked case final on?)
                SizedBox(
                    width: 22,
                    child: on ? const Icon(Icons.check_rounded, size: 15) : null),
              Expanded(
                child: Text(i.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13)),
              ),
              if (i.submenu) const Icon(Icons.chevron_right_rounded, size: 17),
            ]),
          ),
        ),
      ],
    ],
  );
}

/// Whether a press asks for a menu: a right-click, or a click with Control held,
/// which Flutter's Mac window sends as a plain click.
bool isMenuClick(PointerDownEvent e) =>
    e.buttons == kSecondaryButton ||
    (e.buttons == kPrimaryButton &&
        HardwareKeyboard.instance.isControlPressed);

/// The keys that open the menu of what has focus: ⌃Return is macOS's own, the
/// others are on keyboards made for a PC.
const menuKeys = [
  SingleActivator(LogicalKeyboardKey.enter, control: true),
  SingleActivator(LogicalKeyboardKey.numpadEnter, control: true),
  SingleActivator(LogicalKeyboardKey.f10, shift: true),
  SingleActivator(LogicalKeyboardKey.contextMenu),
];

/// Every way to ask for the menu of [child]: a right-click, Control-click, the
/// [menuKeys] while it has focus, and for VoiceOver a button of its own, "Menu
/// for [name]". That is a button, not a custom action or a long press, because
/// Flutter's Mac window tells VoiceOver of nothing but buttons to press.
class ShopMenuTarget extends StatelessWidget {
  final String name;

  /// Opens the menu at a place on the screen; null: there is none.
  final void Function(Offset at)? onMenu;
  final Widget child;
  const ShopMenuTarget(
      {super.key, required this.name, required this.onMenu, required this.child});

  @override
  Widget build(BuildContext context) {
    final onMenu = this.onMenu;
    if (onMenu == null) return child;
    void open() {
      final box = context.findRenderObject()! as RenderBox;
      onMenu(box.localToGlobal(
          Offset(math.min(24, box.size.width / 2), box.size.height / 2)));
    }

    return CallbackShortcuts(
      bindings: {for (final k in menuKeys) k: open},
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          _MenuClick: GestureRecognizerFactoryWithHandlers<_MenuClick>(
              _MenuClick.new, (r) => r.onMenu = onMenu),
        },
        child: Stack(fit: StackFit.passthrough, children: [
          child,
          Positioned(
            right: 0,
            bottom: 0,
            width: 24,
            height: 24,
            child: Semantics(
              container: true,
              button: true,
              label: 'Menu for $name',
              onTap: open,
            ),
          ),
        ]),
      ),
    );
  }
}

/// Takes an [isMenuClick] at once, as Mac menus open on the press, and before
/// anything inside gets it as a click.
class _MenuClick extends EagerGestureRecognizer {
  void Function(Offset at)? onMenu;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      isMenuClick(event) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    onMenu?.call(event.position);
  }
}

/// How many covers about [target] wide fit side by side in [width], and the
/// width that makes them fill it.
({int count, double cover}) shelfFit(double width,
    {double target = 118, double gap = 22}) {
  final count = ((width + gap) / (target + gap)).floor().clamp(1, 1000);
  final fill = (width - (count - 1) * gap) / count;
  return (count: count, cover: fill > target * 1.35 ? target : fill);
}

/// Height of a cover slot: a US comic's 0.65 proportion.
double shelfCoverHeight(double width) => width / 0.65;

/// The wooden shelf covers stand on; `ShelfGrid` draws it. Labels hang from its
/// edge, [top] of its [height] being the board.
abstract final class ShelfPlank {
  static const height = 12.0, top = 9.0;
}

/// How far a shelf reaches past its first and last cover.
const shelfInset = 18.0;

/// A comic on a `ShelfGrid`, which gives it its size: its cover, and a label with [title] and [line] on the
/// shelf's edge ([title] null: no label). Click or Return opens it;
/// [ShopMenuTarget] has the ways to its menu.
class ShelfItem extends ConsumerStatefulWidget {
  final Widget cover;
  final String? title, line;

  /// Before [line]; [semanticLabel] has to say them.
  final int stars;
  final String semanticLabel;
  final VoidCallback onOpen;
  final void Function(Offset at)? onMenu;
  final FocusNode? focusNode;

  /// Picked out, together with others.
  final bool selected;

  /// A ⌘-click, or a ⇧-click: then up to here ([range]). Null: both open it.
  final void Function({required bool range})? onSelect;

  /// Space: a look at it without opening it. Null: Space opens it too.
  final VoidCallback? onPreview;

  /// Shown instead of the cover and its label, as a row of a list.
  final Widget? row;
  const ShelfItem({
    super.key,
    this.focusNode,
    this.selected = false,
    this.onSelect,
    this.onPreview,
    this.row,
    required this.cover,
    required this.semanticLabel,
    required this.onOpen,
    this.title,
    this.line,
    this.stars = 0,
    this.onMenu,
  });

  static const labelGap = 7.0;
  static const _titleSize = 11.5, _lineSize = 11.0, _lineHeight = 1.3;

  /// The label's: its padding and border, and two lines of text.
  static double labelHeight(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return 12 +
        ((text.scale(_titleSize) + text.scale(_lineSize)) * _lineHeight)
            .ceilToDouble();
  }

  @override
  ConsumerState<ShelfItem> createState() => _ShelfItemState();
}

class _ShelfItemState extends ConsumerState<ShelfItem> {
  bool _focused = false;

  void _click() {
    final keys = HardwareKeyboard.instance;
    final select = widget.onSelect;
    if (select != null && (keys.isMetaPressed || keys.isShiftPressed)) {
      select(range: keys.isShiftPressed);
    } else {
      widget.onOpen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final w = widget;
    final ring = _focused || w.selected ? c.accent : null;
    final row = w.row;
    final body = row != null
        ? DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: _focused ? Border.all(color: c.accent, width: 2) : null,
              borderRadius: BorderRadius.circular(3),
            ),
            child: row,
          )
        : Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: ring == null ? null : Border.all(color: ring, width: 3),
              borderRadius: BorderRadius.circular(3),
            ),
            child: w.selected
                ? Stack(fit: StackFit.expand, children: [
                    w.cover,
                    Positioned(
                      top: 7,
                      right: 7,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: c.accent, shape: BoxShape.circle),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(Icons.check_rounded,
                              size: 15, color: c.onAccent),
                        ),
                      ),
                    ),
                  ])
                : w.cover,
          ),
        ),
        if (w.title case final title?) ...[
          const SizedBox(height: ShelfItem.labelGap),
          Container(
            height: ShelfItem.labelHeight(context),
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 5),
            decoration: BoxDecoration(
              color: w.selected
                  ? Color.alphaBlend(c.accent.withValues(alpha: 0.18), c.strip)
                  : c.strip,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: ring ?? c.stripBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: ShelfItem._titleSize,
                        height: ShelfItem._lineHeight,
                        fontWeight: FontWeight.w600,
                        color: c.tx)),
                Text.rich(
                    TextSpan(children: [
                      // "4★", as all five leave no room for the rest.
                      if (w.stars > 0) ...[
                        TextSpan(text: '${w.stars}'),
                        TextSpan(
                            text: String.fromCharCode(
                                Icons.star_rounded.codePoint),
                            style: TextStyle(
                                fontFamily: Icons.star_rounded.fontFamily,
                                color: c.accent)),
                        const TextSpan(text: ' · '),
                      ],
                      TextSpan(text: w.line ?? ''),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: ShelfItem._lineSize,
                        height: ShelfItem._lineHeight,
                        color: c.t2)),
              ],
            ),
          ),
        ] else
          const SizedBox(height: ShelfPlank.height),
      ],
    );
    final item = Semantics(
      container: true,
      button: true,
      label: w.selected ? '${w.semanticLabel}, selected' : w.semanticLabel,
      onTap: w.onOpen,
      excludeSemantics: true,
      child: Tooltip(
        message: w.title ?? w.semanticLabel,
        waitDuration: const Duration(milliseconds: 700),
        excludeFromSemantics: true,
        child: FocusableActionDetector(
          focusNode: w.focusNode,
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (on) => setState(() => _focused = on),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => w.onOpen()),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _click,
            child: body,
          ),
        ),
      ),
    );
    final target = ShopMenuTarget(
        name: w.title ?? w.semanticLabel, onMenu: w.onMenu, child: item);
    final preview = w.onPreview;
    return preview == null
        ? target
        : CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.space): preview},
            child: target);
  }
}

/// A whole cover, standing on the bottom of its slot: never cropped. Shows
/// [file] when it's there, else [url]. As wide as its slot without a [width].
class ShelfCover extends ConsumerWidget {
  final double? width;

  /// Without a [width], the widest its slot gets: a shelf's covers stay under
  /// this at the middle [CoverSize] ([shelfFit]).
  final double upTo;
  final ImageProvider? file;
  final String url;

  /// Faint, for a comic that can't be opened now.
  final bool dimmed;
  const ShelfCover(
      {super.key,
      this.width,
      this.upTo = 160,
      this.file,
      required this.url,
      this.dimmed = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final width = this.width ?? double.infinity;
    final blank = SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 1 / shelfCoverHeight(1),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.well,
            borderRadius: BorderRadius.circular(2),
            border: Border.all(color: c.hair),
          ),
          child: FractionallySizedBox(
            widthFactor: 0.25,
            child: FittedBox(
                child: Icon(Icons.auto_stories_rounded, color: c.t2)),
          ),
        ),
      ),
    );
    Widget image(ImageProvider provider, Widget fallback, [Key? key]) => Image(
          key: key,
          image: ResizeImage.resizeIfNeeded(
              coverPixels(
                  this.width ?? upTo * ref.watch(coverSizeProvider).scale,
                  MediaQuery.devicePixelRatioOf(context)),
              null,
              provider),
          width: width,
          fit: BoxFit.contain,
          alignment: Alignment.bottomCenter,
          gaplessPlayback: true,
          frameBuilder: (_, child, frame, sync) => frame == null && !sync
              ? blank
              : DecoratedBox(
                  decoration: const BoxDecoration(boxShadow: [
                    BoxShadow(
                        color: Color(0x610A0500),
                        offset: Offset(0, 2),
                        blurRadius: 5),
                  ]),
                  child: ClipRRect(
                      borderRadius: BorderRadius.circular(2), child: child),
                ),
          errorBuilder: (_, _, _) => fallback,
        );
    final network = url.isEmpty
        ? blank
        : image(
            CachedNetworkImageProvider(url, headers: imageHeadersOf(context, url)),
            blank);
    final cover = switch (file) {
      null => network,
      // Another picture can come under the same name.
      FileImage(file: final f) && final shown => ListenableBuilder(
          listenable: coverChanges,
          builder: (_, _) =>
              image(shown, network, ValueKey(coverChanges.of(f.path)))),
      final shown => image(shown, network),
    };
    return Align(
      alignment: Alignment.bottomCenter,
      child: dimmed ? Opacity(opacity: 0.35, child: cover) : cover,
    );
  }
}
