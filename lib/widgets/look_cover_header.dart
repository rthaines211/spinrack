import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/scheme.dart';
import 'look_parts.dart';

/// The top of a look D page about one comic: its cover on the left, the cut
/// leaning over it, and the page's name on the right.
class LookCoverHeader extends StatelessWidget {
  final double width;

  /// Beside another page, so shorter.
  final bool panel;
  final Widget cover;
  final StripeColors stripe;
  final VoidCallback? onCover;

  /// Buttons in the top corners, [leading] over the cover.
  final Widget? leading, trailing;
  final String title;

  /// Under [title], cut off rather than overflowing.
  final Widget words;

  const LookCoverHeader({
    super.key,
    required this.width,
    this.panel = false,
    required this.cover,
    required this.stripe,
    this.onCover,
    this.leading,
    this.trailing,
    required this.title,
    required this.words,
  });

  static const _cut = 34.0;

  /// See [LookSeriesHero.landing].
  static const landing = (axis: Axis.horizontal, cut: _cut, overlap: 24.0);

  static double _scale(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(100).clamp(100, 140) / 100;

  static double heightFor(BuildContext context, double width,
          {bool panel = false}) =>
      MediaQuery.paddingOf(context).top +
      (width >= 600
              ? 380
              : panel
                  ? 296
                  : 330) *
          _scale(context);

  @override
  Widget build(BuildContext context) {
    const cut = _cut, buttons = 52.0;
    final wide = width >= 600;
    final top = MediaQuery.paddingOf(context).top;
    final height = heightFor(context, width, panel: panel);
    final left = width * (wide ? .4 : .5);
    final end = wide ? 28.0 : 14.0;
    // What the lines under the name take: four, usually.
    final room = height - top - buttons - 4 * 15 * _scale(context) * 1.35 - 22;
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: left + cut,
              // The button beside it does the same, and has words.
              child: GestureDetector(
                  onTap: onCover, excludeFromSemantics: true, child: cover)),
          Positioned.fill(
            left: left,
            child: CutPanel.beside(
              cut: cut,
              band: 16,
              line: 4,
              color: stripe.fill,
              child: Padding(
                padding: EdgeInsets.fromLTRB(cut, top + buttons, end, 0),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FitHeading(title,
                          width: width - left - cut - end,
                          height: room,
                          sizes: wide
                              ? const [68, 58, 48, 40, 34, 28, 22]
                              : const [42, 37, 32, 28, 24, 20]),
                      const SizedBox(height: 8),
                      Expanded(
                        child: SingleChildScrollView(
                            physics: const NeverScrollableScrollPhysics(),
                            child: words),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const LookClockRoom(),
          if (leading != null)
            Positioned(left: 8, top: top + 4, child: leading!),
          if (trailing != null)
            Positioned(right: 8, top: top + 4, child: trailing!),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 4,
            child: ColoredBox(color: context.scheme.ink),
          ),
        ],
      ),
    );
  }
}

/// The clock and battery read on any cover: the page's own color fades in
/// behind them. Goes in a [Stack], over the cover.
class LookClockRoom extends StatelessWidget {
  const LookClockRoom({super.key});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bg = context.scheme.bg;
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: top == 0 ? 0 : top + 12,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .6, 1],
              colors: [
                bg.withValues(alpha: .85),
                bg.withValues(alpha: .7),
                bg.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A heading as big as its box takes: the largest of [sizes] at which no word
/// is broken and the whole name fits [height]; past the smallest it ends in an
/// ellipsis.
class FitHeading extends StatelessWidget {
  final String text;
  final double width, height;
  final List<double> sizes;

  const FitHeading(this.text,
      {super.key,
      required this.width,
      required this.height,
      required this.sizes});

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
        textDirection: Directionality.of(context), textScaler: scaler);
    double measure(String s, double size, double max) {
      painter
        ..text = TextSpan(text: s, style: lookDisplayStyle(s, fontSize: size))
        ..layout(maxWidth: max);
      return painter.height;
    }

    final words = text.split(RegExp(r'\s+'));
    var size = sizes.last;
    for (final s in sizes) {
      final broken = words.any((w) {
        measure(w, s, double.infinity);
        return painter.width > width;
      });
      if (!broken && measure(text, s, width) <= height) {
        size = s;
        break;
      }
    }
    final line = measure('A', size, double.infinity);
    painter.dispose();
    return LookHeading(text,
        fontSize: size, maxLines: math.max(1, (height / line).floor()));
  }
}
