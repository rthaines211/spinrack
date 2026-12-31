import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Tells VoiceOver how many a search or a filter found ("14 series"), once
/// nobody has typed for a moment. Shows nothing.
class SayFound extends StatefulWidget {
  /// What is searched and filtered by: when it changes, the count is said.
  final Object what;

  /// How many there are; null while they load.
  final int? count;
  final String one, many;
  const SayFound(
      {super.key,
      required this.what,
      required this.count,
      required this.one,
      required this.many});

  static const pause = Duration(milliseconds: 900);

  @override
  State<SayFound> createState() => _SayFoundState();
}

class _SayFoundState extends State<SayFound> {
  Timer? _timer;

  @override
  void didUpdateWidget(SayFound old) {
    super.didUpdateWidget(old);
    if (old.what != widget.what) _wait(5);
  }

  void _wait(int tries) {
    _timer?.cancel();
    if (!SemanticsBinding.instance.semanticsEnabled) return;
    _timer = Timer(SayFound.pause, () {
      final n = widget.count;
      if (n == null) {
        if (tries > 0) _wait(tries - 1);
        return;
      }
      SemanticsService.sendAnnouncement(
          View.of(context),
          n == 0
              ? 'No ${widget.many} found'
              : '$n ${n == 1 ? widget.one : widget.many}',
          Directionality.of(context));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
