import 'package:comic_reader_app/config/string_utils.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/models/seen_device.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('thousands', () {
    expect([0, 999, 1700, 1234567].map(thousands),
        ['0', '999', '1,700', '1,234,567']);
  });

  test('a path is shortened in the middle, and keeps its end', () {
    String at(int most, String path) => shortPath(path, (s) => s.length <= most);
    const path = '/Volumes/NAS/Media/Books/Comics';
    expect(at(40, path), path);
    expect(at(30, path), '/Volumes/…/Media/Books/Comics');
    expect(at(24, path), '/Volumes/…/Books/Comics');
    expect(at(18, path), '/Volumes/…/Comics');
    expect(at(5, path), '…/Comics');
    expect(at(2, '/Comics'), '/Comics');
  });

  test('what an older LCS leaves out stays unknown', () {
    final old = ScanStatus.fromJson(const {});
    expect((old.saysNext, old.nextScanAt, old.stopped, old.folderScan),
        (false, null, false, null));
    final s = ScanStatus.fromJson(const {
      'next_scan_at': null,
      'stopped': true,
      'folder_scan': {'path': '/a', 'running': true, 'new_issues': 2},
    });
    expect((s.saysNext, s.nextScanAt, s.stopped), (true, null, true));
    expect((s.folderScan!.path, s.folderScan!.running, s.folderScan!.newIssues),
        ('/a', true, 2));

    final mac = MacServerStatus.fromMap({
      'folders': [
        {'path': '/a'},
        {'path': '/b', 'offlineSince': 1000, 'lastSeen': 500},
      ]
    });
    expect((mac.macName, mac.slowStart, mac.portApp, mac.notifyNewDevices),
        ('', null, null, true));
    expect(mac.folders[0].offlineSince, isNull);
    expect(mac.folders[1].offlineSince!.millisecondsSinceEpoch, 1000);
    expect(mac.folders[1].lastSeen!.millisecondsSinceEpoch, 500);
  });

  test('a device with what it read last', () {
    final d = SeenDevice.fromJson(const {
      'id': 'a',
      'name': 'iPad',
      'user_agent': 'Dart/3',
      'last_seen': '2026-12-31T10:00:00Z',
      'read': {
        'comic_id': 'c',
        'title': 'Saga #12',
        'page': 3,
        'total': 20,
        'reading': true,
        'at': '2026-12-31T09:58:00Z'
      },
    });
    expect((d.read!.title, d.read!.reading), ('Saga #12', true));
    expect(d.withRead(null).read, isNull);
  });
}
