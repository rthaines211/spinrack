import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import 'lcs_mark.dart';
import 'shop_parts.dart';
import 'spinrack_mark.dart';

/// How far setup is: "Step 2 of 4" and a bar with as many parts.
class FirstRunProgress extends ConsumerWidget {
  final int step, steps;
  const FirstRunProgress({super.key, required this.step, required this.steps});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text('Step $step of $steps',
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w600, color: c.t2)),
      const SizedBox(width: 10),
      for (var i = 1; i <= steps; i++)
        Container(
          width: 22,
          height: 6,
          margin: const EdgeInsets.only(left: 3),
          decoration: BoxDecoration(
            color: i <= step ? c.accent : c.well,
            border: Border.all(color: i <= step ? c.accent : c.buttonBorder),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
    ]);
  }
}

/// A button at the foot of a [FirstRunPage]. Null [onPressed] dims it.
typedef FirstRunAction = ({String label, VoidCallback? onPressed});

/// One page of setup: a heading, a line that VoiceOver hears change, [body],
/// and the buttons at the foot. Return presses the [main] one while nothing
/// else has the keyboard.
class FirstRunPage extends ConsumerStatefulWidget {
  /// Said when the page opens, before the title: "Step 2 of 4".
  final String? place;
  final String title, line;

  /// What VoiceOver hears of [line], where that changes too often to be read
  /// out each time.
  final String? spoken;
  final Widget body;

  /// Whether [body] scrolls by itself. Else the page does that.
  final bool scrolls;

  /// Between the body and the buttons, always in sight.
  final Widget? foot;

  /// Beside the buttons: why [main] is dimmed, say.
  final String? note;
  final FirstRunAction main;
  final FirstRunAction? other;
  final VoidCallback? onBack;
  const FirstRunPage({
    super.key,
    this.place,
    required this.title,
    required this.line,
    this.spoken,
    required this.body,
    this.scrolls = false,
    this.foot,
    this.note,
    required this.main,
    this.other,
    this.onBack,
  });

  @override
  ConsumerState<FirstRunPage> createState() => _FirstRunPageState();
}

class _FirstRunPageState extends ConsumerState<FirstRunPage> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !SemanticsBinding.instance.semanticsEnabled) return;
      SemanticsService.sendAnnouncement(
          View.of(context),
          [?widget.place, widget.title].join('. '),
          Directionality.of(context));
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// A button or a field with the keyboard keeps its Return; without one the
  /// focus is a scope's. Only a fresh press, or one that is held would run
  /// through the pages.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent ||
        (e.logicalKey != LogicalKeyboardKey.enter &&
            e.logicalKey != LogicalKeyboardKey.numpadEnter)) {
      return false;
    }
    final focus = FocusManager.instance.primaryFocus;
    if (focus != null && focus is! FocusScopeNode) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final go = widget.main.onPressed;
    if (go == null) return false;
    go();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final w = widget;
    final back = w.onBack == null
        ? null
        : TextButton(onPressed: w.onBack, child: const Text('Back'));
    final go = Row(mainAxisSize: MainAxisSize.min, children: [
      if (w.other case final other?) ...[
        TextButton(onPressed: other.onPressed, child: Text(other.label)),
        const SizedBox(width: 8),
      ],
      FilledButton(onPressed: w.main.onPressed, child: Text(w.main.label)),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ShopHeading(w.title, size: 27),
      const SizedBox(height: 7),
      Semantics(
        liveRegion: true,
        label: w.spoken ?? w.line,
        excludeSemantics: true,
        child: Text(w.line,
            style: TextStyle(fontSize: 14, height: 1.4, color: c.t2)),
      ),
      const SizedBox(height: 16),
      Expanded(
          child: w.scrolls
              ? w.body
              : SingleChildScrollView(
                  child: SizedBox(width: double.infinity, child: w.body))),
      const SizedBox(height: 12),
      if (w.foot case final foot?) ...[foot, const SizedBox(height: 10)],
      // Without a note the buttons may take a second line, for large text.
      if (w.note case final note?)
        Row(children: [
          ?back,
          if (back != null) const SizedBox(width: 14),
          Expanded(
            child: Text(note,
                style: TextStyle(fontSize: 13, height: 1.35, color: c.t2)),
          ),
          const SizedBox(width: 14),
          go,
        ])
      else
        Wrap(
            alignment: back == null
                ? WrapAlignment.end
                : WrapAlignment.spaceBetween,
            runSpacing: 8,
            children: [?back, go]),
    ]);
  }
}

/// Another way to go on, on a card: what it is for, and its button.
class FirstRunWay extends ConsumerWidget {
  final IconData icon;
  final String title, line, label;
  final VoidCallback? onPressed;

