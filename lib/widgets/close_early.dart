import 'dart:async';

import 'package:flutter/material.dart';

import '../config/platform.dart';
import 'look_reader.dart';

/// The way out while a comic is still opening: before its first page there
/// are no bars, no edge swipe and, on iOS, no back button. It waits a moment,
/// so a comic that opens at once shows no flash of it. Not on the Mac.
class CloseEarly extends StatefulWidget {
  const CloseEarly({super.key});

  static const delay = Duration(milliseconds: 600);

  @override
  State<CloseEarly> createState() => _CloseEarlyState();
}

class _CloseEarlyState extends State<CloseEarly> {
  bool _show = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(CloseEarly.delay, () => setState(() => _show = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !_show || isMac
      ? const SizedBox.shrink()
      : SafeArea(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: LookChromeBox(
                child: Material(
                  type: MaterialType.transparency,
                  child: IconButton(
                    key: const Key('reader.closeEarly'),
                    tooltip: 'Close',
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: const Icon(Icons.close, color: Colors.white),
                    // Nothing was read, so there is no progress to save.
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
          ),
        );
}
