import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/mac_window.dart';

/// Whether the Mac's Reduce Motion setting is on. Flutter's Mac engine leaves
/// `AccessibilityFeatures` empty, so `MainFlutterWindow.swift` says it.
final macReduceMotion = ValueNotifier(false);

/// Whether the Mac's Increase Contrast setting is on, which Flutter's Mac
/// engine doesn't say either. `macIncreaseContrastProvider` reads it.
final macIncreaseContrast = ValueNotifier(false);

/// Runs when the window has been closed; LCS goes on in the menu bar.
void Function()? onMacWindowClosed;

/// Asks for [macReduceMotion] and [macIncreaseContrast] and follows them, and
/// [macWindowSeen]. Await it before the first frame:
/// the opening picture looks only once.
Future<void> followMacDisplay() async {
  const channel = MethodChannel('app.spinrack/window');
  channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'reduceMotion':
        macReduceMotion.value = call.arguments == true;
      case 'increaseContrast':
        macIncreaseContrast.value = call.arguments == true;
      case 'windowClosed':
        onMacWindowClosed?.call();
      case 'visible':
        macWindowSeen.value = call.arguments == true;
    }
  });
  Future<bool> ask(String setting) async {
    try {
      return await channel.invokeMethod<bool>(setting) ?? false;
    } catch (_) {
      return false; // the window doesn't know: as if it were off
    }
  }

  final contrast = ask('increaseContrast');
  macReduceMotion.value = await ask('reduceMotion');
  macIncreaseContrast.value = await contrast;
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
