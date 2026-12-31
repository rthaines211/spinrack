import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Back and forward as in Safari: two fingers sideways on the trackpad, and the
/// side buttons of a mouse. Finder's rule for the fingers: what they push to the
/// right is the page before.
///
/// Whether two fingers may, or three do it, is set in System Settings, which
/// `MainFlutterWindow.swift` asks. Two fingers that scroll something sideways do
/// only that.
class SwipeBack extends StatefulWidget {
  final VoidCallback onBack, onForward;
  final Widget child;
  const SwipeBack(
      {super.key,
      required this.onBack,
      required this.onForward,
      required this.child});

  static const channel = MethodChannel('app.spinrack/swipe');

  /// How far the fingers go before it counts.
  static const far = 110.0;

  @override
  State<SwipeBack> createState() => _SwipeBackState();
}

class _SwipeBackState extends State<SwipeBack> {
  /// The gesture being followed; null once it did something or is another kind.
  int? _fingers;

  @override
  void initState() {
    super.initState();
    // Three fingers, which macOS tells of as one event.
    SwipeBack.channel.setMethodCallHandler((call) async {
      if (call.method == 'swiped') _go(back: call.arguments == 'back');
    });
  }

  @override
  void dispose() {
    SwipeBack.channel.setMethodCallHandler(null);
    super.dispose();
  }

  void _go({required bool back}) => (back ? widget.onBack : widget.onForward)();

  Future<void> _start(int pointer) async {
    _fingers = pointer;
    bool may;
    try {
      may = await SwipeBack.channel.invokeMethod<bool>('twoFingers') ?? false;
    } catch (_) {
      may = false;
    }
    if (!may && _fingers == pointer) _fingers = null;
  }

  void _move(PointerPanZoomUpdateEvent e) {
    if (_fingers != e.pointer) return;
    if ((e.scale - 1).abs() > 0.05 || e.pan.dy.abs() > SwipeBack.far / 2) {
      _fingers = null; // a pinch, or up and down
    } else if (e.pan.dx.abs() >= SwipeBack.far) {
      _fingers = null;
      _go(back: e.pan.dx > 0);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerPanZoomStart: (e) => _start(e.pointer),
        onPointerPanZoomUpdate: _move,
        onPointerPanZoomEnd: (_) => _fingers = null,
        onPointerDown: (e) {
          if (e.buttons == kBackMouseButton) _go(back: true);
          if (e.buttons == kForwardMouseButton) _go(back: false);
        },
        child: NotificationListener<ScrollStartNotification>(
          onNotification: (n) {
            if (n.metrics.axis == Axis.horizontal) _fingers = null;
            return false;
          },
          child: widget.child,
        ),
      );
}
