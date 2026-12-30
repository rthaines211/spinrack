import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/cover_color_provider.dart';
import '../services/cover_color.dart';
import 'focus_tap.dart';

/// Look D's shared parts: the angled cut with its Stripe, the main button, the
/// ink frame, the yellow tag and the display lettering. The sizes come from the
/// mockup; see docs/superpowers/specs/2026-12-29-look-d-design.md.

/// Bangers has Latin letters only.
final _bangersText = RegExp(
    r'^[\u0020-\u017E\u018F\u0192\u01A0\u01A1\u01AF\u01B0\u01E6\u01E7\u01FA-\u021B'
    r'\u0300-\u0304\u0306-\u030C\u0323\u0326-\u0328\u1E80-\u1E85\u1E9E\u1EA0-\u1EF9'
    r'\u2013\u2014\u2018-\u201A\u201C-\u201E\u2020-\u2022\u2026\u2039\u203A\u20AC\u2122]*$');

/// Whether Bangers has every letter of [text].
bool hasDisplayLetters(String text) => _bangersText.hasMatch(text);

/// The style for a heading or main button reading [text]: Bangers, or the bold
/// system font for all of it when Bangers lacks one of its letters (Cyrillic,
/// Greek, Japanese), rather than a word in two fonts.
TextStyle lookDisplayStyle(String text, {required double fontSize, Color? color}) =>
    hasDisplayLetters(text)
        ? TextStyle(
            fontFamily: 'Bangers',
            fontWeight: FontWeight.w400,
            fontSize: fontSize,
            letterSpacing: fontSize * .025,
            height: 1.02,
            color: color)
        : TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: fontSize * .82,
            height: 1.12,
            color: color);

/// A comic's name as [fitLookTitle] fits it: the words, their size, and how wide
/// they are.
typedef LookTitleFit = ({String text, double size, double width});

/// [title] fitted into [maxWidth]: a bit smaller first (down to [minSize]),
/// then on two lines, and only then shortened. [issue], the end of [title]
/// ("#80"), always stays.
LookTitleFit fitLookTitle(
  String title, {
  String issue = '',
  required double maxWidth,
  required double size,
  required double minSize,
  TextScaler textScaler = TextScaler.noScaling,
  TextDirection textDirection = TextDirection.ltr,
}) {
  final p = TextPainter(
      textDirection: textDirection, textScaler: textScaler, maxLines: 2);
  void lay(String text, double size, double width) => p
    ..text = TextSpan(text: text, style: lookDisplayStyle(text, fontSize: size))
    ..layout(maxWidth: width);
  // Whole words on up to two lines. A word wider than the line would break.
  bool holds(String text, double size, double width) {
    lay(text, size, width);
    return !p.didExceedMaxLines && p.minIntrinsicWidth <= width;
  }

  // The narrowest box with the same two lines, so the number isn't left alone
  // under a full line.
  LookTitleFit even(String text, double size) {
    lay(text, size, double.infinity);
    var lo = math.max(p.width / 2, p.minIntrinsicWidth), hi = maxWidth;
    while (hi - lo > 1) {
      final mid = (lo + hi) / 2;
      holds(text, size, mid) ? hi = mid : lo = mid;
    }
    return (text: text, size: size, width: hi);
  }

  try {
    for (var s = size; s >= minSize; s--) {
      lay(title, s, double.infinity);
      if (p.width <= maxWidth) return (text: title, size: s, width: p.width);
    }
    for (var s = size; s >= minSize; s--) {
      if (holds(title, s, maxWidth)) return even(title, s);
    }
    final tail = issue.isNotEmpty && title.endsWith(issue) ? ' $issue' : '';
    final name = title
        .substring(0, title.length - (tail.isEmpty ? 0 : issue.length))
        .characters;
    String cut(int n) =>
        '${name.take(n).toString().replaceFirst(RegExp(r'[\s,:;.\-–—]+$'), '')}…$tail';
    var lo = 0, hi = name.length;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      holds(cut(mid), minSize, maxWidth) ? lo = mid : hi = mid - 1;
    }
    return (text: cut(lo), size: minSize, width: maxWidth);
  } finally {
    p.dispose();
  }
}

/// A page or section heading.
class LookHeading extends StatelessWidget {
  final String text;
  final double fontSize;
  final int? maxLines;

