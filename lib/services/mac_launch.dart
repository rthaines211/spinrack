import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/mac_first_run_provider.dart';

const _window = MethodChannel('app.spinrack/window');

/// Tells the window (`LaunchClock.swift`) when the page's code runs, so that
/// helper.log says where the time of a slow start went.
void sayMacLaunched() =>
    _window.invokeMethod<void>('launched').catchError((Object _) {});

/// Runs [then] once the first page is on screen and takes clicks: the page after
/// the server's first status (`macFirstRunProvider`), which lies under LCS's
/// opening picture for the picture's last moment.
void whenMacUsable(ProviderContainer container, void Function() then) {
  late final ProviderSubscription<bool?> sub;
  var told = false;
  sub = container.listen(macFirstRunProvider, (_, first) {
    if (first == null || told) return;
    told = true;
    WidgetsBinding.instance.endOfFrame.then((_) {
      sub.close();
      _window.invokeMethod<void>('usable').catchError((Object _) {});
      then();
    });
  }, fireImmediately: true);
}
