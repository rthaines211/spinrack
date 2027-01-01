import 'dart:async';

import 'package:flutter/cupertino.dart'
    show CupertinoPageTransition, CupertinoRouteTransitionMixin;
import 'package:flutter/material.dart';

import '../config/scheme.dart';

/// How look D moves. Short, on what the finger just touched, and never in the
/// way: nothing here waits before something can be tapped. With Reduce Motion
/// ([lookStill]) things change at once. The reader's page turns are its own
/// setting.

/// A press, a color, a tick.
const lookQuick = Duration(milliseconds: 130);

/// Something that moves or takes another's place.
const lookMove = Duration(milliseconds: 220);

const lookCurve = Curves.easeOutCubic;

/// Reduce Motion is on (`ReduceMotion` feeds iOS's setting in).
bool lookStill(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// [time], or no time at all with Reduce Motion.
Duration lookTime(BuildContext context, Duration time) =>
    lookStill(context) ? Duration.zero : time;

/// A page slides in over the last one with its ink edge leading, a little
/// quicker than iOS does it. Swiping back works as everywhere on iOS.
///
/// What Flutter's CupertinoPageTransitionsBuilder does, without naming it:
/// Flutter 3.50 moved it from material.dart to cupertino.dart.
class LookPageTransitions extends PageTransitionsBuilder {
  const LookPageTransitions();

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      CupertinoPageTransition.delegatedTransition;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 380);

  @override
  Widget buildTransitions<T>(
          PageRoute<T> route,
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget child) =>
      CupertinoRouteTransitionMixin.buildPageTransitions(
          route,
          context,
          animation,
          secondaryAnimation,
          Stack(
            fit: StackFit.passthrough,
            children: [
              child,
              if (!route.fullscreenDialog)
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  bottom: 0,
                  width: 3,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: animation,
                      builder: (context, _) => animation.isCompleted ||
                              animation.isDismissed
                          ? const SizedBox.shrink()
                          : ColoredBox(color: context.scheme.ink),
                    ),
                  ),
                ),
            ],
          ));
}

/// Brings [child] in once, when it is first built: it fades in while it moves
/// from [from] (in points) and grows from [scale]. [play] is read once.
class LookEnter extends StatefulWidget {
  final Offset from;
  final double scale;
  final Duration delay, time;
  final bool play;
  final Widget child;

  const LookEnter(
      {super.key,
      this.from = Offset.zero,
      this.scale = 1,
      this.delay = Duration.zero,
      this.time = lookMove,
      this.play = true,
      required this.child});

  @override
  State<LookEnter> createState() => _LookEnterState();
}

class _LookEnterState extends State<LookEnter>
    with SingleTickerProviderStateMixin {
  late final _c =
      AnimationController(vsync: this, duration: widget.time, value: 1);
  late final _in = CurvedAnimation(parent: _c, curve: lookCurve);
  Timer? _wait;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.play || lookStill(context)) return;
    _c.value = 0;
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _wait = Timer(widget.delay, () => mounted ? _c.forward() : null);
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _in.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _in,
        child: AnimatedBuilder(
          animation: _in,
          child: widget.child,
          builder: (context, child) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.translationValues(
                widget.from.dx * (1 - _in.value),
                widget.from.dy * (1 - _in.value),
                0)
              ..scaleByDouble(
                  widget.scale + (1 - widget.scale) * _in.value,
                  widget.scale + (1 - widget.scale) * _in.value,
                  1,
                  1),
            child: child,
          ),
        ),
      );
}

/// Keeps every tab's state like an [IndexedStack]; the one opened slides in a
/// touch from the side it is on.
class LookTabs extends StatefulWidget {
  final int index;

  /// Along the tabs: across for a bar, down for a rail.
  final Axis axis;
  final List<Widget> children;

  const LookTabs(
      {super.key,
      required this.index,
      this.axis = Axis.horizontal,
      required this.children});

  @override
  State<LookTabs> createState() => _LookTabsState();
}