  const LookHeading(this.text, {super.key, this.fontSize = 38, this.maxLines});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        header: true,
        child: Text(
          text,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          style: lookDisplayStyle(text,
              fontSize: fontSize, color: context.scheme.tx),
        ),
      );
}

/// The cover's color as the page shows it: the Stripe and the main button
/// ([fill]), and what is written on them ([text]). Nothing else takes it.
@immutable
class StripeColors {
  final Color fill, text;
  const StripeColors(this.fill, this.text);

  factory StripeColors.of(CoverColor cover, Scheme scheme) => scheme.dark
      ? StripeColors(Color(cover.dark), Color(cover.onDark))
      : StripeColors(Color(cover.light), Color(cover.onLight));

  static StripeColors lerp(StripeColors a, StripeColors b, double t) =>
      StripeColors(
          Color.lerp(a.fill, b.fill, t)!, Color.lerp(a.text, b.text, t)!);

  @override
  bool operator ==(Object other) =>
      other is StripeColors && other.fill == fill && other.text == text;

  @override
  int get hashCode => Object.hash(fill, text);
}

class _StripeTween extends Tween<StripeColors> {
  _StripeTween({super.end});
  @override
  StripeColors lerp(double t) => StripeColors.lerp(begin!, end!, t);
}

/// Builds with the Stripe colors of [comicId]'s cover: the page's gray until
/// they are known (only the first time a cover is seen), then a short fade.
/// With no comic, shop yellow, or still the gray while [loading].
class CoverStripe extends ConsumerWidget {
  final String? comicId;
  final bool loading;
  final Widget Function(BuildContext context, StripeColors stripe) builder;

  const CoverStripe(
      {super.key,
      required this.comicId,
      this.loading = false,
      required this.builder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = context.scheme;
    final id = comicId;
    final cover = id != null
        ? ref.watch(coverColorProvider(id)).value
        : loading
            ? null
            : CoverColor.none;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<StripeColors>(
      tween: _StripeTween(
          end: cover == null
              ? StripeColors(scheme.s3, scheme.tx)
              : StripeColors.of(cover, scheme)),
      duration: still ? Duration.zero : const Duration(milliseconds: 220),
      builder: (context, stripe, _) => builder(context, stripe),
    );
  }
}

/// A page panel whose edge is cut at an angle over the cover beside it, with
/// the Stripe along the cut: a band of the cover's color between two ink
/// lines. The Stripe is painted outside the panel's box, over the cover, so
/// give the cover [overlap] more room there.
class CutPanel extends StatelessWidget {
  /// [Axis.vertical]: under a cover, the cut higher on the right.
  /// [Axis.horizontal]: right of a cover, the cut leaning right.
  final Axis axis;

  /// How far the cut rises (or leans) across the panel.
  final double cut;
  final double band, line;
  final Color color;

  /// The panel's own fill; the page's color when null.
  final Color? page;
  final Widget child;

  const CutPanel.below({
    super.key,
    this.cut = 64,
    this.band = 16,
    this.line = 4,
    required this.color,
    this.page,
    required this.child,
  }) : axis = Axis.vertical;

  const CutPanel.beside({
    super.key,
    this.cut = 90,
    this.band = 26,
    this.line = 5,
    required this.color,
    this.page,
    required this.child,
  }) : axis = Axis.horizontal;

  /// How far the Stripe reaches past the panel's own edge.
  double get overlap => band + line * 2;

  @override
  Widget build(BuildContext context) =>
      _Cut(panel: this, ink: context.scheme.ink, page: page ?? context.scheme.bg);
}

class _Cut extends SingleChildRenderObjectWidget {
  final CutPanel panel;
  final Color ink, page;

  _Cut({required this.panel, required this.ink, required this.page})
      : super(child: panel.child);

  @override
  _RenderCut createRenderObject(BuildContext context) =>
      _RenderCut(panel, ink, page);

  @override
  void updateRenderObject(BuildContext context, _RenderCut r) => r
    ..panel = panel
    ..ink = ink
    ..page = page
    ..markNeedsPaint();
}

class _RenderCut extends RenderProxyBox {
  CutPanel panel;
  Color ink, page;
  _RenderCut(this.panel, this.ink, this.page);

