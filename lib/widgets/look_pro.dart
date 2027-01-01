import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/pro_provider.dart';
import '../services/device_lock.dart';
import '../services/review_prompt.dart';
import 'guided_zoom_preview.dart';
import 'look_controls.dart';
import 'look_parts.dart';
import 'look_wall.dart';
import 'pro_sheet.dart'
    show ProFeature, proFeatureName, proFeatures, proWaiting;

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
  final ProFeature? feature;
  final Future<ProductDetails?> product;
  final VoidCallback onBuy, onRetry, onRestore;
  const LookProPage(
      {super.key,
      this.reason,
      this.feature,
      required this.product,
      required this.onBuy,
      required this.onRetry,
      required this.onRestore});

  /// The rows, with what the person was after first. [unlock] is what opens
  /// this device: "Face ID", "Touch ID" or "your passcode".
  List<(IconData, String, String)> _rows(String unlock) => [
        for (final f in [
          ?(proFeatures.contains(feature) ? feature : null),
          ...proFeatures.where((f) => f != feature),
        ])
          switch (f) {
            ProFeature.zoom => (
              Icons.center_focus_strong_outlined,
              proFeatureName(f),
              onDevicePanels
                  ? 'Every comic, one panel at a time'
                  : 'Spreads in halves, and panels on LCS',
            ),
            ProFeature.downloads => (
              Icons.download_rounded,
              proFeatureName(f),
              'As many as you like, from your server',
            ),
            ProFeature.locks => (
              Icons.lock_rounded,
              proFeatureName(f),
              unlock.endsWith('ID')
                  ? 'Hidden until you use $unlock'
                  : 'Hidden until you enter your passcode',
            ),
            ProFeature.private => (
              Icons.visibility_off_rounded,
              proFeatureName(f),
              'No history and no stats',
            ),
            ProFeature.widgets => (
              Icons.widgets_rounded,
              proFeatureName(f),
              'What to read next, your week and your streak',
            ),
            ProFeature.curl => (
              Icons.menu_book_rounded,
              proFeatureName(f),
              'Pages turn like paper',
            ),
            ProFeature.servers => (
              Icons.dns_rounded,
              proFeatureName(f),
              "Home, work, a friend's",
            ),
            ProFeature.stats => (
              Icons.bar_chart_rounded,
              proFeatureName(f),
              'Your week as a comic page, streaks and history',
            ),
          },
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final pro = ref.watch(proProvider);
    final unlock = ref.watch(unlockNameProvider).value ?? 'Face ID';
    // The one that people can't picture from its name: first when it is what
    // they came for, or when they came for nothing in particular.
    final zoomFirst = feature == null || feature == ProFeature.zoom;
    final zoom = !onDevicePanels
        ? null
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: GuidedZoomPreview(accent: ref.watch(highlightProvider)));
    void decline() {
      // Waiting for a parent's approval isn't a no.
      if (!pro && !ref.read(proWaitingProvider)) {
        ReviewPrompt.proDeclined().ignore();
      }
      Navigator.of(context).pop();
    }

    return LookWallPage(
      onClose: decline,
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
              if (!pro && done) {
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text("Can't reach $storeName. Are you online?",
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 15, color: s.t2)),
                      const SizedBox(height: 8),
                      LookButton(
                          label: 'Try again',
                          colors: highlightStripe(ref),
                          onTap: onRetry),
                    ]);
              }
              return Container(
                constraints: const BoxConstraints(minHeight: 58),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration:
                    BoxDecoration(border: Border.all(color: s.t2, width: 2)),
                child: Text(
                    pro
                        ? 'Unlocked'
                        : 'Asking $storeName for the price…',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: s.t2)),
              );
            },
          ),
          if (!pro)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  ref.watch(proWaitingProvider)
                      ? proWaiting
                      : 'Pay once. No subscription, ever.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: s.tx)),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              LookWord('Restore purchases', onTap: onRestore),
              LookWord('Not now', onTap: decline),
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
                  'More ways to read, on every ${isAndroid ? 'phone and tablet' : 'iPhone and iPad'} you own.',
              style: TextStyle(
                  fontSize: 16.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: reason == null ? s.t2 : s.tx)),
          const SizedBox(height: 12),
          if (zoom != null && zoomFirst) ...[zoom, const SizedBox(height: 12)],
          const LookRule(),
          for (final (icon, title, line) in _rows(unlock))
            LookRow(title, icon: icon, subtitle: line, onTap: null),
          const SizedBox(height: 12),
          if (zoom != null && !zoomFirst) ...[zoom, const SizedBox(height: 12)],
          Text(
              'Always free: reading, importing comics, page cleanup, and '
              'syncing your place with Komga, Kavita or LCS.',
              style: TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: s.tx)),
          const SizedBox(height: 6),
          Text('One purchase covers every future version.',
              style: TextStyle(fontSize: 15, height: 1.35, color: s.t2)),
        ],
      ),
    );
  }
}
