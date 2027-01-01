import 'dart:io';

import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scan_status_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  bool away = false;
  ScanStatus status = const ScanStatus(isScanning: true);
  @override
  Future<bool> refreshLibrary() async =>
      away ? throw const SocketException('no') : true;
  @override
  Future<ScanStatus> getScanStatus() async =>
      away ? throw const SocketException('no') : status;
}

void main() {
  void run(void Function(FakeAsync, _Api, ProviderContainer) body) {
    fakeAsync((async) {
      final api = _Api();
      final c = ProviderContainer(
          overrides: [apiClientProvider.overrideWithValue(api)]);
      c.listen(scanStatusProvider, (_, _) {});
      body(async, api, c);
      c.dispose();
      async.flushTimers(timeout: const Duration(hours: 2));
    });
  }

  ScanPhase phase(ProviderContainer c) => c.read(scanStatusProvider).phase;

  test('a missed check while the server restarts is no failed scan', () {
    run((async, api, c) {
      c.read(scanStatusProvider.notifier).startScan();
      async.elapse(const Duration(seconds: 4));
      api.away = true;
      async.elapse(const Duration(minutes: 1));
      expect(phase(c), ScanPhase.scanning);
      api
        ..away = false
        ..status = const ScanStatus();
      async.elapse(const Duration(seconds: 3));
      expect(phase(c), ScanPhase.done);
    });
  });

  test("Couldn't scan goes once the server answers again", () {
    run((async, api, c) {
      api.away = true;
      c.read(scanStatusProvider.notifier).startScan();
      async.elapse(const Duration(seconds: 30));
      expect(phase(c), ScanPhase.error);
      api
        ..away = false
        ..status = const ScanStatus();
      async.elapse(const Duration(seconds: 10));
      expect(phase(c), ScanPhase.idle);
    });
  });

  test('a server that stays away ends in an error, and the asking ends', () {
    run((async, api, c) {
      c.read(scanStatusProvider.notifier).startScan();
      async.elapse(const Duration(seconds: 1));
      api.away = true;
      async.elapse(const Duration(minutes: 4));
      expect(phase(c), ScanPhase.error);
      async.elapse(const Duration(minutes: 11));
      expect(async.pendingTimers, isEmpty);
    });
  });
}