  /// The panel's shape with its cut edge moved out by [out].
  /// [grow] pushes the plain edges out, so the last shape hides the ones under it.
  Path _shape(double out, [double grow = 0]) => panel.axis == Axis.vertical
      ? (Path()
        ..moveTo(0, panel.cut - out)
        ..lineTo(size.width, -out)
        ..lineTo(size.width, size.height + grow)
        ..lineTo(0, size.height + grow)
        ..close())
      : (Path()
        ..moveTo(panel.cut - out, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(-out, size.height)
        ..close());

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final (out, fill) in [
      (panel.overlap, ink),
      (panel.line + panel.band, panel.color),
      (panel.line, ink),
      (0.0, page),
    ]) {
      // On half a pixel the ink's bottom edge would show as a hairline.
      context.canvas.drawPath(
          _shape(out, out == 0 ? 1 : 0).shift(offset), Paint()..color = fill);
    }
    super.paint(context, offset);
  }

  /// The corner the cut leaves open belongs to the cover behind it.
  @override
  bool hitTestSelf(Offset position) => _shape(0).contains(position);
}

/// The page's one big action: the cover's color in an ink frame, Bangers, and
/// an arrow.
class LookButton extends StatelessWidget {
  final String label;
  final StripeColors colors;

  /// Null while there is nothing to do yet.
  final VoidCallback? onTap;

  /// Working on it: it turns where the arrow was, and takes no taps.
  final bool busy;

  /// What VoiceOver says, when [label] alone isn't enough.
  final String? semanticLabel;
  final IconData icon;

  const LookButton({
    super.key,
    required this.label,
    required this.colors,
    required this.onTap,
    this.busy = false,
    this.semanticLabel,
    this.icon = Icons.arrow_forward_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final tap = busy ? null : onTap;
    return Semantics(
        container: true,
        button: true,
        enabled: tap != null,
        label: semanticLabel ?? label,
        excludeSemantics: true,
        onTap: tap,
        child: FocusTap(
          onTap: () {
            if (tap == null) return;
            HapticFeedback.selectionClick();
            tap();
          },
          ring: context.scheme.tx,
          radius: 0,
          pressedScale: tap == null ? 1 : .985,
          child: Opacity(
            opacity: tap == null && !busy ? .45 : 1,
            child: Container(
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.fromLTRB(18, 6, 14, 4),
            decoration: BoxDecoration(
              color: colors.fill,
              border: Border.all(color: context.scheme.ink, width: 3),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(label,
                      // Display type already: it needs less of the system
                      // text size than the words around it.
                      textScaler: MediaQuery.textScalerOf(context)
                          .clamp(maxScaleFactor: 1.8),
                      style: lookDisplayStyle(label,
                          fontSize: 27, color: colors.text)),
                ),
                const SizedBox(width: 10),
                busy
                    ? SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                            strokeWidth: 3, color: colors.text))
                    : Icon(icon,
                        size: 26, color: colors.text),
              ],
            ),
          ),
          ),
        ),
      );
  }
}

/// A square-cornered ink frame, for covers and panels.
class InkFrame extends StatelessWidget {
  final double width;
  final Color? color;
  final Widget child;

  const InkFrame({super.key, this.width = 2, this.color, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: context.scheme.ink, width: width),
        ),
        child: child,
      );
}

/// The yellow tag (the user's accent if they picked one), for a short label
/// or, with [onTap], a notice that opens something.
class LookTag extends ConsumerWidget {
  final String text;
  final IconData? icon;
  final VoidCallback? onTap;

  const LookTag(this.text, {super.key, this.icon, this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fill = ref.watch(highlightProvider);
    final on = Scheme.onAccent(fill);
    final tag = Container(
      constraints: BoxConstraints(minHeight: onTap == null ? 0 : 44),
      padding: EdgeInsets.symmetric(
          horizontal: onTap == null ? 9 : 11, vertical: onTap == null ? 4 : 8),
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: const Color(0xFF111111), width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 19, color: on),
            const SizedBox(width: 9),
          ],
          Flexible(
            child: Text(text,
                style: TextStyle(
                    fontSize: 14.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: on)),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 20, color: on),
          ],
        ],
      ),
    );
    if (onTap == null) return tag;
    return Semantics(
      container: true,
      button: true,
      label: text,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusTap(
          onTap: onTap!, ring: context.scheme.tx, radius: 0, child: tag),
    );
  }
}
