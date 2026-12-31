import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Whether the Mac's Reduce Motion setting is on. Flutter's Mac engine leaves
/// `AccessibilityFeatures` empty, so `MainFlutterWindow.swift` says it.
final macReduceMotion = ValueNotifier(false);

/// Asks for [macReduceMotion] and follows it. Await it before the first frame:
/// the opening picture looks only once.
Future<void> followMacReduceMotion() async {
  const channel = MethodChannel('app.spinrack/window');
  channel.setMethodCallHandler((call) async {
    if (call.method == 'reduceMotion') {
      macReduceMotion.value = call.arguments == true;
    }
  });
  try {
    macReduceMotion.value =
        await channel.invokeMethod<bool>('reduceMotion') ?? false;
  } catch (_) {
    // An older window doesn't know: everything moves, as before.
  }
}

/// Makes iOS's and the Mac's Reduce Motion read as [MediaQueryData.disableAnimations], the
/// flag every animation here checks. Flutter only sets that one on Android and
/// reports iOS's setting as `AccessibilityFeatures.reduceMotion`, which
/// MediaQuery leaves out. The Mac's comes from [macReduceMotion].
class ReduceMotion extends StatefulWidget {
  final Widget child;

  const ReduceMotion({super.key, required this.child});

  @override
  State<ReduceMotion> createState() => _ReduceMotionState();
}

class _ReduceMotionState extends State<ReduceMotion>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    macReduceMotion.addListener(didChangeAccessibilityFeatures);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    macReduceMotion.removeListener(didChangeAccessibilityFeatures);
    super.dispose();
  }

  // MediaQuery's own data doesn't change with reduceMotion, so it won't rebuild us.
  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final reduce = macReduceMotion.value ||
        View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;
    return MediaQuery(
      data: media.copyWith(disableAnimations: media.disableAnimations || reduce),
      child: widget.child,
    );
  }
}
