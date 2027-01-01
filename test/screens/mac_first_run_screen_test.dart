import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/drawn_steps.dart';
import 'package:comic_reader_app/widgets/get_spinrack.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/models/seen_device.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/scan_status_provider.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/services/mirror/sync_engine.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/mac_first_run_screen.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/lcs_mark.dart';
import 'package:comic_reader_app/widgets/no_comics_found.dart';
import 'package:comic_reader_app/widgets/spinrack_mark.dart';

import '../fake_comicvine.dart';
import 'mac_first_run_fakes.dart';

class _FakeSync implements SyncEngine {
  int calls = 0;
  @override
  Future<void> sync({bool force = false}) async => calls++;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Series _series(String id) => Series.fromJson({
      'id': id,
      'name': 'S$id',
      'cover_url': '',
      'created_at': '2026-01-0${id}T00:00:00Z',
    });

/// Its first status arrives only when [first] completes.
class _SlowMacServer extends FakeMacServer {
  final Future<MacServerStatus> first;
  _SlowMacServer(super.current, this.first);
  @override
  Future<MacServerStatus> status() => first;
}

const _comics = MacFolder(path: '/tmp/lib', online: true, hasComics: true);
const _empty = MacFolder(path: '/tmp/empty', online: true, hasComics: false);

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'mac');
  List<SeenDevice> devices = [];
  @override
  Future<List<SeenDevice>> fetchSeenDevices() async => devices;
  @override
  Future<({String id, String key})?> makeDeviceKey() async =>
      (id: 'k', key: 'lcs-key');

  /// What it says of its scans, and how many were asked for.
  ScanStatus scan = const ScanStatus();
  int scans = 0;
  @override
  Future<ScanStatus> getScanStatus() async => scan;
  @override
  Future<bool> refreshLibrary() async => ++scans > 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<(ProviderContainer, FakeMacServer)> gate(
      {List<MacFolder> folders = const [], bool done = false, String? step}) async {
    SharedPreferences.setMockInitialValues({
      if (done) macFirstRunDonePref: true,
      macFirstRunStepPref: ?step,
    });
    final prefs = await SharedPreferences.getInstance();
    final fake = FakeMacServer(macStatus(folders: folders));
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      macServerClientProvider.overrideWithValue(fake),
    ]);
    addTearDown(c.dispose);
    c.listen(macFirstRunProvider, (_, _) {});
    c.listen(macServerProvider, (_, _) {});
    await pumpEventQueue();
    return (c, fake);
  }

  test('shows first run with no folders and no pref', () async {
    final (c, _) = await gate();
    expect(c.read(macFirstRunProvider), isTrue);
  });

  test('skips first run when folders exist at launch', () async {
    final (c, _) = await gate(folders: [_comics]);
    expect(c.read(macFirstRunProvider), isFalse);
  });

  test('skips first run when the pref is set', () async {
    final (c, _) = await gate(done: true);
    expect(c.read(macFirstRunProvider), isFalse);
  });

  test('stays on first run after a folder is added', () async {
    final (c, fake) = await gate();
    fake.push(macStatus(folders: [_comics]));
    await pumpEventQueue();
    expect(c.read(macFirstRunProvider), isTrue);
    c.read(macFirstRunProvider.notifier).finish();
    expect(c.read(macFirstRunProvider), isFalse);
    expect(c.read(sharedPrefsProvider).getBool(macFirstRunDonePref), isTrue);
  });

  test('comes back when it was quit after a folder was added', () async {
    final (first, _) = await gate();
    expect(first.read(sharedPrefsProvider).getString(macFirstRunStepPref),
        'welcome');
    for (final step in MacFirstRunStep.values) {
      final (c, _) = await gate(folders: [_comics], step: step.name);
      expect(c.read(macFirstRunProvider), isTrue);
      expect(c.read(macFirstRunProvider.notifier).step, step);
      c.read(macFirstRunProvider.notifier).finish();
      expect(c.read(sharedPrefsProvider).containsKey(macFirstRunStepPref),
          isFalse);
    }
  });

  test('starts over when its folders are gone', () async {
    final (c, _) = await gate(step: 'ipad');
    expect(c.read(macFirstRunProvider), isTrue);
    expect(c.read(macFirstRunProvider.notifier).step, MacFirstRunStep.folders);
  });

  test('a finished first run stays away, whatever step is saved', () async {
    final (c, _) = await gate(folders: [_comics], done: true, step: 'scan');
    expect(c.read(macFirstRunProvider), isFalse);
  });

  testWidgets('a first status after the 3 s fallback still decides', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final first = Completer<MacServerStatus>();
    final fake = _SlowMacServer(macStatus(), first.future);
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      macServerClientProvider.overrideWithValue(fake),
    ]);
    addTearDown(c.dispose);
    c.listen(macFirstRunProvider, (_, _) {});
    c.listen(macServerProvider, (_, _) {});
    await t.pump(const Duration(seconds: 4));
    expect(c.read(macFirstRunProvider), isFalse);
    first.complete(macStatus());
    await t.pump();
    expect(c.read(macFirstRunProvider), isTrue);
  });

  test('off the Mac it never shows', () async {
    isMac = false;
    final (c, _) = await gate();
    expect(c.read(macFirstRunProvider), isFalse);
  });

  group('steps', () {
    late StreamController<List<Series>> library;
    late _FakeSync sync;
    late FakeComicVine vine;
    late _Api api;
    var urls = <String>[];
    setUp(() {
      library = StreamController<List<Series>>.broadcast();
      sync = _FakeSync();
      vine = FakeComicVine();
      api = _Api();
      urls = [];
    });
    tearDown(() => library.close());

    Future<FakeMacServer> pump(WidgetTester t, List<MacFolder> folders,
        {String? step}) async {
      SharedPreferences.setMockInitialValues({macFirstRunStepPref: step ?? 'folders'});
      final prefs = await SharedPreferences.getInstance();
      final fake = FakeMacServer(macStatus(folders: folders));
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          macServerClientProvider.overrideWithValue(fake),
          vine.override,
          libraryProvider.overrideWith((ref) => library.stream),
          syncEngineProvider.overrideWithValue(sync),
          allSeriesProvider.overrideWithValue(const []),
          apiClientProvider.overrideWithValue(api),
          issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
          activeSourceProvider.overrideWithValue(const ServerSource(
            id: 'mac',
            name: 'This Mac',
            type: SourceType.custom,
            baseUrl: 'http://127.0.0.1:18081',
            authType: AuthType.basic,
          )),
        ],
        child: const MaterialApp(home: MacFirstRunScreen()),
      ));
      await t.pump();
      await t.pump();
      return fake;
    }

    FilledButton continueButton(WidgetTester t) =>
        t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'));

    testWidgets('read-only pill and checking state', (t) async {
      await pump(t, [
        const MacFolder(path: '/Volumes/Comics', online: true, writable: false),
      ]);
      expect(find.text('Choose your comics folders'), findsOneWidget);
      expect(find.byType(LcsMark), findsOneWidget);
      expect(find.byType(SpinRackMark), findsNothing);
      expect(find.text('Comics'), findsOneWidget);
      expect(find.text('/Volumes/Comics'), findsOneWidget);
      expect(find.text('read-only'), findsOneWidget);
      expect(find.text('Checking…'), findsOneWidget);
      expect(continueButton(t).onPressed, isNull);
    });

    testWidgets('continue needs a folder with comics', (t) async {
      final fake = await pump(t, [_empty]);
      expect(continueButton(t).onPressed, isNull);
      expect(find.textContaining('No comics found in this folder or its subfolders. LCS lists CBZ'),
          findsOneWidget);
      expect(
          find.text(
              'None of these folders has comics yet. Add another folder to continue.'),
          findsOneWidget);

      fake.nextFolder = _comics;
      await t.tap(find.text('Add Folder…'));
      await t.pump();
      expect(continueButton(t).onPressed, isNotNull);
      expect(find.textContaining('None of these folders'), findsNothing);
    });

    testWidgets('goes on at the saved step, and saves the next', (t) async {
      await pump(t, [_comics], step: 'scan');
      expect(find.text('Choose your comics folders'), findsNothing);
      await t.tap(find.text('Continue'));
      await t.pump();
      expect(find.text('Read on your iPad or iPhone'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(macFirstRunStepPref), 'ipad');
    });

    testWidgets('an offline folder explains itself and offers Try Again',
        (t) async {
      const away = MacFolder(path: '/Volumes/Comics', online: false);
      final fake = await pump(t, [away]);
      expect(find.text('Not connected'), findsOneWidget);
      expect(find.textContaining('Plug in the drive'), findsOneWidget);
      expect(find.textContaining("Connect the folder that isn't connected"),
          findsOneWidget);
      expect(continueButton(t).onPressed, isNull);
      await t.tap(find.text('Try Again'));
      await t.pump();
      expect(fake.calls, ['retry']);
      expect(find.textContaining("It still isn't connected."), findsOneWidget);

      // Never "Continue Anyway": nothing is being checked.
      await t.pump(const Duration(seconds: 11));
      expect(continueButton(t).onPressed, isNull);

      fake.push(macStatus(folders: [
        const MacFolder(path: '/Volumes/Comics', online: true, hasComics: true)
      ]));
      await t.pump();
      await t.pump();
      expect(find.text('Try Again'), findsNothing);
      expect(continueButton(t).onPressed, isNotNull);
    });

    testWidgets('a folder unplugged after its check no longer counts',
        (t) async {
      await pump(t, [
        const MacFolder(path: '/Volumes/Comics', online: false, hasComics: true)
      ]);
      expect(continueButton(t).onPressed, isNull);
    });

    testWidgets('Continue Anyway after ten seconds of checking', (t) async {
      const checking = MacFolder(path: '/Volumes/Big', online: true);
      final fake = await pump(t, [checking]);
      await t.pump(const Duration(seconds: 9));
      // Another status mid-way doesn't start the wait again.
      fake.push(macStatus(folders: [checking]));
      await t.pump();
      expect(continueButton(t).onPressed, isNull);
      expect(find.text('Continue Anyway'), findsNothing);
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('Still looking for comics'), findsOneWidget);
      await t.tap(find.text('Continue Anyway'));
      await t.pump();
      expect(find.text('Choose your comics folders'), findsNothing);
      expect(find.text("The server isn't running"), findsOneWidget);
    });

    testWidgets('a slow check that ends takes Continue Anyway away', (t) async {
      final fake =
          await pump(t, [const MacFolder(path: '/tmp/empty', online: true)]);
      await t.pump(const Duration(seconds: 10));
      expect(find.text('Continue Anyway'), findsOneWidget);
      fake.push(macStatus(folders: [_empty]));
      await t.pump();
      await t.pump();
      expect(find.text('Continue Anyway'), findsNothing);
      expect(continueButton(t).onPressed, isNull);
    });

    testWidgets('a folder that is refused says why', (t) async {
      final fake = await pump(t, []);
      fake.refuseFolder = "Comics: You don't have permission.";
      await t.tap(find.text('Add Folder…'));
      await t.pumpAndSettle();
      expect(find.text("Couldn't add the folder"), findsOneWidget);
      expect(find.text("Comics: You don't have permission."), findsOneWidget);
      // In the middle: there is no sidebar beside first run.
      expect(t.getCenter(find.byType(AlertDialog)).dx, 640);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text("Couldn't add the folder"), findsNothing);
    });

    testWidgets('a folder macOS keeps from LCS has its own message and button',
        (t) async {
      final fake = await pump(t, const [
        MacFolder(
            path: '/Users/me/Documents/Comics',
            online: true,
            writable: false,
            hasComics: false,
            denied: 'privacy'),
        MacFolder(
            path: '/Users/Shared/Old', online: true, denied: 'permissions'),
      ]);
      expect(find.textContaining('If macOS asks whether'), findsOneWidget);
      expect(find.text("Can't be read"), findsNWidgets(2));
      expect(find.textContaining("macOS isn't letting LCS read"), findsOneWidget);
      expect(find.text('read-only'), findsNothing);
      expect(find.textContaining('No comics found'), findsNothing);
      expect(find.textContaining("Let LCS read the folder it can't open"),
          findsOneWidget);
      await t.tap(find.text('Open Settings'));
      await t.ensureVisible(find.text('Show in Finder'));
      await t.pump();
      await t.tap(find.text('Show in Finder'));
      expect(fake.calls, ['settings folders', 'reveal /Users/Shared/Old']);
      // Nothing is being looked through.
      await t.pump(const Duration(seconds: 11));
      expect(find.text('Continue Anyway'), findsNothing);
    });

    testWidgets('scan step counts and grows the grid', (t) async {
      final fake = await pump(t, [_comics]);
      await t.tap(find.text('Continue'));
      await t.pump();
      fake.push(macStatus(state: 'starting', folders: [_comics]));
      await t.pump();
      await t.pump();
      expect(find.text('Looking for your comics'), findsOneWidget);
      expect(find.text('Starting the server…'), findsOneWidget);
      fake.push(macStatus(
          state: 'scanning', folders: [_comics], scanned: 312, total: 1700));
      await t.pump();
      await t.pump();
      expect(find.text('Found 312 of about 1,700 series.'), findsOneWidget);
      fake.push(macStatus(
          state: 'running', folders: [_comics], scanned: 8, total: 8));
      await t.pump();
      await t.pump();
      expect(find.text('LCS found 8 series.'), findsOneWidget);
      expect(find.byType(ShelfItem), findsNothing);
      library.add([_series('1'), _series('2'), _series('3')]);
      await t.pump();
      await t.pump();
      expect(find.byType(ShelfItem), findsNWidgets(3));
    });

    for (final (name, status, reason, button, calls) in [
      (
        'a busy port',
        macStatus(
            folders: [_comics],
            port: 8081,
            detail: 'Port 8081 is in use by another app.',
            problem: 'port',
            suggestedPort: 8082),
        'Port 8081 is in use by another app.',
        'Use port 8082',
        ['setPort 8082', 'start']
      ),
      (
        'a crash',
        macStatus(
            folders: [_comics],
            detail: 'Server exited (2); restarting in 4s. See logs.',
            problem: 'crash'),
        'Server exited (2); restarting in 4s. See logs.',
        'Try Again',
        ['restart']
      ),
      (
        'a crash, while it starts again',
        macStatus(state: 'starting', folders: [_comics], problem: 'crash'),
        'The server stopped unexpectedly',
        'Show Logs',
        ['showLogs']
      ),
      (
        'an offline folder',
        macStatus(
            state: 'offline',
            folders: [const MacFolder(path: '/Volumes/Comics', online: false)],
            detail: 'Waiting for Comics. Connect it, then retry.',
            problem: 'offline'),
        '/Volumes/Comics is offline',
        'Retry',
        ['retry']
      ),
      (
        'a keychain that says no',
        macStatus(
            folders: [_comics],
            detail: "Can't read the server password from the keychain.",
            problem: 'other'),
        "Can't read the server password from the keychain.",
        'Try Again',
        ['restart']
      ),
      (
        'a stop from the menu bar',
        macStatus(folders: [_comics]),
        'The server is stopped',
        'Try Again',
        ['restart']
      ),
    ]) {
      testWidgets('scan step says why the server is down: $name', (t) async {
        final fake = await pump(t, [_comics]);
        await t.tap(find.text('Continue'));
        await t.pump();
        fake.push(status);
        await t.pump();
        await t.pump();
        expect(find.text("The server isn't running"), findsOneWidget);
        expect(find.text(reason), findsOneWidget);
        expect(find.text('Starting the server…'), findsNothing);
        await t.tap(find.text(button));
        await t.pump(const Duration(seconds: 2)); // Retry says when it found nothing
        expect(fake.calls, calls);

        // Up again: the scan, and no reason.
        fake.push(macStatus(
            state: 'running', folders: [_comics], scanned: 8, total: 8));
        await t.pump();
        await t.pump();
        expect(find.text('LCS found 8 series.'), findsOneWidget);
        expect(find.text(reason), findsNothing);
      });
    }

    testWidgets('a scan that finds nothing says why, after a moment', (t) async {
      final fake = await pump(t, [_comics]);
      await t.tap(find.text('Continue'));
      await t.pump();
      fake.push(macStatus(state: 'running', folders: [_comics]));
      await t.pump();
      expect(find.text(noComicsLine), findsNothing); // may not have begun
      fake.push(macStatus(
          state: 'scanning', folders: [_comics], scanned: 0, total: 40));
      await t.pump(const Duration(seconds: 9));
      expect(find.text(noComicsLine), findsNothing);
      fake.push(macStatus(state: 'running', folders: [_comics]));
      await t.pump();
      await t.pump(const Duration(seconds: 9));
      expect(find.text(noComicsLine), findsOneWidget);

      // The folder it looked in, and another look.
      await t.tap(find.text('Show in Finder'));
      expect(fake.calls, contains('reveal ${_comics.path}'));
      api.scan = const ScanStatus(isScanning: true);
      await t.tap(find.text('Scan Again'));
      await t.pump();
      await t.pump();
      expect(api.scans, 1);
      expect(find.text('Scanning…'), findsOneWidget);
      api.scan = const ScanStatus();
      final synced = sync.calls;
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(find.text('Scan Again'), findsOneWidget);
      expect(sync.calls, greaterThan(synced));
      final c = ProviderScope.containerOf(t.element(find.byType(MacFirstRunScreen)));
      expect(c.read(scanStatusProvider).phase, ScanPhase.idle);

      fake.push(macStatus(
          state: 'running', folders: [_comics], scanned: 3, total: 3));
      await t.pump();
      await t.pump();
      expect(find.text(noComicsLine), findsNothing);
    });

    testWidgets('scan step syncs at most every 5 seconds', (t) async {
      final fake = await pump(t, [_comics]);
      await t.tap(find.text('Continue'));
      await t.pump();
      for (var i = 0; i < 3; i++) {
        fake.push(macStatus(
            state: 'scanning', folders: [_comics], scanned: i, total: 10));
        await t.pump();
      }
      expect(sync.calls, 1);
      // What was found within those seconds is pulled once they're over, also
      // when the scan is done and nothing more is pushed.
      await t.pump(const Duration(seconds: 5));
      expect(sync.calls, 2);
      await t.pump(const Duration(seconds: 20));
      expect(sync.calls, 2);
    });

    testWidgets('leaving the scan step stops its last pull', (t) async {
      final fake = await pump(t, [_comics]);
      await t.tap(find.text('Continue'));
      await t.pump();
      for (var i = 0; i < 2; i++) {
        fake.push(macStatus(state: 'scanning', folders: [_comics], scanned: i, total: 10));
        await t.pump();
      }
      await t.pumpWidget(const SizedBox());
      expect(t.takeException(), isNull);
    });

    testWidgets('a backup from another Mac: what came of it, then a scan',
        (t) async {
      final fake = await pump(t, []);
      // Cancel says nothing and leaves the first scan to the server.
      await t.tap(find.text('Open Backup…'));
      await t.pump();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(macScannedFoldersPref), isNull);
      fake.refuseBackup = true;
      await t.tap(find.text('Open Backup…'));
      await t.pump();
      expect(find.text('No library in it.'), findsOneWidget);
      expect(prefs.getStringList(macScannedFoldersPref), isNull);
      fake
        ..refuseBackup = false
        ..backupSays = 'Restored. They were in /Volumes/Old.';
      await t.tap(find.text('Open Backup…'));
      await t.pump();
      expect(find.text('Restored. They were in /Volumes/Old.'), findsOneWidget);
      expect(find.text('No library in it.'), findsNothing);
      expect(prefs.getStringList(macScannedFoldersPref), isEmpty);
      expect(fake.calls, List.filled(3, 'restore true'));
    });

    Future<void> toIpad(WidgetTester t, FakeMacServer fake) async {
      fake.push(macStatus(state: 'running', folders: [_comics], urls: urls));
      await t.tap(find.text('Continue'));
      await t.pump();
      await t.tap(find.text('Continue'));
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pump();
    }

    testWidgets('loose comics are explained, with the folder around them',
        (t) async {
      const loose = MacFolder(
          path: '/Volumes/NAS/Comics/Saga', online: true, hasComics: true, loose: true);
      final fake = await pump(t, [loose]);
      expect(find.textContaining('Only comics in here, no folders'), findsOneWidget);
      expect(continueButton(t).onPressed, isNotNull);
      await t.tap(find.text('Use “Comics” Instead'));
      expect(fake.calls, ['above /Volumes/NAS/Comics/Saga']);

      // No library is the whole home folder or disk.
      fake.push(macStatus(folders: [
        const MacFolder(path: '/Users/me/Comics', online: true, hasComics: true, loose: true)
      ]));
      await t.pump();
      await t.pump();
      expect(find.textContaining('Only comics in here, no folders'), findsOneWidget);
      expect(find.textContaining('Instead'), findsNothing);
    });

    testWidgets('ipad step shows LAN address, QR and hidden password', (t) async {
      urls = ['http://127.0.0.1:18081', 'http://192.168.1.20:18081'];
      final fake = await pump(t, [_comics]);
      await toIpad(t, fake);
      expect(find.text('Read on your iPad or iPhone'), findsOneWidget);
      expect(find.text('http://192.168.1.20:18081'), findsNothing);
      await t.tap(find.text('Yes, connect it'));
      await t.pump();
      expect(find.text('http://192.168.1.20:18081'), findsOneWidget);
      expect(find.byType(Image), findsNothing); // it holds the password
      await t.tap(find.text('Show Code'));
      await t.pump();
      await t.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('secret-pw'), findsNothing);
      await t.tap(find.text('Show'));
      await t.pump();
      expect(find.text('secret-pw'), findsOneWidget);
    });

    testWidgets('ipad step turns to Connected once a device is in', (t) async {
      urls = ['http://192.168.1.20:18081'];
      final fake = await pump(t, [_comics]);
      // From an earlier setup: it may not get in any more.
      api.devices = [
        SeenDevice(
            id: 'a',
            name: 'iPad',
            lastSeen: DateTime.now().subtract(const Duration(days: 3))),
      ];
      await toIpad(t, fake);
      await t.tap(find.text('Yes, connect it'));
      await t.pump();
      expect(find.text('Connect your iPad or iPhone'), findsOneWidget);
      expect(find.text('Connected'), findsNothing);

      api.devices = [
        SeenDevice(id: 'a', name: 'iPad', lastSeen: DateTime.now()),
      ];
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(find.text('Connected'), findsOneWidget);
      expect(find.textContaining('Your iPad can read'), findsOneWidget);
      expect(find.text('iPad  Connected just now'), findsOneWidget);
      expect(find.text('Read on your iPad or iPhone'), findsNothing);
      expect(find.byType(ScanSteps), findsOneWidget); // for another device
      expect(continueButton(t).onPressed, isNotNull);
    });

    testWidgets('ipad step offers SpinRack to someone who lacks it', (t) async {
      urls = ['http://192.168.1.20:18081'];
      final fake = await pump(t, [_comics]);
      await toIpad(t, fake);
      expect(continueButton(t).onPressed, isNotNull); // nobody has to answer
      await t.tap(find.text('Not yet'));
      await t.pump();
      await t.pump();
      expect(find.text('Get SpinRack on your iPad or iPhone'), findsOneWidget);
      expect(find.bySemanticsLabel('QR code for SpinRack in the App Store'),
          findsOneWidget);
      expect(find.text(spinRackNeeds), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      // This way ends at the connect code too.
      await t.tap(find.text('I Have It Now'));
      await t.pump();
      expect(find.byType(ScanSteps), findsOneWidget);
      expect(find.text('http://192.168.1.20:18081'), findsOneWidget);
    });

    testWidgets('ipad step without LAN', (t) async {
      urls = ['http://127.0.0.1:18081'];
      final fake = await pump(t, [_comics]);
      await toIpad(t, fake);
      await t.tap(find.text('Yes, connect it'));
      await t.pump();
      expect(
          find.textContaining("This Mac isn't on a network right now"),
          findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    Future<ProviderContainer> toMetadata(WidgetTester t) async {
      final fake = await pump(t, [_comics]);
      await toIpad(t, fake);
      await t.tap(find.text('Continue'));
      await t.pump();
      expect(find.text('Who made your comics?'), findsOneWidget);
      return ProviderScope.containerOf(t.element(find.byType(MacFirstRunScreen)));
    }

    FakeMacServer macOf(ProviderContainer c) =>
        c.read(macServerClientProvider) as FakeMacServer;

    testWidgets('a good key is saved, and the last page says where LCS is',
        (t) async {
      final c = await toMetadata(t);
      await t.enterText(find.byType(TextField), 'abc');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(macOf(c).keys, ['abc']);
      expect(find.text("You're ready"), findsOneWidget);
      expect(find.text('LCS lives in the menu bar'), findsOneWidget);
    });

    testWidgets('a wrong key is refused there and not saved', (t) async {
      final c = await toMetadata(t);
      await t.enterText(find.byType(TextField), 'wrong');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.textContaining("ComicVine doesn't know this key."), findsOneWidget);
      expect(macOf(c).keys, isEmpty);
      expect(find.text('Who made your comics?'), findsOneWidget);
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.text("You're ready"), findsOneWidget);
      expect(macOf(c).keys, isEmpty);
    });

    testWidgets('with ComicVine away a key can be saved unchecked', (t) async {
      vine.down = true;
      final c = await toMetadata(t);
      await t.enterText(find.byType(TextField), 'abc');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.textContaining("ComicVine didn't answer"), findsOneWidget);
      expect(macOf(c).keys, isEmpty);
      // Another key is checked first.
      await t.enterText(find.byType(TextField), 'abcd');
      await t.pump();
      expect(find.text('Save Anyway'), findsNothing);
      await t.enterText(find.byType(TextField), 'abc');
      await t.pump();
      await t.tap(find.text('Save Anyway'));
      await t.pumpAndSettle();
      expect(macOf(c).keys, ['abc']);
      expect(vine.asked, hasLength(1));
    });

    testWidgets('the last page shows once, and reads or closes', (t) async {
      for (final close in [true, false]) {
        await t.pumpWidget(const SizedBox());
        final c = await toMetadata(t);
        c.listen(macFirstRunProvider, (_, _) {});
        await t.tap(find.text('Skip'));
        await t.pumpAndSettle();
        // Quitting here doesn't bring first run back.
        final prefs = c.read(sharedPrefsProvider);
        expect(prefs.getBool(macFirstRunDonePref), isTrue);
        expect(prefs.getString(macFirstRunStepPref), isNull);
        expect(c.read(macFirstRunProvider), isTrue);
        await t.tap(find.text(close ? 'Close Window' : 'Start Reading'));
        await t.pumpAndSettle();
        expect(c.read(macFirstRunProvider), isFalse);
        expect(macOf(c).calls, close ? ['close'] : isEmpty);
        if (!close) {
          expect(c.read(navigationProvider), NavDestination.library);
        }
      }
    });

    testWidgets('the last page says when macOS holds up the login start',
        (t) async {
      final c = await toMetadata(t);
      c.listen(macFirstRunProvider, (_, _) {});
      await t.tap(find.text('Skip'));
      await t.pumpAndSettle();
      expect(find.text('Open Login Items'), findsNothing);
      macOf(c).push(macStatus(folders: [_comics], loginNeedsApproval: true));
      await t.pumpAndSettle();
      await t.tap(find.text('Open Login Items'));
      expect(macOf(c).calls, ['settings login']);
      expect(t.takeException(), isNull);
    });

    for (final button in ['Save', 'Skip']) {
      for (final on in [true, false]) {
        testWidgets('$button sets launch at login to $on', (t) async {
          final c = await toMetadata(t);
          final box = find.widgetWithText(CheckboxListTile, 'Start LCS when I log in');
          expect(t.widget<CheckboxListTile>(box).value, isTrue);
          if (!on) {
            await t.tap(box);
            await t.pump();
          }
          await t.enterText(find.byType(TextField), 'abc');
          await t.pump();
          await t.tap(find.text(button));
          await t.pumpAndSettle();
          expect(macOf(c).launchAtLogin, [on]);
          expect(find.text("You're ready"), findsOneWidget);
        });
      }

      testWidgets('$button goes on when the login item is refused', (t) async {
        final c = await toMetadata(t);
        macOf(c).refuseLogin = true;
        await t.enterText(find.byType(TextField), 'abc');
        await t.pump();
        await t.tap(find.text(button));
        await t.pumpAndSettle();
        expect(find.text("You're ready"), findsOneWidget);
        expect(find.text("macOS didn't let LCS start when you log in"),
            findsOneWidget);
        await t.ensureVisible(find.text('Open Login Items'));
        await t.tap(find.text('Open Login Items'));
        expect(macOf(c).calls.last, 'settings login');
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('remove calls the server', (t) async {
      final fake = await pump(t, [_empty]);
      await t.tap(find.byTooltip('Remove empty'));
      await t.pump();
      expect(fake.removed, ['/tmp/empty']);
      expect(find.text('/tmp/empty'), findsNothing);
    });
  });
}
