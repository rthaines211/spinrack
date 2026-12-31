import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/review_provider.dart';
import 'connectivity_overlay.dart';
import 'focus_tap.dart';
import 'icon_rail.dart';
import 'look_motion.dart';
import 'spinrack_mark.dart';

/// Look D's phone tabs: a solid bar under the page, ink words, and a short
/// line under the one you're on.
class LookTabBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final int reviewCount;

  /// False hides Creators and Review (offline, the store build, or a source
  /// that isn't a Gutter server).
  final bool serverTabs;

  const LookTabBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.reviewCount = 0,
    this.serverTabs = true,
  });

  static const _tabs = [
    (Icons.play_arrow_rounded, 'Read'),
    (Icons.auto_stories_rounded, 'Library'),
    (Icons.people_alt_rounded, 'Creators'),
    (Icons.fact_check_rounded, 'Review'),
    (Icons.more_horiz_rounded, 'More'),
  ];

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return ColoredBox(
      color: context.scheme.bg,
      child: Padding(
        // The home bar's own room is mostly empty: the words may use some.
        padding: EdgeInsets.fromLTRB(
            12, 4, 12, inset == 0 ? 4 : (inset - 6).clamp(4, 40)),
        child: Row(
          children: [
            for (final (i, (icon, label)) in _tabs.indexed)
              if (serverTabs || (i != 2 && i != 3))
                Expanded(
                  child: _LookNavItem(
                    icon: icon,
                    label: label,
                    on: i == currentIndex,
                    badge: i == 3 ? reviewCount : 0,
                    onTap: () => onTap(i),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// Starts [child] below the status bar. An iPad's clock and date lie across the
/// rail, its line and the page beside it, so no one color of clock reads on all
/// three: they get a plain strip, and Read's cover starts below it.
class BelowClock extends StatelessWidget {
  /// False leaves [child] as it is, in the same place in the tree so that
  /// changing looks keeps every screen's state.
  final bool on;
  final Widget child;
  const BelowClock({super.key, required this.on, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.only(top: on ? MediaQuery.paddingOf(context).top : 0),
        child: MediaQuery.removePadding(
            context: context, removeTop: on, child: child),
      );
}

/// Look D's iPad rail: the same items in a column, an ink line beside it.
class LookRail extends ConsumerWidget {
  const LookRail({super.key});

  static const width = 88.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(navigationProvider);
    final reviewCount = ref.watch(reviewCountProvider);
    final offline = !ref.watch(connectivityProvider);
    final hidden = ref.watch(hiddenDestinationsProvider);

    Widget item(NavDestination d, IconData icon, String label) => _LookNavItem(
          icon: icon,
          label: label,
          on: current == d,
          badge: d == NavDestination.review ? reviewCount : 0,
          onTap: () => ref.read(navigationProvider.notifier).go(d),
        );

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: context.scheme.bg,
        border:
            Border(right: BorderSide(color: context.scheme.ink, width: 3)),
      ),
      child: Column(
        children: [
          SizedBox(
              height: MediaQuery.paddingOf(context).top +
                  offlineStripRoom(context, ref) +
                  14),
          const SpinRackMark.icon(size: 44),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [
                for (final d in IconRail.destinations)
                  if ((!offline || !onlineOnlyDestinations.contains(d.dest)) &&
                      !hidden.contains(d.dest))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: item(d.dest, d.icon, d.label),
                    ),
              ],
            ),
          ),
          if (!hidden.contains(NavDestination.settings))
            Padding(
              padding: EdgeInsets.only(
                  top: 4, bottom: MediaQuery.paddingOf(context).bottom + 8),
              child: item(NavDestination.settings, Icons.settings_rounded,
                  'Settings'),
            ),
        ],
      ),
    );
  }
}

class _LookNavItem extends ConsumerWidget {
  final IconData icon;
  final String label;
  final bool on;
  final int badge;
  final VoidCallback onTap;

  const _LookNavItem({
    required this.icon,
    required this.label,
    required this.on,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = on ? context.scheme.tx : context.scheme.t2;
    final fill = ref.watch(highlightProvider);
    void tap() {
      HapticFeedback.selectionClick();
      onTap();
    }

    return Semantics(
      container: true,
      button: true,
      selected: on,
      label: badge > 0 ? '$label, $badge' : label,
      excludeSemantics: true,
      onTap: tap,
      child: FocusTap(
        onTap: tap,
        ring: context.scheme.tx,
        radius: 0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge', textScaler: TextScaler.noScaling),
                backgroundColor: fill,
                textColor: Scheme.onAccent(fill),
                child: Icon(icon, size: 25, color: color),
              ),
              const SizedBox(height: 2),
              // A bar has no room for the largest text; the word shrinks to
              // its tab rather than being cut off.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.4),
                  style: TextStyle(
                      fontSize: 12,
                      height: 1.2,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: color),
                ),
              ),
              const SizedBox(height: 3),
              // The line draws itself under the one you're on.
              AnimatedContainer(
                  duration: lookTime(context, lookMove),
                  curve: lookCurve,
                  width: on ? 28 : 0,
                  height: 3,
                  color: context.scheme.tx),
            ],
          ),
        ),
      ),
    );
  }
}
