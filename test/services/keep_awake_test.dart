import 'package:comic_reader_app/services/keep_awake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
// ignore: depend_on_referenced_packages
import 'package:wakelock_plus_platform_interface/wakelock_plus_platform_interface.dart';

class FakeWakelock extends WakelockPlusPlatformInterface {
  bool on = false;

  @override
  bool get isMock => true;
  @override
  Future<void> toggle({required bool enable}) async => on = enable;
  @override
  Future<bool> get enabled async => on;
}

void main() {
  test('the screen may sleep once neither the reader nor an import holds it',
      () {
    final lock = FakeWakelock();
    wakelockPlusPlatformInstance = lock;
    KeepAwake.hold(KeepAwake.reader);
    KeepAwake.hold(KeepAwake.import);
    KeepAwake.hold(KeepAwake.reader); // asked again on a setting change
    expect(lock.on, true);
    KeepAwake.release(KeepAwake.reader);
    expect(lock.on, true, reason: 'the import still runs');
    KeepAwake.release(KeepAwake.import);
    expect(lock.on, false);
  });
}
