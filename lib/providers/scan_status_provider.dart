import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/scan_status.dart';
import '../services/api_client.dart';
import 'providers.dart';

enum ScanPhase { idle, scanning, done, error }

class ScanStatusState {
  final ScanPhase phase;
  final ScanStatus status;
  final String? errorMessage;

  const ScanStatusState({
    this.phase = ScanPhase.idle,
    this.status = const ScanStatus(),
    this.errorMessage,
  });

  ScanStatusState copyWith({
    ScanPhase? phase,
    ScanStatus? status,
    String? errorMessage,
  }) {
    return ScanStatusState(
      phase: phase ?? this.phase,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class ScanStatusNotifier extends Notifier<ScanStatusState> {
  Timer? _pollTimer;
  Timer? _retryTimer;

  /// Checks in a row without an answer. A server that starts again, or a
  /// device that lost its Wi-Fi for a moment, isn't a failed scan.
  int _misses = 0;
  static const _mostMisses = 90; // 3 minutes

  @override
  ScanStatusState build() {
    ref.onDispose(() {
      _pollTimer?.cancel();
      _retryTimer?.cancel();
    });
    return const ScanStatusState();
  }

  Future<void> startScan() async {
    final client = ref.read(apiClientProvider);

    try {
      final started = await client.refreshLibrary();
      if (!started) {
        // Already running — start polling to pick up existing scan
        state = state.copyWith(phase: ScanPhase.scanning);
        _startPolling();
        return;
      }
      state = state.copyWith(phase: ScanPhase.scanning);
      _startPolling();
    } catch (e) {
      state = state.copyWith(
        phase: ScanPhase.error,
        errorMessage: e.toString(),
      );
      if (e is! ApiException) _waitForAnswer();
    }
  }

  /// Ends the scan that runs; what it found stays. False when there was none
  /// left to end. The next poll says how it went.
  Future<bool> stopScan() async {
    final stopped = await ref.read(apiClientProvider).stopScan();
    if (ref.mounted) _startPolling();
    return stopped;
  }

  /// After "Couldn't scan": the message goes once the server answers again.
  void _waitForAnswer([int tries = 0]) {
    _retryTimer?.cancel();
    if (tries >= 60) return; // 10 minutes
    _retryTimer = Timer(const Duration(seconds: 10), () async {
      final answered = await _checkBusy();
      if (!ref.mounted || state.phase != ScanPhase.error) return;
      answered ? state = const ScanStatusState() : _waitForAnswer(tries + 1);
    });
  }

  /// One poll; if the server is busy (e.g. its first scan), keep polling and
  /// ScanBanner syncs the mirror on done. Idle stays idle. A failed check
  /// (server still starting, flaky network) retries once, 5s later.
  Future<void> watchIfBusy() async {
    _retryTimer?.cancel();
    if (!await _checkBusy()) {
      _retryTimer = Timer(const Duration(seconds: 5), () => _checkBusy());
    }
  }

  /// False when the status request failed.
  Future<bool> _checkBusy() async {
    try {
      final status = await ref.read(apiClientProvider).getScanStatus();
      if (status.isBusy) {
        state = state.copyWith(phase: ScanPhase.scanning, status: status);
        _startPolling();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _startPolling() {
    _misses = 0;
    _retryTimer?.cancel();
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    _poll();
  }

  Future<void> _poll() async {
    try {
      final client = ref.read(apiClientProvider);
      final status = await client.getScanStatus();
      if (!ref.mounted) return;
      _misses = 0;

      if (status.isBusy) {
        state = state.copyWith(
          phase: ScanPhase.scanning,
          status: status,
        );
      } else {
        _pollTimer?.cancel();
        final failed = status.lastScanError.isNotEmpty;
        state = state.copyWith(
          phase: failed ? ScanPhase.error : ScanPhase.done,
          status: status,
          errorMessage: failed ? 'Scan failed. ${status.lastScanError}' : null,
        );
      }
    } catch (e) {
      if (!ref.mounted || ++_misses < _mostMisses) return;
      _pollTimer?.cancel();
      _waitForAnswer();
      state = state.copyWith(
        phase: ScanPhase.error,
        errorMessage: e.toString(),
      );
    }
  }

  void dismiss() {
    _pollTimer?.cancel();
    _retryTimer?.cancel();
    state = const ScanStatusState();
  }
}

final scanStatusProvider =
    NotifierProvider<ScanStatusNotifier, ScanStatusState>(
        ScanStatusNotifier.new);
