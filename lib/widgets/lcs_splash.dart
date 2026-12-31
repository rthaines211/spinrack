import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/comic_style.dart';
import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import 'lcs_mark.dart';

/// LCS's opening picture: its house and name, for a moment, then a fade. The
/// window is built under it from the first frame, so it never delays anything.
/// Left out with Reduce Motion.
class LcsSplash extends ConsumerStatefulWidget {
  final Widget child;

  /// Total run, with the fade.
  static const duration = Duration(milliseconds: 700);

  const LcsSplash({super.key, required this.child});

  @override
  ConsumerState<LcsSplash> createState() => _LcsSplashState();
}

class _LcsSplashState extends ConsumerState<LcsSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _run;
  late final _shown = Tween(begin: 1.0, end: 0.0)
      .animate(CurvedAnimation(parent: _run, curve: const Interval(0.6, 1)));
  bool _done = false, _started = false;

  @override
  void initState() {
    super.initState();
    _run = AnimationController(vsync: this, duration: LcsSplash.duration)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) setState(() => _done = true);
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _done = true;
    } else {
      _run.forward();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    // Always a Stack with the child first, or the Navigator would be built anew.
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!_done)
          IgnorePointer(
            child: FadeTransition(
              opacity: _shown,
              child: ColoredBox(
                color: context.scheme.bg,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    LcsMark(size: 132, color: c.tx, door: c.accent),
                    const SizedBox(height: 12),
                    Text(
                      wordmarkText,
                      style: AppTheme.wordmarkStyle(
                              ComicTokens.watch(ref, context, c.accent),
                              fontSize: 40)
                          .copyWith(
                              color: c.tx, decoration: TextDecoration.none),
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
