import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/list_colors.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../config/shop_theme.dart';
import 'desktop_sidebar.dart';
import 'series_over_reader.dart';

/// A dialog in the middle of the Mac's page. The middle of the window looks
/// off to the left, because the sidebar takes that side of it (not in first
/// run, which has none). [overWindow] is for one over a page or panel that covers
/// the sidebar. Its buttons look like `ShopButton`s; not with [plain], for what
/// has its own.
Future<T?> showShopDialog<T>(BuildContext context,
        {required WidgetBuilder builder,
        bool overWindow = false,
        bool plain = false}) {
  // The series page over a comic has no sidebar beside it.
  final whole = overWindow || SeriesOverReader.of(context) != null;
  return showDialog<T>(
      context: context,
      builder: (_) => Consumer(
        builder: (context, ref, _) => Padding(
          padding: EdgeInsets.only(
              left: isMac && !whole && macInkWidth.value != null
                  ? macSidebarWidth(context, ref)
                  : 0),
          child: Theme(
            data: shopTheme(Theme.of(context), ShopColors.watch(ref, context),
                buttons: !plain),
            // Not the outer context: the dialog's own, so it can pop itself.
            child: Builder(builder: builder),
          ),
        ),
      ),
    );
}

/// A box that the iPad's old look has too: [showDialog] there, in LCS's own look
/// on the Mac.
Future<T?> showBox<T>(BuildContext context, {required WidgetBuilder builder}) =>
    isMac
        ? showShopDialog<T>(context, builder: builder, overWindow: true)
        : showDialog<T>(context: context, builder: builder);

/// The button that does what a [showBox] asks for: LCS's main one on the Mac.
Widget boxAction(String label, VoidCallback onPressed, {TextStyle? style}) =>
    isMac
        ? FilledButton(onPressed: onPressed, child: Text(label))
        : TextButton(
            onPressed: onPressed, child: Text(label, style: style));

/// [child] on a card of its own, for what the iPad shows as a bottom sheet.
Future<T?> showShopPanel<T>(BuildContext context,
        {required Widget child, double width = 480}) =>
    showShopDialog<T>(
      context,
      plain: true,
      builder: (context) => Dialog(
        backgroundColor: context.scheme.s1,
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: SizedBox(width: width, child: child),
      ),
    );

/// A long text goes on more lines, instead of making its box as wide as the window.
const _questionWidth = BoxConstraints(minWidth: 280, maxWidth: 460);

/// Asks before something that can't be taken back; true for [action], which
/// Return does too. [danger] is for what takes something away: its button is
/// red. Not [onReturn] when a Return pressed too soon would lose work.
Future<bool> confirmShop(BuildContext context,
        {required String title,
        required String body,
        required String action,
        bool overWindow = false,
        bool danger = false,
        bool onReturn = true}) async =>
    await showShopDialog<bool>(
      context,
      overWindow: overWindow,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.scheme.s1,
        constraints: _questionWidth,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              autofocus: onReturn,
              style: danger ? ShopColors.dangerButton : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Says that something didn't work, and why.
Future<void> tellShop(BuildContext context,
        {required String title, required String body}) =>
    showShopDialog<void>(
      context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.scheme.s1,
        constraints: _questionWidth,
        title: Text(title),
        content: Text(body),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );

/// Asks for a name and [save]s it; while that fails it says [failed] and stays
/// open with what was typed.
Future<void> askShopName(BuildContext context,
        {required String title,
        required String action,
        required String failed,
        required Future<void> Function(String name) save,
        String initial = ''}) =>
    showShopDialog<void>(
      context,
      builder: (_) => _NameDialog(
          title: title,
          action: action,
          failed: failed,
          save: (name, _) => save(name),
          initial: initial),
    );

/// [askShopName] for a collection, which has a color too.
Future<void> askCollection(BuildContext context,
        {required String title,
        required String action,
        required String failed,
        required Future<void> Function(String name, String color) save,
        required String color,
        String name = ''}) =>
    showShopDialog<void>(
      context,
      builder: (_) => _NameDialog(
          title: title,
          action: action,
          failed: failed,
          save: (name, color) => save(name, color!),
          color: color,
          initial: name),
    );

class _NameDialog extends StatefulWidget {
  final String title, action, failed, initial;
  final Future<void> Function(String name, String? color) save;

  /// The one it has; null when it has none to pick.
  final String? color;
  const _NameDialog(
      {required this.title,
      required this.action,
      required this.failed,
      required this.save,
      this.color,
      required this.initial});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection =
        TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  late String? _color = widget.color;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _text.text.trim();
    if (_busy) return;
    if (name.isEmpty) return setState(() => _error = 'Type a name.');
    setState(() => _busy = true);
    try {
      await widget.save(name, _color);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = widget.failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: context.scheme.s1,
        title: Text(widget.title),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _text,
              autofocus: true,
              style: TextStyle(color: context.scheme.tx),
              decoration:
                  InputDecoration(labelText: 'Name', errorText: _error),
              onSubmitted: (_) => _submit(),
            ),
            if (_color case final picked?)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (hex, name) in [
                    // Made elsewhere, in a color that isn't one of these.
                    if (!listColors.any((c) =>
                        c.$1 == widget.color!.toUpperCase()))
                      (widget.color!, 'Its own color'),
                    ...listColors,
                  ])
                    _Swatch(hex, name,
                        on: hex.toUpperCase() == picked.toUpperCase(),
                        onTap: () => setState(() => _color = hex)),
                ]),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _busy ? null : _submit, child: Text(widget.action)),
        ],
      );
}

class _Swatch extends StatelessWidget {
  final String hex, name;
  final bool on;
  final VoidCallback onTap;
  const _Swatch(this.hex, this.name, {required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = parseListColor(hex) ?? context.scheme.t3;
    return Tooltip(
      message: name,
      waitDuration: const Duration(milliseconds: 500),
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        label: on ? '$name, selected' : name,
        excludeSemantics: true,
        onTap: onTap,
        child: InkResponse(
          onTap: onTap,
          radius: 18,
          focusColor: context.scheme.tx.withValues(alpha: 0.2),
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: on
                  ? Border.all(color: context.scheme.tx, width: 2.5)
                  : null,
            ),
            child: on
                ? const Icon(Icons.check_rounded,
                    size: 15, color: Color(0xFF1B1720))
                : null,
          ),
        ),
      ),
    );
  }
}
