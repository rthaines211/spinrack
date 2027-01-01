import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/mac_actions.dart';

const channel = MethodChannel('app.spinrack/server');

Map<String, Object?> statusMap({String state = 'running', int port = 18081}) => {
      'state': state,
      'detail': '',
      'port': port,
      'activePort': port,
      'password': 'pw',
      'urls': ['http://192.168.1.5:$port'],
      'folders': [
        {'path': '/Volumes/Comics', 'online': false},
      ],
      'scanned': 3,
      'total': 10,
      'launchAtLogin': true,
      'suggestedPort': null,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('status() parses the full map', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'status');
      return statusMap();
    });
    final s = await MacServer().status();
    expect(s.state, 'running');
    expect(s.port, 18081);
    expect(s.password, 'pw');
    expect(s.urls, ['http://192.168.1.5:18081']);
    expect(s.folders.single.path, '/Volumes/Comics');
    expect(s.folders.single.online, isFalse);
    expect((s.scanned, s.total), (3, 10));
    expect(s.launchAtLogin, isTrue);
    expect(s.suggestedPort, isNull);
    expect(s.localUrl, 'http://127.0.0.1:18081');
    expect(s.isUp, isTrue);
  });

  test('what the menu bar panel opens arrives as asked', () async {
    final mac = MacServer();
    final asked = <MacPlaceAsked>[];
    mac.asked.listen(asked.add);
    for (final args in [
      {'place': 'settings'},
      {'place': 'series', 'id': 's1'},
    ]) {
      await messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall('open', args)), (_) {});
    }
    expect(asked, [(place: 'settings', id: null), (place: 'series', id: 's1')]);
    mac.dispose();
  });

  test('a comic is unpacked by path, and says how far it is', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'unpackComic' ? '{"pages":2,"title":"A"}' : null;
    });
    final mac = MacServer();
    final far = <double>[];
    mac.unpacked.listen(far.add);
    expect(await mac.unpackComic('/a.cbz', '/out'), {'pages': 2, 'title': 'A'});
    await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
            const MethodCall('unpacked', {'done': 1, 'total': 4})),
        (_) {});
    expect(far, [0.25]);
    await mac.setNotify(MacNotice.newComics, false);
    await mac.setKeepDockIcon(true);
    await mac.setKeepAwake(true);
    await mac.copyDiagnostics(series: 1, issues: 2, window: ['oh']);
    expect([for (final c in calls) (c.method, '${c.arguments}')], [
      ('unpackComic', '{path: /a.cbz, dir: /out}'),
      ('setNotify', '{about: newComics, on: false}'),
      ('setKeepDockIcon', '{on: true}'),
      ('setKeepAwake', '{on: true}'),
      ('copyDiagnostics', '{series: 1, issues: 2, window: [oh]}'),
    ]);
    mac.dispose();
  });

  test('notifications are on and the Dock icon goes, from an older helper', () {
    final s = MacServerStatus.fromMap(statusMap());
    expect((s.notifyProblems, s.notifyNewComics, s.keepDockIcon,
        s.notificationsDenied), (true, true, false, false));
  });

  test('what it opens waits for the window to listen', () async {
    final mac = MacServer();
    await messenger.handlePlatformMessage(
        channel.name,
        channel.codec
            .encodeMethodCall(const MethodCall('open', {'place': 'about'})),
        (_) {});
    final asked = <MacPlaceAsked>[];
    mac.asked.listen(asked.add);
    await Future<void>.delayed(Duration.zero);
    expect(asked, [(place: 'about', id: null)]);
    mac.dispose();
  });

  test('addFolder() returns null when the panel is cancelled', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    expect(await MacServer().addFolder(), isNull);
  });

  test('fromMap reads writable and hasComics', () {
    final s = MacServerStatus.fromMap({
      'folders': [
        {'path': '/a', 'online': true},
        {'path': '/b', 'online': true, 'writable': false, 'hasComics': true},
        {'path': '/c', 'online': true, 'hasComics': false},
      ],
    });
    expect(s.folders[0].writable, isTrue);
    expect(s.folders[0].hasComics, isNull);
    expect(s.folders[1].writable, isFalse);
    expect(s.folders[1].hasComics, isTrue);
    expect(s.folders[2].hasComics, isFalse);
  });

  test('a guest password is null when there is none', () {
    expect(MacServerStatus.fromMap(statusMap()).guestPassword, isNull);
    expect(
        MacServerStatus.fromMap({...statusMap(), 'guestPassword': ''})
            .guestPassword,
        isNull);
    expect(
        MacServerStatus.fromMap({...statusMap(), 'guestPassword': 'g'})
            .guestPassword,
        'g');
  });

  test('what macOS keeps from LCS is null until the Mac says', () {
    final old = MacServerStatus.fromMap(statusMap());
    expect((old.loginNeedsApproval, old.settingsAside, old.folders.single.denied),
        (false, null, null));
    final s = MacServerStatus.fromMap({
      ...statusMap(),
      'loginNeedsApproval': true,
      'settingsAside': 'config-unreadable-1.yaml',
      'folders': [
        {'path': '/a', 'online': true, 'denied': 'privacy'},
      ],
    });
    expect((s.loginNeedsApproval, s.settingsAside, s.folders.single.denied),
        (true, 'config-unreadable-1.yaml', 'privacy'));
  });

  test('a problem mail keeps its spaces and lines', () {
    final mail = Uri.parse(macProblemMail('1.3.0'));
    expect((mail.scheme, mail.path), ('mailto', macProblemEmail));
    expect(mail.query, isNot(contains('+')));
    expect(mail.queryParameters['subject'], 'LCS 1.3.0: a problem');
    expect(mail.queryParameters['body'], contains('⌘V:\r\n'));
  });

  // Without its reason macOS asks with none, or, for a network drive, may
  // refuse without asking.
  test('every folder macOS asks about has a reason', () {
    final plist = File('macos/Runner/Info.plist').readAsStringSync();
    for (final what in [
      'DocumentsFolder',
      'DesktopFolder',
      'DownloadsFolder',
      'RemovableVolumes',
      'NetworkVolumes',
      'FileProviderDomain',
    ]) {
      expect(plist, contains('<key>NS${what}UsageDescription</key>'));
    }
  });

  test('problem and matchingData are null until the Mac sends them', () {
    final old = MacServerStatus.fromMap(statusMap());
    expect((old.problem, old.matchingData), (null, null));
    final s = MacServerStatus.fromMap(
        {...statusMap(), 'problem': 'port', 'matchingData': '/x/localcv.db'});
    expect((s.problem, s.matchingData), ('port', '/x/localcv.db'));
  });

  test('fromMap reads the last scan, the name address and announcing', () {
    final old = MacServerStatus.fromMap(statusMap());
    expect((old.lastScan, old.announced), (null, false));
    final s = MacServerStatus.fromMap({
      ...statusMap(),
      'announced': true,
      'keepAwake': true,
      'lastScan': '2026-12-31T17:00:00Z',
      'networks': [
        {'id': 'en0', 'name': 'Wi-Fi', 'url': 'http://192.168.1.5:1'},
        {
          'id': 'name', 'name': 'Name', 'url': 'http://mini.local:1',
          'lasting': true, 'used': true,
        },
      ],
    });
    expect((s.announced, s.keepAwake), (true, true));
    expect(s.lastScan, DateTime.utc(2026, 12, 31, 17));
    expect(s.address!.url, 'http://mini.local:1');
    expect(s.numericAddress!.url, 'http://192.168.1.5:1');
    // Go's zero time.
    expect(
        MacServerStatus.fromMap(
            {...statusMap(), 'lastScan': '0001-01-01T00:00:00Z'}).lastScan,
        isNull);
  });

  test('fromMap reads why a folder is offline and what hung', () {
    final s = MacServerStatus.fromMap({
      'folders': [
        {'path': '/a', 'online': false},
        {
          'path': '/b',
          'online': false,
          'share': true,
          'connecting': true,
          'why': 'silent'
        },
      ],
      'frozeAt': 1000,
      'listed': [
        {'path': '/b', 'online': false}
      ],
    });
    final (a, b) = (s.folders[0], s.folders[1]);
    expect((a.share, a.connecting, a.why), (false, false, null));
    expect((b.share, b.connecting, b.why), (true, true, 'silent'));
    expect(s.frozeAt, DateTime.fromMillisecondsSinceEpoch(1000));
    expect(s.listed.single, (path: '/b', online: false));
    expect(MacServerStatus.fromMap(statusMap()).frozeAt, isNull);
  });

  test('qrCode returns bytes', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'qrCode');
      expect(call.arguments, {'text': 'http://192.168.1.5:18081'});
      return Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
    });
    expect(await MacServer().qrCode('http://192.168.1.5:18081'),
        [0x89, 0x50, 0x4E, 0x47]);
  });

  test('a Swift-side status call reaches changes', () async {
    final server = MacServer();
    final next = server.changes.first;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
          MethodCall('status', statusMap(state: 'scanning'))),
      (_) {},
    );
    expect((await next).state, 'scanning');
  });
}
