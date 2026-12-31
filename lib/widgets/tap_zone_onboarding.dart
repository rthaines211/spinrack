import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../services/tap_zone_layout.dart';
import 'liquid_glass.dart';
import 'look_controls.dart' show lookInk;
import 'look_parts.dart' show lookDisplayStyle;
import 'look_reader.dart' show LookChromeBox;
import 'look_theme.dart';

const _kPrefKey = 'tap_zone_onboarding_v2_shown';

Future<bool> shouldShowTapZoneOnboarding() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kPrefKey) != true;
}

Future<void> markTapZoneOnboardingShown() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_kPrefKey, true);
}

/// How the reader's controls come up in [layout]. One-handed: the long-press
/// menu is the controls the thumb can reach. The Mac shows them on pointer
/// movement.
String controlsHint(String layout) => layout == 'thumb'
    ? 'Hold the page for controls'
    : isMac
        ? 'Move the pointer for controls'
        : 'Swipe up for controls';

/// Page-turn regions for [layout], from lib/services/tap_zone_layout.dart
/// (no-op/menu regions are omitted). 'left'/'right' flip with reading
/// direction; 'back'/'forward' don't. 'disabled' has none, so only the
/// swipe-up line shows for it.
List<(Rect, String)> _hintZones(String layout, {required bool leftHand, required bool compact}) => [
      for (final (rect, action) in layoutRegions(layout, leftHand: leftHand, compact: compact))
        if (action != TapAction.menu) (rect, action.name),
    ];

class TapZoneOnboarding extends StatefulWidget {
  const TapZoneOnboarding({
    super.key,
    required this.onDismiss,
    this.accent = AppTheme.accent,
    required this.layout,
    this.rtl = false,
    this.leftHand = false,
    this.compact = false,
    this.peek = false,
  });

  /// 'thumb' layout only: mirrored for the left hand, phone-sized zones.
  final bool leftHand;
  final bool compact;

  /// Brief look on reader open: no blur or swipe hint, taps pass through
  /// (the caller wraps it in IgnorePointer), and it fades itself out.
  final bool peek;

  final VoidCallback onDismiss;
  final Color accent;
  final String layout;

  /// Right-to-left reading: the left zone advances, so it says Next Page.
  final bool rtl;

  bool _isBack(String action) =>
      action == 'back' || action == (rtl ? 'right' : 'left');

  @override
  State<TapZoneOnboarding> createState() => _TapZoneOnboardingState();
}

class _TapZoneOnboardingState extends State<TapZoneOnboarding>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fadeIn;

  @override
  void initState() {
    super.initState();
    _fadeIn = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    )..forward();
    if (widget.peek) _peekOut();
  }

  Future<void> _peekOut() async {
    await Future.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;
    await _fadeIn.reverse();
    if (mounted) widget.onDismiss();
  }

  @override
  void dispose() {
    _fadeIn.dispose();
    super.dispose();
  }

  void _handleTap() {
    markTapZoneOnboardingShown(); // fire-and-forget
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    final zones = _hintZones(widget.layout,
        leftHand: widget.leftHand, compact: widget.compact);
    final look = lookOn(context);
    final how = isMac
        ? 'Space reads on, Esc closes the comic. ${controlsHint(widget.layout)}.'
        : controlsHint(widget.layout);

    return FadeTransition(
      opacity: _fadeIn,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerUp: (_) => _handleTap(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Backdrop blur + dim
            if (!widget.peek && look)
              const ColoredBox(color: Color(0x99000000))
            else if (!widget.peek)
              BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                child: ColoredBox(color: context.scheme.scrim),
              ),

            // Back/forward zones for the current layout (none for 'disabled')
            LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  for (final (rect, action) in zones)
                    Positioned(
                      left: rect.left * constraints.maxWidth,
                      top: rect.top * constraints.maxHeight,
                      width: rect.width * constraints.maxWidth,
                      height: rect.height * constraints.maxHeight,
                      child: look
                          ? _LookZone(
                              back: widget._isBack(action),
                              peek: widget.peek,
                              accent: widget.accent)
                          : _ZoneContent(
                        // The chevron points the way the tap moves the page.
                        icon: switch (action) {
                          'left' => Icons.chevron_left,
                          'right' => Icons.chevron_right,
                          'back' => Icons.expand_less,
                          _ => Icons.expand_more,
                        },
                        color: widget._isBack(action)
                            ? context.scheme.tx
                            : widget.accent,
                        label: widget._isBack(action)
                            ? 'Previous Page'
                            : 'Next Page',
                        keys: !isMac || widget.peek
                            ? null
                            : switch (action) {
                                'left' => 'Press ← or click here',
                                'right' => 'Press → or click here',
                                _ => 'Click here',
                              },
                      ),
                    ),
                ],
              ),
            ),

            // Swipe-up hint pill
            if (!widget.peek && look)
              Positioned(
                bottom: 40 + MediaQuery.paddingOf(context).bottom,
                left: 20,
                right: 20,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    LookChromeBox(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 9),
                      child: Text(how,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 17,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: Colors.white)),
                    ),
                    const SizedBox(height: 12),
                    // The whole page takes the tap; this says so.
                    Semantics(
                      button: true,
                      onTap: _handleTap,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(40, 11, 40, 8),
                        decoration: BoxDecoration(
                            color: widget.accent,
                            border: Border.all(color: lookInk, width: 3)),
                        child: Text('Got it',
                            textScaler: MediaQuery.textScalerOf(context)
                                .clamp(maxScaleFactor: 1.6),
                            style: lookDisplayStyle('Got it',
                                fontSize: 27,
                                color: Scheme.onAccent(widget.accent))),
                      ),
                    ),
                  ]),
                ),
              )
            else if (!widget.peek)
              Positioned(
                bottom: 80,
                left: 0,
                right: 0,
                child: Center(
                  child: LiquidGlass(
                    radius: 999,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    child: Text(
                      how,
                      style: TextStyle(
                        color: context.scheme.tx,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ZoneContent extends StatelessWidget {
  const _ZoneContent({
    required this.icon,
    required this.color,
    required this.label,
    this.keys,
  });

  /// Mac: how to do it.
  final String? keys;
  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    // Tinted fill + outline so the zone's extent reads, not just its center.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.4), width: 1),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                shape: BoxShape.circle,
                border: Border.all(
                  color: color.withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 12),
            // On a glass chip so it reads over light pages (Sepia/white).
            LiquidGlass(
              radius: 999,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                [label, ?keys].join('\n'),
                style: TextStyle(
                  color: context.scheme.tx,
                  fontSize: 13,
                  height: keys == null ? null : 1.4,
                  fontWeight: FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Look D: the whole zone in one color, white for back and the highlight for
/// next, with what it does in big letters.
class _LookZone extends StatelessWidget {
  const _LookZone(
      {required this.back, required this.peek, required this.accent});

  final bool back, peek;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final fill = back ? Colors.white : accent;
    final on = Scheme.onAccent(fill);
    final word = back ? 'Back' : 'Next';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill.withValues(alpha: peek ? .38 : .88),
        border: Border.all(color: lookInk, width: 2),
      ),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(word,
                  style: lookDisplayStyle(word, fontSize: 36, color: on)),
              Text('Tap here',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600, color: on)),
            ]),
          ),
        ),
      ),
    );
  }
}