class _LookTabsState extends State<LookTabs>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 180), value: 1);
  late final _in = CurvedAnimation(parent: _c, curve: lookCurve);
  double _side = 0;

  @override
  void didUpdateWidget(LookTabs old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index || lookStill(context)) return;
    _side = widget.index > old.index ? 1 : -1;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _in.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        // Not from nothing: the page before is gone at once, and an empty
        // screen between them would read as a flash.
        opacity: Tween(begin: .3, end: 1.0).animate(_in),
        child: AnimatedBuilder(
          animation: _in,
          child: IndexedStack(
            index: widget.index,
            children: [
              // A cover in a tab that isn't showing must not fly anywhere.
              for (final (i, child) in widget.children.indexed)
                HeroMode(enabled: i == widget.index, child: child),
            ],
          ),
          builder: (context, child) {
            final by = 18 * _side * (1 - _in.value);
            return Transform.translate(
                offset: widget.axis == Axis.horizontal
                    ? Offset(by, 0)
                    : Offset(0, by),
                child: child);
          },
        ),
      );
}

/// A cover or card that gives under the finger. It keeps its own semantics
/// where it is used.
class LookPress extends StatefulWidget {
  final VoidCallback? onTap, onLongPress;
  final double scale;
  final Widget child;

  const LookPress(
      {super.key,
      required this.onTap,
      this.onLongPress,
      this.scale = .965,
      required this.child});

  @override
  State<LookPress> createState() => _LookPressState();
}

class _LookPressState extends State<LookPress> {
  bool _down = false;

  void _set(bool down) {
    if (mounted && _down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down && !lookStill(context) ? widget.scale : 1,
          duration: lookTime(context, lookQuick),
          curve: lookCurve,
          child: widget.child,
        ),
      );
}

/// Swaps [child] for the next one (give each its own key) with a small pop.
class LookPop extends StatelessWidget {
  final Widget child;
  const LookPop({super.key, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: lookTime(context, lookMove),
        reverseDuration: lookTime(context, lookQuick),
        switchInCurve: Curves.easeOutBack,
        switchOutCurve: Curves.easeOut,
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: child,
      );
}

/// Breathes while something loads.
class LookPulse extends StatefulWidget {
  final Widget child;
  const LookPulse({super.key, required this.child});

  @override
  State<LookPulse> createState() => _LookPulseState();
}

class _LookPulseState extends State<LookPulse>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (lookStill(context)) {
      _c
        ..stop()
        ..value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 1.0, end: .4)
            .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: widget.child,
      );
}

/// A cover that flies from the Library into its series' page and back. Both
/// ends use it with the same [seriesId]; the picture in the air is always the
/// Library's, which is loaded already.
class LookSeriesHero extends StatelessWidget {
  final String seriesId;

  /// The page's end. The cut it lands under: how far its right edge
  /// ([Axis.horizontal]) or bottom ([Axis.vertical]) leans. Null in the
  /// Library.
  final ({Axis axis, double cut, double overlap})? landing;
  final Widget child;

  const LookSeriesHero(
      {super.key, required this.seriesId, this.landing, required this.child});

  @override
  Widget build(BuildContext context) => Hero(
        tag: 'cover-series-$seriesId',
        transitionOnUserGestures: true,
        flightShuttleBuilder: _shuttle,
        child: Material(type: MaterialType.transparency, child: child),
      );

  static Widget _shuttle(
      BuildContext context,
      Animation<double> animation,
      HeroFlightDirection direction,
      BuildContext from,
      BuildContext to) {
    final push = direction == HeroFlightDirection.push;
    final tile = (push ? from : to).widget as Hero;
    final page = (push ? to : from)
        .findAncestorWidgetOfExactType<LookSeriesHero>()
        ?.landing;
    if (page == null) return tile.child;
    return AnimatedBuilder(
      animation: animation,
      child: tile.child,
      builder: (context, child) =>
          ClipPath(clipper: _Landing(page, animation.value), child: child),
    );
  }
}

class _Landing extends CustomClipper<Path> {
  final ({Axis axis, double cut, double overlap}) page;
  final double t;
  const _Landing(this.page, this.t);

  @override
  Path getClip(Size size) {
    final near = page.overlap * t, far = (page.overlap + page.cut) * t;
    return page.axis == Axis.horizontal
        ? (Path()
          ..lineTo(size.width - near, 0)
          ..lineTo(size.width - far, size.height)
          ..lineTo(0, size.height)
          ..close())
        : (Path()
          ..lineTo(size.width, 0)
          ..lineTo(size.width, size.height - far)
          ..lineTo(0, size.height - near)
          ..close());
  }

  @override
  bool shouldReclip(_Landing old) => old.t != t || old.page != page;
}
