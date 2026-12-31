import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/models/scan_status.dart';

void main() {
  test('scan status treats pipeline_running as busy', () {
    final s = ScanStatus.fromJson({'is_scanning': false, 'pipeline_running': true});
    expect(s.isScanning, false);
    expect(s.pipelineRunning, true);
    expect(s.isBusy, true);
    expect(ScanStatus.fromJson({}).isBusy, false);
  });

  test('reads why a scan failed and what was repaired', () {
    final s = ScanStatus.fromJson({
      'last_scan_error': "LCS can't read /x.",
      'notices': [
        {'id': 'a', 'kind': 'library', 'title': 'T', 'text': 'B'}
      ],
    });
    expect(s.notices.single.restartMends, false);
    final damaged = ScanStatus.fromJson({
      'notices': [
        {'id': 0, 'kind': 'library_damage_found', 'title': 'T', 'text': 'B'}
      ],
    });
    expect((damaged.notices.single.id, damaged.notices.single.restartMends),
        ('0', true));
    expect(s.lastScanError, "LCS can't read /x.");
    expect((s.notices.single.id, s.notices.single.title, s.notices.single.text),
        ('a', 'T', 'B'));
    // An older server says neither.
    final old = ScanStatus.fromJson(const {});
    expect(old.lastScanError, isEmpty);
    expect(old.notices, isEmpty);
    expect(ScanStatus.fromJson(const {'notices': null}).notices, isEmpty);
  });
}
