import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/pro_provider.dart';
import '../services/device_lock.dart';
import '../services/widgets/widget_store.dart' show hasWidgets;
import 'guided_zoom_preview.dart';
import 'look_controls.dart';
import 'look_parts.dart';
import 'look_wall.dart';

/// A page that starts with a wall of covers: over [child] on a phone and an
/// upright iPad, with the cut between them; beside it on an iPad on its side.
class LookWallPage extends ConsumerWidget {
  /// Closes the page, from a button over the covers. Null for none.
  final VoidCallback? onClose;

  /// The page's own words and buttons; it scrolls when it has to.
  final Widget child;

  /// Stays at the foot of the page.
  final Widget? footer;
  const LookWallPage(
      {super.key, this.onClose, required this.child, this.footer});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final fill = ref.watch(highlightProvider);
    final beside = size.width > size.height && size.width >= 900;
    final tablet = LayoutBreakpoint.isTablet(context);
    final side = beside ? 40.0 : tablet ? 60.0 : 20.0;
    final close = onClose == null
        ? null
        : Positioned(
            right: 10,
            top: safe.top + 6,
            child: LookIconButton(Icons.close_rounded,
                label: 'Close', disc: true, onTap: onClose),
          );
    Widget words(double top) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                    side, top, side, footer == null ? safe.bottom + 20 : 10),
                child: child,
              ),
            ),
            if (footer != null)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 4, side, safe.bottom + 8),
                child: footer,
              ),
          ],
        );
    if (beside) {
      return Scaffold(
        backgroundColor: context.scheme.bg,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
                child: Stack(fit: StackFit.expand, children: [
              const LookWall(rows: 4),
              ?close,
            ])),
            ColoredBox(
                color: context.scheme.ink, child: const SizedBox(width: 4)),
            SizedBox(
                width: 520, child: Center(child: words(safe.top + 24))),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: LayoutBuilder(builder: (context, box) {
        // The words take what they need; the wall has the rest, and never
        // less than a strip of it.
        const cut = 44.0;
        final least = safe.top + 90;
        return Stack(children: [
          Positioned.fill(
            child: Column(children: [
              Expanded(
                  child: LookWall(
                      rows: tablet || box.maxHeight > 760 ? 3 : 2)),
              // Behind the cut, so that no gap shows under it.
              const SizedBox(height: 40),
            ]),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: box.maxHeight - least),
              child: CutPanel.below(
                  cut: cut, color: fill, child: words(cut + 14)),
            ),
          ),
          ?close,
        ]);
      }),
    );
  }
}

/// What Pro is, its price, and Restore. `ProSheet` hands over to it, and
/// closes it once Pro is unlocked.
class LookProPage extends ConsumerWidget {
  final String? reason;
  final Future<ProductDetails?> product;
  final VoidCallback onBuy, onRestore;
  const LookProPage(
      {super.key,
      this.reason,
      required this.product,
      required this.onBuy,
      required this.onRestore});

  static List<(IconData, String, String)> get _features => [
        (
          Icons.center_focus_strong_outlined,
          'Guided zoom',
          onDevicePanels
              ? 'Tap through a page, panel by panel'
              : 'Spreads in halves, and panels on LCS',
        ),
        (
          Icons.download_rounded,
          'Download all you like',
          '$freeDownloads are free',
        ),
        (Icons.menu_book_rounded, 'Page curl', 'Pages turn like paper'),
        (
          Icons.bar_chart_rounded,
          'Your week as a comic page',
          'And your reading history',
        ),
        (Icons.dns_rounded, 'More than one server', "Home, work, a friend's"),
        if (canLockSeries)
          (
            Icons.lock_rounded,
            'Locked series and private reading',
            'Hide series behind Face ID, or read and leave no history',
          ),
        if (hasWidgets)
          (
            Icons.widgets_rounded,
            'Home and Lock Screen widgets',
            'Your comic, your week and what is new',
          ),
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final pro = ref.watch(proProvider);
    return LookWallPage(
      onClose: () => Navigator.of(context).pop(),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder(
            future: product,
            builder: (context, snap) {
              final item = snap.data;
              if (!pro && item != null) {
                return LookButton(
                    label: 'Unlock for ${item.price}',
                    colors: highlightStripe(ref),
                    onTap: onBuy);
              }
              final done = snap.connectionState == ConnectionState.done;
              return Container(
                constraints: const BoxConstraints(minHeight: 58),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration:
                    BoxDecoration(border: Border.all(color: s.t2, width: 2)),
                child: Text(
                    pro
                        ? 'Unlocked'
                        : done
                            ? "$storeName isn't answering"
                            : 'Asking $storeName for the price…',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: s.t2)),
              );
            },
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              LookWord('Restore purchases', onTap: onRestore),
              LookWord('Not now', onTap: () => Navigator.of(context).pop()),
            ],
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: const LookHeading('SpinRack Pro', fontSize: 48)),
          const SizedBox(height: 3),
          Text(
              reason ??
                  'Pay once, keep it on every ${isAndroid ? 'phone and tablet' : 'iPhone and iPad'}.',
              style: TextStyle(
                  fontSize: 16.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: reason == null ? s.t2 : s.tx)),
          const SizedBox(height: 12),
          const LookRule(),
          for (final (icon, title, line) in _features)
            LookRow(title, icon: icon, subtitle: line, onTap: null),
          const SizedBox(height: 12),
          // The one that people can't picture from its name.
          if (onDevicePanels) ...[
            FittedBox(
                fit: BoxFit.scaleDown,
                child: GuidedZoomPreview(
                    accent: ref.watch(highlightProvider))),
            const SizedBox(height: 12),
          ],
          Text('One purchase, every future version. No subscription.',
              style: TextStyle(fontSize: 15, height: 1.35, color: s.t2)),
        ],
      ),
    );
  }
}
