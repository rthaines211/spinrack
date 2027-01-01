import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../config/shop_theme.dart';
import 'look_motion.dart' show lookStill;

/// Mac: a panel at the right of the comic, which stays in view beside it. Esc,
/// Close and a click on the page close it.
Future<void> showMacSidePanel(BuildContext context,
        {required String title, required WidgetBuilder builder}) =>
    Navigator.of(context).push(RawDialogRoute<void>(
      barrierDismissible: true,
      barrierLabel: 'Close $title',
      barrierColor: Colors.transparent,
      transitionDuration: lookStill(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => Align(
        alignment: Alignment.centerRight,
        child: _SidePanel(title: title, builder: builder),
      ),
      transitionBuilder: (_, open, _, child) => SlideTransition(
        position: open.drive(
            Tween(begin: const Offset(.4, 0), end: Offset.zero)
                .chain(CurveTween(curve: Curves.easeOutCubic))),
        child: FadeTransition(opacity: open, child: child),
      ),
    ));

class _SidePanel extends ConsumerWidget {
  final String title;
  final WidgetBuilder builder;
  const _SidePanel({required this.title, required this.builder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Theme(
      data: shopTheme(Theme.of(context), c, buttons: false),
      child: Material(
        key: const Key('reader.sidePanel'),
        color: c.bg,
        elevation: 12,
        child: SizedBox(
          width: 340,
          height: double.infinity,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 44,
              padding: const EdgeInsets.only(left: 20, right: 6),
              decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.hair))),
              child: Row(children: [
                Expanded(
                  child: Text(title,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.tx)),
                ),
                IconButton(
                  tooltip: 'Close',
                  iconSize: 18,
                  color: c.tx,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ]),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Builder(builder: builder),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
