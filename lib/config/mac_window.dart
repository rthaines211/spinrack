import 'package:flutter/foundation.dart';

/// Whether LCS's window can be seen on the Mac: false while it's closed, in the
/// Dock, covered or on another desktop. Flutter's own lifecycle is about the
/// whole app, which the menu bar item keeps visible. `MainFlutterWindow.swift`
/// says it. What asks the server by a clock waits while this is false.
final macWindowSeen = ValueNotifier(true);
