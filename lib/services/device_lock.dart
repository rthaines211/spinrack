import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';

const _channel = MethodChannel('app.comic_reader/lock');

/// Whether series can be locked: iPhone and iPad only (`DeviceLock.swift`).
bool get canLockSeries => !isAndroid && !isMac;

/// Whether comics can be read privately. Not on the Mac, which is a server.
bool get canReadPrivately => !isMac;

/// [DeviceLock.name] where there is no Face ID or Touch ID, as
/// `DeviceLock.swift` says it.
const yourPasscode = 'your passcode';

enum UnlockResult {
  ok,

  /// Cancelled, failed, or taken over by the system: still locked.
  no,

  /// The device has no passcode, so nothing can be asked.
  noPasscode,
}

/// Face ID, Touch ID or the device's passcode, and the picture iOS keeps of
/// the app for the app switcher.
class DeviceLock {
  const DeviceLock();

  /// Asks for Face ID or Touch ID, then for the device's passcode when that
  /// is off, not set up or doesn't work.
  Future<UnlockResult> unlock(String reason) async {
    try {
      return switch (
          await _channel.invokeMethod<String>('authenticate', reason)) {
        'ok' => UnlockResult.ok,
        'noPasscode' => UnlockResult.noPasscode,
        _ => UnlockResult.no,
      };
    } on MissingPluginException {
      return UnlockResult.no;
    } on PlatformException {
      return UnlockResult.no;
    }
  }

  /// "Face ID", "Touch ID", or "your passcode".
  Future<String> name() async {
    try {
      return await _channel.invokeMethod<String>('name') ?? 'Face ID';
    } catch (_) {
      return 'Face ID';
    }
  }

  /// While [on], leaving the app covers it before iOS takes that picture. The
  /// cover stays over the app when it comes back, until [uncover].
  Future<void> coverWhenLeft(bool on) => _tell('coverWhenLeft', on);

  Future<void> uncover() => _tell('uncover');

  Future<void> _tell(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (_) {
      // Tests, or a platform without it.
    }
  }
}

final deviceLockProvider = Provider<DeviceLock>((_) => const DeviceLock());

/// What unlocks this device, for the words on buttons.
final unlockNameProvider = FutureProvider<String>((ref) => canLockSeries
    ? ref.watch(deviceLockProvider).name()
    : Future.value('Face ID'));