  /// How it went.
  final String? said;
  const FirstRunWay(
      {super.key,
      required this.icon,
      required this.title,
      required this.line,
      required this.label,
      required this.onPressed,
      this.said});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 12, height: 1.35, color: c.t2);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        SizedBox(width: 34, child: Icon(icon, size: 22, color: c.accent)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
            const SizedBox(height: 1),
            Text(line, style: quiet),
            if (said case final said?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Semantics(liveRegion: true, child: Text(said, style: quiet)),
              ),
          ]),
        ),
        const SizedBox(width: 12),
        ShopButton(label, onPressed: onPressed),
      ]),
    );
  }
}

/// What LCS does, drawn: comics on a Mac go through the air to an iPad.
class FirstRunPicture extends ConsumerWidget {
  const FirstRunPicture({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    Widget caption(String text) => Expanded(
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
        );
    return ShopCard(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
      child: Semantics(
        image: true,
        label: 'Your comics are on this Mac, LCS sends them over your Wi-Fi, '
            'and SpinRack shows them on your iPad or iPhone.',
        excludeSemantics: true,
        child: Column(children: [
          SizedBox(
            height: 210,
            child: FittedBox(
              child: SizedBox(
                width: 560,
                height: 210,
                child: Stack(children: [
                  Positioned.fill(child: CustomPaint(painter: _Picture(c))),
                  const Positioned(
                      left: 100,
                      top: 142,
                      child: LcsMark(
                          size: 26, background: Color(0xFF1B1720), radius: 6)),
                  const Positioned(
                      left: 466, top: 26, child: SpinRackMark.icon(size: 24)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            caption('LCS on this Mac'),
            caption('Your own Wi-Fi'),
            caption('SpinRack on your iPad or iPhone'),
          ]),
        ]),
      ),
    );
  }
}

class _Picture extends CustomPainter {
  final ShopColors c;
  _Picture(this.c);

  static const _covers = [
    Color(0xFFE4572E), Color(0xFF2E86AB), Color(0xFFF3A712), //
    Color(0xFF5C8D3A), Color(0xFF7A4E9E), Color(0xFFD1495B),
  ];

  void _cover(Canvas canvas, Rect r, Color color) {
    canvas.drawRect(r, Paint()..color = color);
    final light = Paint()..color = const Color(0xE6FFFFFF);
    canvas.drawRect(
        Rect.fromLTWH(r.left + r.width * .12, r.top + r.height * .09,
            r.width * .76, r.height * .14),
        light);
    canvas.drawCircle(Offset(r.center.dx, r.top + r.height * .6),
        r.width * .24, light);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final body = Paint()..color = c.dark ? const Color(0xFF8D829A) : const Color(0xFF3B3440);
    final screen = Paint()..color = c.dark ? const Color(0xFF191520) : const Color(0xFFFFFDF7);
    RRect box(double l, double t, double w, double h, double r) =>
        RRect.fromRectAndRadius(Rect.fromLTWH(l, t, w, h), Radius.circular(r));

    // The Mac: a screen with a shelf of comics, on its keyboard.
    canvas.drawRRect(box(12, 18, 202, 160, 10), body);
    canvas.drawRRect(box(20, 26, 186, 144, 4), screen);
    for (var i = 0; i < 4; i++) {
      _cover(canvas, Rect.fromLTWH(33 + i * 42.0, 48, 34, 51), _covers[i]);
    }
    canvas.drawRect(const Rect.fromLTWH(28, 99, 170, 6), Paint()..color = c.plank);
    canvas.drawRRect(box(0, 178, 226, 11, 5), body);

    // Waves, stronger towards the iPad.
    const from = Offset(236, 104);
    for (var i = 0; i < 5; i++) {
      canvas.drawArc(
          Rect.fromCircle(center: from, radius: 26 + i * 27),
          -math.pi / 5,
          math.pi * 2 / 5,
          false,
          Paint()
            ..color = c.accent.withValues(alpha: 1 - i * .13)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 7);
    }

    // The iPad, with a comic open.
    canvas.drawRRect(box(412, 8, 142, 192, 13), body);
    canvas.drawRRect(box(421, 17, 124, 174, 5), screen);
    const page = Rect.fromLTWH(430, 58, 106, 124);
    final gutter = <Rect>[
      Rect.fromLTWH(page.left, page.top, 106, 50),
      Rect.fromLTWH(page.left, page.top + 55, 48, 69),
      Rect.fromLTWH(page.left + 53, page.top + 55, 53, 69),
    ];
    for (final (i, r) in gutter.indexed) {
      canvas.drawRect(r, Paint()..color = _covers[i]);
      canvas.drawRect(
          r,
          Paint()
            ..color = const Color(0xFF16130F)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
    canvas.drawOval(Rect.fromLTWH(page.left + 10, page.top + 8, 50, 22),
        Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_Picture old) => old.c != c;
}
