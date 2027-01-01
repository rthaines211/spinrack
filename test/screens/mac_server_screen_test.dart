import 'dart:convert';
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/server_url.dart';
import 'package:comic_reader_app/config/spinrack_links.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/models/seen_device.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/connected_devices_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/mac_lookups_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/screens/mac_server_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart'
    show MirrorDatabase, NewIssue;
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:drift/native.dart';
import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/copy_button.dart';
import 'package:comic_reader_app/widgets/drawn_steps.dart';
import 'package:comic_reader_app/widgets/get_spinrack.dart';
import 'package:comic_reader_app/widgets/mac_actions.dart';
import 'package:comic_reader_app/services/connection_check.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:comic_reader_app/widgets/other_ways_in.dart';
import 'package:comic_reader_app/widgets/page_check.dart';
import 'package:comic_reader_app/widgets/scan_report.dart';
import 'package:comic_reader_app/widgets/server_problem.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _on = MacFolder(path: '/Users/me/Comics', online: true, hasComics: true);
const _off = MacFolder(path: '/Volumes/NAS/Comics', online: false);
const _lan = 'http://192.168.1.5:18081';

MacServerStatus _status({
  String state = 'running',
  String detail = '',
  List<MacFolder> folders = const [_on],
  List<String> urls = const [_lan],
  List<MacNetwork> networks = const [],
  int scanned = 0,
  int total = 0,
  int? suggestedPort,
  String? problem,
  bool gaveUp = false,
  String? settingsAside,
  DateTime? frozeAt,
  String? portApp,
  String? slowStart,
  String macName = '',
  DateTime? lastScan,
  bool keepAwake = false,
}) =>
    MacServerStatus(
      state: state,
      detail: detail,
      port: 18081,
      password: 'secret-pw',
      urls: urls,
      networks: networks,
      folders: folders,
      scanned: scanned,
      total: total,
      launchAtLogin: false,
      keepAwake: keepAwake,
      suggestedPort: suggestedPort,
      problem: problem,
      gaveUp: gaveUp,
      settingsAside: settingsAside,
      frozeAt: frozeAt,
      portApp: portApp,
      slowStart: slowStart,
      macName: macName,
      lastScan: lastScan,
      matchingData: '/cv.db',
    );

/// Records calls instead of reaching Swift.
class _Mac extends MacServer {
  _Mac(this.current);
  String? refuseFolder;
  MacServerStatus current;
  bool hasKey = false;
  @override
  Future<bool> hasComicVineKey() async => hasKey;
  final calls = <String>[];
  final _ctrl = StreamController<MacServerStatus>.broadcast();

  @override
  Stream<MacServerStatus> get changes => _ctrl.stream;
  @override
  void dispose() => _ctrl.close();
  @override
  Future<MacServerStatus> status() async => current;
  @override
  Future<MacServerStatus?> addFolder() async {
    calls.add('addFolder');
    if (refuseFolder case final why?) {
      throw PlatformException(code: 'addFolder', message: why);
    }
    return listed.isEmpty
        ? null
        : MacServerStatus.fromMap({
            'listed': [
              for (final f in listed) {'path': f.path, 'online': f.online}
            ]
          });
  }

  /// The next [setPort] is refused with this.
  String? refusePort;

  /// The picked folders LCS has already.
  List<MacFolder> listed = [];

  @override
  Future<void> openUrl(String url) async => calls.add('open $url');

  String firewallSays = '';
  @override
  Future<String> firewall() async => firewallSays;
  String sleepSays = '';
  @override
  Future<void> setKeepAwake(bool on) async => calls.add('awake $on');
  @override
  Future<String> sleepSettings() async => sleepSays;
  @override
  Future<void> useNetwork(String id) async => calls.add('network $id');
  @override
  Future<void> start() async => calls.add('start');
  @override
  Future<void> stop() async => calls.add('stop');
  bool refusePassword = false;
  @override
  Future<void> replacePassword() async {
    if (refusePassword) throw PlatformException(code: 'replacePassword');
    calls.add('replacePassword');
  }

  @override
  Future<void> forgetSettingsAside() async => calls.add('forget');
  @override
  Future<void> openSettings(MacSettingsPane pane) async =>
      calls.add('settings ${pane.name}');
  @override
  Future<void> restart() async => calls.add('restart');
  @override
  Future<void> checkForUpdates() async => calls.add('update');
  @override
  Future<void> copyDiagnostics({int? series, int? issues, List<String> window = const []}) async => calls.add('diagnostics');
  @override
  Future<String?> restoreBackup({required bool keepPlaces}) async {
    calls.add('restore $keepPlaces');
    return 'Restored from a.db.';
  }

  @override
  Future<void> retry() async => calls.add('retry');
  @override
  Future<void> reconnect(String path) async => calls.add('reconnect $path');
  @override
  Future<void> connectInFinder(String path) async => calls.add('finder $path');
  @override
  Future<void> dismissFroze() async => calls.add('dismissFroze');
  @override
  Future<void> showLogs() async => calls.add('showLogs');
  @override
  Future<void> setPort(int port) async {
    if (refusePort case final why?) {
      throw PlatformException(code: 'port', message: why);
    }
    calls.add('setPort $port');
  }
  @override
  Future<void> removeFolder(String path) async => calls.add('remove $path');
  @override
  Future<void> revealInFinder(String path) async => calls.add('reveal $path');
  @override
  Future<bool> airDrop(String link) async {
    calls.add('airDrop $link');
    return true;
  }

  bool noCode = false;
  String? picked;
  @override
  Future<String?> chooseComic() async => picked;
  @override
  Future<Uint8List> qrCode(String text) async {
    calls.add('qr $text');
    if (noCode) throw PlatformException(code: 'qrCode');
    return Uint8List.fromList(_png);
  }
}

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  final calls = <String>[];
  DateTime? lastScan;
  List<String> locked = const [];
  List<UnreadableComic>? unreadable;
  int unreadableCount = 0;
  int tucked = 0;
  String scanError = '';
  List<ServerNotice> notices = [];
  ScanFound? found;
  List<SkippedFolder> skipped = const [];
  bool saysWhy = true;
  NotListed why = const NotListed(text: 'There are no comics in this folder.');
  bool fail = false;

  /// Holds a started scan open.
  bool busy = false;
  List<SeenDevice> devices = [];
  int asked = 0;

  /// Keys made for devices, and what asking for one is refused with.
  int keys = 0;
  int? keyError;

  /// Six digit codes made, and what the server says of the last one.
  int codes = 0;
  String codeState = 'waiting';
  final asks = <String>[];
  Map<String, dynamic> lookups = {};
  int lookupsAsked = 0;
  @override
  Future<dynamic> requestJson(String method, String path,
      {Object? body, Duration timeout = const Duration(seconds: 60)}) async {
    if (path.startsWith('/devices/keys')) {
      asks.add('$method $path');
      if (keyError case final code?) throw ApiException(code, 'no');
      return method == 'POST' ? {'id': 'k${++keys}', 'key': 'lcs-key$keys'} : null;
    }
    if (path == '/devices/code') {
      asks.add('$method $path');
      if (keyError case final code?) throw ApiException(code, 'no');
      return switch (method) {
        'POST' => {
            'code': '04271${++codes}',
            'expires_at': DateTime(2026, 12, 31, 15, 14).toIso8601String()
          },
        'GET' => {'state': codeState},
        _ => null,
      };
    }
    expect('$method $path', 'GET /enrichment/status');
    lookupsAsked++;
    return lookups;
  }

  @override
  Future<List<SeenDevice>> fetchSeenDevices() async {
    asked++;
    if (fail) throw ApiException(500, 'no');
    return devices;
  }

  @override
  Future<ScanStatus> getScanStatus() async {
    if (fail) throw ApiException(500, 'no');
    return ScanStatus(
        lastScanAt: lastScan,
        isScanning: busy,
        lockedEpubs: locked,
        unreadable: unreadable,
        unreadableCount: unreadableCount,
        lastScanError: scanError,
        notices: [...notices],
        tuckedAnnuals: tucked,
        found: found,
        skippedFolders: skipped,
        cloudFolders: cloud,
        stopped: stopped,
        saysNext: saysNext,
        nextScanAt: nextScan,
        waitsForPower: waitsForPower,
        folderScan: folderScan,
        saysWhy: saysWhy);
  }

  bool stopped = false, saysNext = false, waitsForPower = false;
  DateTime? nextScan;
  FolderScan? folderScan;

  /// What each device read last, by its id.
  Map<String, DeviceRead> reads = {};
  @override
  Future<List<SeenDevice>> fetchReadingDevices() async {
    if (fail) throw ApiException(500, 'no');
    return [for (final d in devices) d.withRead(reads[d.id])];
  }

  @override
  Future<bool> stopScan() async {
    calls.add('stop scan');
    return true;
  }

  @override
  Future<void> scanFolder(String path) async => calls.add('scan $path');

  List<SkippedFolder> cloud = const [];
  PageCheck? check;
  @override
  Future<PageCheck> pageCheck([String method = 'GET']) async {
    if (method != 'GET') calls.add('check $method');
    if (fail || check == null) throw ApiException(404, 'no');
    if (method == 'POST') {
      check = const PageCheck(state: 'running', checked: 0, total: 40);
    } else if (method == 'DELETE') {
      check = const PageCheck(state: 'stopped', checked: 12, total: 40);
    }
    return check!;
  }

  @override
  Future<NotListed> whyNotListed(String path) async {
    calls.add('why $path');
    if (fail) throw ApiException(500, 'no');
    return why;
  }

  @override
  Future<void> dismissNotice(String id) async {
    calls.add('ok $id');
    if (fail) throw ApiException(500, 'no');
    notices.removeWhere((n) => n.id == id);
  }

  @override
  Future<bool> refreshLibrary() async {
    calls.add('scan');
    if (fail) throw ApiException(500, 'no');
    return true;
  }
}

Series _series(String name, {String folder = '/Users/me/Comics', String? added}) =>
    Series.fromJson({
      'id': name,
      'name': name,
      'cover_url': '',
      'folder_path': '$folder/$name',
      'created_at': added ?? '2026-12-01T00:00:00Z',
    });

class _FixedStatus extends MacServerNotifier {
  _FixedStatus(this.fixed);
  final MacServerStatus? fixed;
  @override
  MacServerStatus? build() => fixed;
  void now(MacServerStatus s) => state = s;
}

Future<(_Mac, ProviderContainer)> _pump(WidgetTester t, MacServerStatus? s,
    {int review = 0,
    bool hasKey = false,
    List<Series> library = const [],
    Map<String, List<NewIssue>> newIssues = const {},
    _Api? api,
    http.Client? connection,
    Continue? last,
    Map<String, Object> saved = const {macFirstRunDonePref: true},
    Size size = const Size(1000, 1400)}) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final mac = _Mac(s ?? _status())..hasKey = hasKey;
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryFeaturesProvider.overrideWithValue(true),
      macServerClientProvider.overrideWithValue(mac),
      macServerProvider.overrideWith(() => _FixedStatus(s)),
      reviewCountProvider.overrideWithValue(review),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
      continueProvider.overrideWith((ref) => Stream.value(last)),
      allSeriesProvider.overrideWithValue(library),
      newIssuesProvider.overrideWith((ref) => Stream.value(newIssues)),
      apiClientProvider.overrideWithValue(api ?? _Api()),
      coversDirProvider.overrideWithValue(null),
      connectionHttpProvider.overrideWithValue(
          () => connection ?? (throw StateError('no request expected'))),
    ],
    child: const MaterialApp(home: MacServerScreen()),
  ));
  await t.pump();
  await t.pump();
  return (mac, ProviderScope.containerOf(t.element(find.byType(MacServerScreen))));
}

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  testWidgets('an update that waits is one line, which opens it', (t) async {
    final (mac, _) = await _pump(t,
        MacServerStatus.fromMap({'state': 'running', 'update': '1.4.0'}));
    expect(find.text('LCS 1.4.0 is ready to install.'), findsOneWidget);
    await t.tap(find.text('Update…'));
    expect(mac.calls, contains('update'));
  });

  testWidgets('a full disk and a blocked key have their buttons', (t) async {
    final (mac, _) = await _pump(
        t,
        MacServerStatus.fromMap(
            {'state': 'running', 'lowSpace': '800 MB', 'keyBlocked': true}));
    expect(find.textContaining('is ready to install'), findsNothing);
    await t.tap(find.text('Open Storage'));
    expect(mac.calls, contains('settings storage'));
    await t.tap(find.text('Try Again'));
    expect(mac.calls, contains('restart'));
    await t.tap(find.text('Save Key Again…'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  group('serverProblems', () {
    List<ServerProblemKind> kinds(MacServerStatus s, [int review = 0]) =>
        [for (final p in serverProblems(s, review)) p.kind];

    test('healthy has none', () => expect(kinds(_status()), isEmpty));

    test('a full disk and a blocked key', () {
      final p = serverProblems(
          MacServerStatus.fromMap({
            'state': 'running',
            'lowSpace': '800 MB',
            'keyBlocked': true,
          }),
          0,
          keyRefused: true);
      expect([for (final x in p) x.kind],
          [ServerProblemKind.space, ServerProblemKind.keyBlocked]);
      expect(p.first.line, contains('Only 800 MB is free'));
    });

    test('one per offline folder', () {
      final p = serverProblems(
          _status(state: 'offline', detail: 'Waiting…', folders: const [
            _on,
            _off,
            MacFolder(path: '/Volumes/B', online: false),
          ]),
          0);
      expect([for (final x in p) x.kind],
          [ServerProblemKind.offline, ServerProblemKind.offline]);
      expect(p.first.title, contains('/Volumes/NAS/Comics'));
    });

    test('an offline folder says the others are still served', () {
      final p = serverProblems(
          _status(problem: 'offline', folders: const [_on, _off]), 0);
      expect(p.single.kind, ServerProblemKind.offline);
      expect(p.single.line, contains('other folders are still being served'));
    });

    test('an offline folder says why, and what to do', () {
      String line(String? why, {bool share = true}) => serverProblems(
              _status(folders: [
                _on,
                MacFolder(path: '/Volumes/B', online: false, share: share, why: why)
              ]),
              0)
          .single
          .line!;
      expect(line('silent'), contains("isn't answering"));
      expect(line('login'), contains('in Finder'));
      expect(line('unreachable'), contains("Check that it's on"));
      expect(line('ejected'), contains('It was ejected. Reconnect it'));
      expect(line('ejected', share: false), contains('It was ejected. Connect it'));
      expect(line(null), contains('every few minutes'));
      expect(line(null, share: false), startsWith('Connect it, then retry.'));
    });

    test('an offline folder never hides why the server is stopped', () {
      final p = serverProblems(
          _status(
              state: 'stopped',
              detail: 'Could not start: no room.',
              problem: 'other',
              folders: const [_on, _off]),
          0);
      expect([for (final x in p) x.kind],
          [ServerProblemKind.offline, ServerProblemKind.other]);
    });

    test('port in use', () {
      final p = serverProblems(
          _status(
              state: 'stopped',
              detail: 'Port 18081 is in use by another app.',
              suggestedPort: 18082),
          0);
      expect(p.single.kind, ServerProblemKind.port);
      expect(p.single.suggestedPort, 18082);
      expect(p.single.line, contains('by itself'));
    });

    test('the port is another LCS\'s, in someone\'s account', () {
      final s = MacServerStatus.fromMap({
        'state': 'stopped',
        'detail': 'LCS already runs in Sam’s account on this Mac, on port 1.',
        'suggestedPort': 2,
        'portHolder': 'Sam',
      });
      final p = serverProblems(s, 0).single;
      expect(p.title, contains('Sam'));
      expect(p.line, contains('Both can run'));
    });

    test('crash', () {
      expect(
          kinds(_status(
              state: 'stopped', detail: 'Server exited (1)', problem: 'crash')),
          [ServerProblemKind.crash]);
    });

    test('any other stop with a reason shows the reason', () {
      final p = serverProblems(
          _status(
              state: 'stopped',
              detail: "Can't read the server password from the keychain."),
          0);
      expect(p.single.kind, ServerProblemKind.other);
      expect(p.single.title, contains('keychain'));
    });

    test('no folders is not a problem', () {
      expect(
          kinds(_status(
              state: 'stopped',
              folders: const [],
              detail: 'Add a comics folder to start the server.')),
          isEmpty);
    });

    test('series to review come last', () {
      final p = serverProblems(_status(state: 'offline', folders: [_off]), 3);
      expect(p.last.kind, ServerProblemKind.review);
      expect(p.last.title, '3 series need a look');
      expect(serverProblems(_status(), 1).single.title, '1 series needs a look');
    });
  });

  group('status', () {
    testWidgets('running offers Stop and Restart', (t) async {
      final h = t.ensureSemantics();
      final (mac, _) = await _pump(t, _status());
      expect(find.text('Open'), findsOneWidget);
      expect(find.bySemanticsLabel('Server running'), findsOneWidget);
      h.dispose();
      expect(find.text('Start'), findsNothing);
      expect(find.text('Needs attention'), findsNothing);
      await t.tap(find.text('Restart'));
      await t.tap(find.text('Stop'));
      await t.pump();
      expect(find.byType(AlertDialog), findsNothing); // nobody reads
      expect(mac.calls, containsAllInOrder(['restart', 'stop']));
    });

    testWidgets('stopped offers Start only', (t) async {
      final h = t.ensureSemantics();
      final (mac, _) = await _pump(t, _status(state: 'stopped'));
      expect(find.text('Closed'), findsOneWidget);
      expect(find.bySemanticsLabel('Server stopped'), findsOneWidget);
      h.dispose();
      expect(find.text('Stop'), findsNothing);
      expect(find.text('Restart'), findsNothing);
      await t.tap(find.text('Start'));
      expect(mac.calls, contains('start'));
    });

    testWidgets('with no folders Start is off and the page says why', (t) async {
      final (mac, _) = await _pump(
          t,
          _status(
              state: 'stopped',
              folders: const [],
              detail: 'Add a comics folder to start the server.'));
      expect(find.text('Add a comics folder to start the server.'),
          findsOneWidget);
      await t.tap(find.text('Start'));
      expect(mac.calls, isNot(contains('start')));
    });

    testWidgets('scanning shows progress', (t) async {
      await _pump(t, _status(state: 'scanning', scanned: 120, total: 400));
      expect(find.text('Open'), findsOneWidget);
      expect(find.textContaining('120 of 400'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('before the first status there is no Start button', (t) async {
      await _pump(t, null);
      expect(find.text('Start'), findsNothing);
      expect(find.text('Checking the server…'), findsOneWidget);
    });
  });

  group('needs attention', () {
    testWidgets('no folder online: Retry, and nothing is served',
        (t) async {
      final (mac, _) =
          await _pump(t, _status(state: 'offline', folders: const [_off]));
      expect(find.text('Needs attention'), findsOneWidget);
      expect(find.textContaining('No comics are being served'), findsOneWidget);
      await t.tap(find.text('Retry'));
      expect(mac.calls, contains('retry'));
      // Pressed for nothing: it says so.
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(find.text('Comics is still offline.'), findsOneWidget);
    });

    testWidgets('port in use: explains, changes it, then shows the new code',
        (t) async {
      final (mac, _) = await _pump(
          t, _status(state: 'stopped', detail: 'x', suggestedPort: 8082));
      await t.tap(find.text('Use port 8082'));
      await t.pumpAndSettle();
      expect(find.textContaining('Every connected device needs the new address'),
          findsOneWidget);
      expect(find.textContaining('removes its downloaded comics'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(mac.calls, isEmpty);
      await t.tap(find.text('Use port 8082'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Port 8082'));
      await t.pumpAndSettle();
      expect(mac.calls, containsAllInOrder(['setPort 8082', 'start']));
      expect(find.text('Connect your devices again'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
    });

    testWidgets('a port that was taken meanwhile is refused', (t) async {
      final (mac, _) = await _pump(
          t, _status(state: 'stopped', detail: 'x', suggestedPort: 8082));
      mac.refusePort = 'Another app on this Mac uses port 8082.';
      await t.tap(find.text('Use port 8082'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Port 8082'));
      await t.pumpAndSettle();
      expect(find.text('Another app on this Mac uses port 8082.'),
          findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Connect your devices again'), findsNothing);
    });

    testWidgets('in first run the port changes at once', (t) async {
      final (mac, _) = await _pump(t,
          _status(state: 'stopped', detail: 'x', suggestedPort: 8082),
          saved: {macFirstRunStepPref: 'scan'});
      await t.tap(find.text('Use port 8082'));
      await t.pumpAndSettle();
      expect(mac.calls, containsAllInOrder(['setPort 8082', 'start']));
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('a refused ComicVine key, with Change…', (t) async {
      await _pump(t, _status(),
          hasKey: true,
          api: _Api()..lookups = {'problem': 'key', 'total': 9, 'waiting': 9});
      await t.pumpAndSettle();
      expect(find.text("ComicVine didn't accept your key"), findsOneWidget);
      expect(find.text('Looking up your series'), findsNothing);
      await t.tap(find.text('Change…'));
      await t.pumpAndSettle();
      expect(find.text('ComicVine Key'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
    });
  });

  group('ComicVine lookups', () {
    final at = DateTime(2026, 12, 31, 15, 45);
    Future<_Api> show(WidgetTester t, Map<String, dynamic> lookups) async {
      final api = _Api()..lookups = lookups;
      await _pump(t, _status(), hasKey: true, api: api);
      await t.pumpAndSettle();
      return api;
    }

    testWidgets('say how far they are, and go when done', (t) async {
      final api = await show(t, {'total': 130, 'waiting': 90});
      expect(find.text('40 of 130 series looked up on ComicVine.'), findsOneWidget);
      expect(find.textContaining('goes on'), findsNothing);
      api.lookups = {'total': 130, 'waiting': 0};
      await t.pump(MacLookupsNotifier.often);
      await t.pumpAndSettle();
      expect(find.text('Looking up your series'), findsNothing);
    });

    testWidgets('say when they go on', (t) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 31, 15, 40)), () async {
        await show(t, {
          'total': 130, 'waiting': 90,
          'continues_at': at.millisecondsSinceEpoch,
        });
        expect(find.textContaining('about 200 lookups an hour'), findsOneWidget);
        expect(find.textContaining('LCS goes on at about 3:45 PM.'), findsOneWidget);
      });
    });

    testWidgets("say that ComicVine isn't answering", (t) async {
      await show(t, {'total': 130, 'waiting': 90, 'problem': 'down'});
      expect(find.textContaining("ComicVine isn't answering right now."),
          findsOneWidget);
    });

    testWidgets('nobody asks without a key', (t) async {
      final api = _Api();
      await _pump(t, _status(), api: api);
      await t.pump(MacLookupsNotifier.seldom);
      expect(api.lookupsAsked, 0);
    });

    testWidgets('five failed starts: Restore a Backup, Copy Diagnostics, Try Again',
        (t) async {
      final (mac, _) = await _pump(
          t,
          _status(
              state: 'stopped',
              detail: 'Server exited (1).',
              problem: 'crash',
              gaveUp: true));
      expect(find.text('The server fails each time it starts'), findsOneWidget);
      expect(find.text('The server stopped unexpectedly'), findsNothing);
      await t.tap(find.text('Copy Diagnostics'));
      await t.pump();
      expect(mac.calls, ['diagnostics']);
      expect(find.text('Diagnostics copied.'), findsOneWidget);
      await t.tap(find.text('Restore a Backup…'));
      await t.pumpAndSettle();
      await t.tap(find.text('Choose Backup…'));
      await t.pumpAndSettle();
      expect(mac.calls.last, 'restore true');
      expect(find.text('Backup restored'), findsOneWidget);
      expect(find.text('Restored from a.db.'), findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      await t.tap(find.text('Try Again'));
      await t.pump();
      expect(mac.calls.last, 'restart');
    });

    testWidgets('a folder macOS keeps from LCS: why, and the setting',
        (t) async {
      final (mac, _) = await _pump(
          t,
          _status(folders: const [
            MacFolder(
                path: '/Users/me/Documents/Comics',
                online: true,
                hasComics: false,
                denied: 'privacy'),
          ]));
      expect(
          find.text(
              "macOS isn't letting LCS read /Users/me/Documents/Comics"),
          findsOneWidget);
      expect(find.text("Can't be read"), findsOneWidget);
      expect(find.text('Why?'), findsNothing);
      await t.tap(find.text('Open Settings'));
      expect(mac.calls, contains('settings folders'));
    });

    testWidgets('a folder this account may not read: shown in Finder',
        (t) async {
      final (mac, _) = await _pump(
          t,
          _status(folders: const [
            MacFolder(path: '/Old', online: true, denied: 'permissions'),
          ]));
      expect(find.text("Your Mac account isn't allowed to read /Old"),
          findsOneWidget);
      await t.tap(find.text('Show in Finder'));
      expect(mac.calls, contains('reveal /Old'));
    });

    testWidgets('the firewall: named, with its setting, until it is allowed',
        (t) async {
      final (mac, c) = await _pump(t, _status());
      expect(find.textContaining('firewall keeps your iPad out'), findsNothing);
      mac.firewallSays = 'Firewall is blocking all. (State = 2)';
      // As when the user comes back from System Settings.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(c.read(macFirewallBlocksProvider).value, isTrue);
      await t.tap(find.text('Open Settings'));
      expect(mac.calls, contains('settings firewall'));
      mac.firewallSays = 'Firewall is disabled. (State = 0)';
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.textContaining('firewall keeps your iPad out'), findsNothing);
    });

    const sleepy = 'Battery Power:\n sleep                1\n'
        'AC Power:\n sleep                10 (sleep prevented by coreaudiod)\n';
    Future<void> comeBack(WidgetTester t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
    }

    testWidgets('a Mac that sleeps while plugged in: until the setting changes',
        (t) async {
      final (mac, _) = await _pump(t, _status());
      final row = find.text('This Mac goes to sleep while plugged in');
      expect(row, findsNothing);
      mac.sleepSays = sleepy;
      await comeBack(t);
      expect(row, findsOneWidget);
      expect(find.textContaining('closing the lid still'), findsOneWidget);
      await t.tap(find.text('Keep It Awake'));
      expect(mac.calls, contains('awake true'));
      mac.sleepSays = 'AC Power:\n sleep                15\n';
      await comeBack(t);
      expect(row, findsOneWidget);
      expect(find.textContaining('closing the lid still'), findsNothing);
      mac.sleepSays = sleepy.replaceAll('10 (', '0 (');
      await comeBack(t);
      expect(row, findsNothing);
    });

    testWidgets('a Mac that LCS keeps awake needs no word', (t) async {
      final (mac, _) = await _pump(t, _status(keepAwake: true));
      mac.sleepSays = sleepy;
      await comeBack(t);
      expect(find.text('This Mac goes to sleep while plugged in'), findsNothing);
    });

    testWidgets('someone who wants it to sleep is asked once', (t) async {
      final (mac, c) = await _pump(t, _status());
      final row = find.text('This Mac goes to sleep while plugged in');
      mac.sleepSays = sleepy;
      await comeBack(t);
      await t.tap(find.text('Let It Sleep'));
      await t.pumpAndSettle();
      expect(row, findsNothing);
      await comeBack(t);
      expect(row, findsNothing);
      mac.sleepSays = ''; // no answer changes nothing
      await comeBack(t);
      expect(c.read(sleepIsFineProvider), isTrue);
      // Set to stay awake and then to sleep again: that is new.
      mac.sleepSays = 'AC Power:\n sleep 0\n';
      await comeBack(t);
      expect(c.read(sleepIsFineProvider), isFalse);
      mac.sleepSays = sleepy;
      await comeBack(t);
      expect(row, findsOneWidget);
    });

    testWidgets('a password the keychain keeps: a new one, after a question',
        (t) async {
      final (mac, _) = await _pump(
          t, _status(state: 'stopped', detail: 'x', problem: 'password'));
      expect(find.text('Try Again'), findsOneWidget);
      mac.refusePassword = true;
      Future<void> ask() async {
        await t.tap(find.text('New Password…'));
        await t.pumpAndSettle();
        await t.tap(find.text('Make New Password'));
        await t.pumpAndSettle();
      }

      await ask();
      expect(find.textContaining('unlock the login keychain'), findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(mac.calls, isEmpty);
      mac.refusePassword = false;
      await ask();
      expect(mac.calls, contains('replacePassword'));
      expect(find.text('Connect your devices again'), findsOneWidget);
      await t.ensureVisible(find.text('Close'));
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
    });

    testWidgets('settings that could not be read: where they are, until OK',
        (t) async {
      final (mac, _) = await _pump(
          t, _status(settingsAside: 'config-unreadable-2026-12-31.yaml'));
      expect(find.text("LCS couldn't read its settings file"), findsOneWidget);
      expect(find.textContaining('config-unreadable-2026-12-31.yaml'),
          findsOneWidget);
      await t.tap(find.text('OK'));
      expect(mac.calls, contains('forget'));
    });

    testWidgets('crash: Show Logs', (t) async {
      final (mac, _) = await _pump(
          t, _status(state: 'stopped', detail: 'x', problem: 'crash'));
      await t.tap(find.text('Show Logs'));
      expect(mac.calls, contains('showLogs'));
    });

    testWidgets('a failed scan: the reason, and Scan Again', (t) async {
      final api = _Api()
        ..scanError = "LCS can't read /Volumes/Comics."
        ..skipped = const [
          SkippedFolder(
              path: '/Volumes/Comics', text: 'Another sentence about it.')
        ];
      await _pump(t, _status(), api: api);
      expect(find.text('The last scan failed'), findsOneWidget);
      expect(find.text("LCS can't read /Volumes/Comics."), findsOneWidget);
      expect(find.text('Another sentence about it.'), findsNothing);
      api.scanError = '';
      await t.tap(find.text('Scan Again'));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(api.calls, contains('scan'));
      expect(find.text('The last scan failed'), findsNothing);
    });

    testWidgets('a repaired file: what happened, until OK', (t) async {
      final api = _Api()
        ..notices = [
          const ServerNotice(
              id: 'n1',
              title: "LCS's library file was damaged",
              text: 'It is kept in /x.db.')
        ];
      await _pump(t, _status(), api: api);
      expect(find.text('It is kept in /x.db.'), findsOneWidget);
      api.fail = true; // the server didn't hear it
      await t.tap(find.text('OK'));
      await t.pump();
      api.fail = false;
      expect(api.notices, hasLength(1));
      await t.pumpWidget(const SizedBox());
      await _pump(t, _status(), api: api);
      await t.tap(find.text('OK'));
      await t.pump();
      await t.pump();
      expect(api.calls, ['ok n1', 'ok n1']);
      expect(find.text('Needs attention'), findsNothing);
    });

    testWidgets('a damaged file: a restart puts the good copy back', (t) async {
      final api = _Api()
        ..notices = [
          const ServerNotice(
              id: '0',
              title: "LCS's library file is damaged",
              text: 'Restart the server.',
              restartMends: true)
        ];
      final (mac, _) = await _pump(t, _status(), api: api);
      await t.tap(find.text('Restart Server'));
      expect(mac.calls, contains('restart'));
      expect(api.calls, isEmpty);
    });

    testWidgets('series to review: opens the Inbox', (t) async {
      final (_, c) = await _pump(t, _status(), review: 12);
      expect(find.text('12 series need a look'), findsOneWidget);
      await t.tap(find.text('Review'));
      expect(c.read(navigationProvider), NavDestination.review);
    });
  });

  group('what a scan found', () {
    test('in words', () {
      String line(int s, int i, [int rs = 0, int ri = 0]) => scanFoundLine(
          ScanFound(
              newSeries: s, newIssues: i, removedSeries: rs, removedIssues: ri));
      expect(line(0, 0), 'The last scan found nothing new.');
      expect(line(0, 1), 'The last scan found 1 new issue.');
      expect(line(0, 3), 'The last scan found 3 new issues.');
      expect(line(2, 14), 'The last scan found 2 new series and 14 new issues.');
      expect(line(0, 0, 0, 1),
          'The last scan found nothing new. 1 issue left the library.');
      expect(line(0, 3, 1, 9),
          'The last scan found 3 new issues. 1 series and 9 issues left the library.');
    });

    testWidgets('shows under the folders once there was a good scan', (t) async {
      final api = _Api()..found = const ScanFound(newIssues: 3);
      await _pump(t, _status(), api: api);
      expect(find.text('The last scan found 3 new issues.'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await _pump(t, _status());
      expect(find.textContaining('The last scan found'), findsNothing);
    });

    test('comes from the status, which an older LCS sends without it', () {
      final s = ScanStatus.fromJson({
        'found': {'new_series': 1, 'new_issues': 2, 'removed_series': 3, 'removed_issues': 4},
        'skipped_folders': [
          {'path': '/c/Shut', 'code': 'no_access', 'text': "LCS isn't allowed in."}
        ],
      });
      expect(scanFoundLine(s.found!),
          'The last scan found 1 new series and 2 new issues. 3 series and 4 issues left the library.');
      expect(s.skippedFolders.single.path, '/c/Shut');
      expect(s.saysWhy, isTrue);
      final notYet = ScanStatus.fromJson({'found': null, 'skipped_folders': []});
      expect(notYet.found, isNull);
      expect(notYet.saysWhy, isTrue);
      final old = ScanStatus.fromJson({});
      expect(old.found, isNull);
      expect(old.skippedFolders, isEmpty);
      expect(old.saysWhy, isFalse);
    });

    testWidgets('a skipped folder needs attention, with its path and reason',
        (t) async {
      final (mac, _) = await _pump(t, _status(),
          size: const Size(960, 1400),
          api: _Api()
            ..skipped = [
              for (var i = 1; i <= 5; i++)
                SkippedFolder(path: '/Users/me/Comics/$i', text: 'Shut $i.')
            ]);
      expect(find.text('Needs attention'), findsOneWidget);
      expect(find.text('The last scan skipped /Users/me/Comics/1'), findsOneWidget);
      expect(find.text('Shut 3.'), findsOneWidget);
      expect(find.text('Shut 4.'), findsNothing);
      expect(find.text('It skipped 2 more folders.'), findsOneWidget);
      await t.tap(find.text('Show in Finder').first);
      expect(mac.calls, contains('reveal /Users/me/Comics/1'));
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('comics that are only in a cloud are named, with what to do',
      (t) async {
    final s = ScanStatus.fromJson({
      'cloud_folders': [
        {'path': '/Users/me/iCloud/Saga', 'comics': 3, 'text': 'Keep them.'}
      ],
    });
    final (mac, _) = await _pump(t, _status(),
        api: _Api()..cloud = s.cloudFolders);
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.text("Comics in /Users/me/iCloud/Saga aren't on this Mac"),
        findsOneWidget);
    expect(find.text('Keep them.'), findsOneWidget);
    await t.tap(find.text('Show in Finder').first);
    expect(mac.calls, contains('reveal /Users/me/iCloud/Saga'));
  });

  group('checking every page', () {
    testWidgets('starts after a question, counts, stops and goes on', (t) async {
      final api = _Api()..check = const PageCheck();
      await _pump(t, _status(), api: api);
      await t.pump();
      await t.tap(find.text('Check Every Page…'));
      await t.pumpAndSettle();
      expect(api.calls, isNot(contains('check POST')));
      await t.tap(find.text('Check'));
      await t.pump(const Duration(milliseconds: 500));
      expect(api.calls, contains('check POST'));
      expect(find.text('Checking every page: 0 of 40 comics.'), findsOneWidget);
      expect(find.text('Check Every Page…'), findsNothing);

      api.check = const PageCheck(
          state: 'waiting', waitingFor: 'reading', checked: 12, total: 40);
      await t.pump(PageCheckNotifier.every);
      await t.pump();
      expect(find.text('The page check goes on when nobody is reading: 12 of 40 comics.'),
          findsOneWidget);
      await t.tap(find.text('Stop Checking'));
      await t.pump();
      await t.pump();
      expect(find.text('The page check stopped at 12 of 40 comics.'), findsOneWidget);
      await t.tap(find.text('Continue the Page Check'));
      await t.pump();
      await t.pump();
      expect(find.text('Checking every page: 0 of 40 comics.'), findsOneWidget);

      // What it found shows as soon as it is done.
      api
        ..check = PageCheck(
            state: 'done',
            checked: 39,
            total: 40,
            skipped: 1,
            finishedAt: DateTime(2026, 12, 31, 12))
        ..unreadable = const [
          UnreadableComic(path: '/c/Saga 2.cbz', text: 'Pages 4 and 5 of 6 are damaged.')
        ]
        ..unreadableCount = 1;
      await t.pump(PageCheckNotifier.every);
      await t.pump();
      await t.pump();
      expect(find.text('Every page was checked on December 31. '
          "1 comic wasn't: it is new, or couldn't be read then."), findsOneWidget);
      await t.tap(find.text("1 comic can't be read in full"));
      await t.pumpAndSettle();
      expect(find.text('Pages 4 and 5 of 6 are damaged.'), findsOneWidget);
    });

    testWidgets('an older LCS shows nothing of it', (t) async {
      await _pump(t, _status(), api: _Api());
      await t.pump();
      expect(find.textContaining('Page…'), findsNothing);
    });

    testWidgets('says when it could not be started', (t) async {
      final api = _Api()..check = const PageCheck(state: 'stopped', total: 3);
      await _pump(t, _status(), api: api);
      await t.pump();
      api.fail = true;
      await t.tap(find.text('Continue the Page Check'));
      await t.pump();
      await t.pump();
      expect(find.text("LCS didn't answer. Try again in a moment."), findsOneWidget);
    });
  });

  group("why a comic isn't here", () {
    const none = MacFolder(path: '/Users/me/Empty', online: true, hasComics: false);

    testWidgets('a folder without series says why', (t) async {
      final api = _Api();
      await _pump(t, _status(folders: const [_on, none]),
          api: api, library: [_series('Saga')]);
      await t.tap(find.text('Why?')); // only the empty one has it
      await t.pumpAndSettle();
      expect(api.calls, contains('why /Users/me/Empty'));
      expect(find.text('There are no comics in this folder.'), findsOneWidget);
      expect(find.text('Open Series'), findsNothing);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.text('There are no comics in this folder.'), findsNothing);
    });

    testWidgets('a picked comic that has another file opens its series',
        (t) async {
      final api = _Api()
        ..why = const NotListed(text: 'Listed from Saga 1.cbz.', seriesId: 's1');
      final (mac, c) = await _pump(t, _status(), api: api);
      await t.tap(find.text("Why isn't a comic here?")); // cancelled
      await t.pumpAndSettle();
      expect(api.calls, isEmpty);
      mac.picked = '/Users/me/Comics/Saga 1.cbr';
      await t.tap(find.text("Why isn't a comic here?"));
      await t.pumpAndSettle();
      expect(find.text('Saga 1.cbr'), findsOneWidget);
      expect(find.text('Listed from Saga 1.cbz.'), findsOneWidget);
      await t.tap(find.text('Open Series'));
      await t.pumpAndSettle();
      expect(c.read(navigationProvider), NavDestination.library);
      expect(c.read(desktopSeriesProvider), 's1');
    });

    testWidgets('no answer says so', (t) async {
      final api = _Api();
      await _pump(t, _status(folders: const [none]), api: api);
      api.fail = true;
      await t.tap(find.text('Why?'));
      await t.pumpAndSettle();
      expect(find.text("The server didn't answer. Try again."), findsOneWidget);
    });

    testWidgets("isn't offered by an older LCS, or for a folder that is away",
        (t) async {
      await _pump(t, _status(folders: const [none]), api: _Api()..saysWhy = false);
      expect(find.text('Why?'), findsNothing);
      expect(find.text("Why isn't a comic here?"), findsNothing);
      await t.pumpWidget(const SizedBox());
      await _pump(t, _status(folders: const [_off]));
      expect(find.text('Why?'), findsNothing);
    });
  });

  group('connect a device', () {
    final withKey = serverCodeText(_lan, 'lcs-key1');
    Iterable<String> codes(_Mac mac) =>
        mac.calls.where((c) => c.startsWith('qr '));

    testWidgets('the code with the password stays hidden until Show Code',
        (t) async {
      final (mac, _) = await _pump(t, _status());
      expect(find.text(_lan), findsOneWidget);
      expect(find.text('secret-pw'), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(codes(mac), isEmpty); // not even made
      expect(find.textContaining('can get into your server'), findsOneWidget);

      await t.tap(find.text('Show Code'));
      await t.pump();
      await t.pump();
      expect(codes(mac), ['qr $withKey']); // never the password
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('secret-pw'), findsNothing);

      await t.tap(find.text('Hide Code'));
      await t.pump();
      expect(find.byType(Image), findsNothing);
      expect(find.text('Show Code'), findsOneWidget);
    });

    testWidgets('it hides again by itself, and when another page opens',
        (t) async {
      final (_, c) = await _pump(t, _status());
      await t.tap(find.text('Show Code'));
      await t.pump();
      expect(find.text('Hide Code'), findsOneWidget);
      await t.pump(ConnectDevice.showFor);
      expect(find.text('Hide Code'), findsNothing);

      // The password goes too, also when no code was shown.
      await t.tap(find.text('Show'));
      await t.pump();
      expect(find.text('secret-pw'), findsOneWidget);
      c.read(navigationProvider.notifier).go(NavDestination.library);
      await t.pump();
      expect(find.text('secret-pw'), findsNothing);
      c.read(navigationProvider.notifier).go(NavDestination.server);
      await t.pump();

      await t.tap(find.text('Show Code'));
      await t.pump();
      c.read(navigationProvider.notifier).go(NavDestination.library);
      await t.pump();
      expect(find.text('Hide Code'), findsNothing);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('the address-only code shows at once, and the choice is kept',
        (t) async {
      final (mac, c) = await _pump(t, _status());
      await t.tap(find.text('Code with the address only'));
      await t.pump();
      await t.pump();
      expect(codes(mac), ['qr $_lan']);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Show Code'), findsNothing);
      final prefs = c.read(sharedPrefsProvider);
      final saved = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
      await t.pumpWidget(const SizedBox());

      final (again, _) = await _pump(t, _status(), saved: saved);
      expect(codes(again), ['qr $_lan']);
      await t.tap(find.text('Code that lets a device in'));
      await t.pump();
      expect(find.byType(Image), findsNothing);
      expect(find.text('Show Code'), findsOneWidget);
    });

    SeenDevice device(String id, DateTime at, [String name = 'iPad']) =>
        SeenDevice(id: id, name: name, lastSeen: at, userAgent: 'Dart/3.11');

    testWidgets('a device that connects shows by name, and the code hides',
        (t) async {
      final api = _Api();
      await _pump(t, _status(), api: api);
      expect(find.textContaining('Connected just now'), findsNothing);
      await t.tap(find.text('Show Code'));
      await t.pump();
      await t.pump();
      expect(find.byType(Image), findsOneWidget);

      api.devices = [device('a', clock.now())];
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(find.text('iPad  Connected just now'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.text('Show Code'), findsOneWidget);

      // The same device again leaves a code shown for the next one up.
      await t.tap(find.text('Show Code'));
      await t.pump();
      api.devices = [device('a', clock.now())];
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(find.text('Hide Code'), findsOneWidget);

      // A failed answer takes nothing away.
      api.fail = true;
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(find.text('iPad  Connected just now'), findsOneWidget);
    });

    testWidgets('each code has a key of its own, until an older LCS has none',
        (t) async {
      final api = _Api();
      final (mac, _) = await _pump(t, _status(), api: api);
      Future<void> show() async {
        await t.tap(find.text('Show Code'));
        await t.pump();
        await t.pump();
      }

      await show();
      await t.tap(find.text('Hide Code'));
      await t.pump();
      await show();
      expect(codes(mac), [
        'qr $withKey',
        'qr ${serverCodeText(_lan, 'lcs-key2')}',
      ]);
      await t.tap(find.text('Hide Code'));
      await t.pump();

      api.keyError = 404;
      await show();
      expect(codes(mac).last, 'qr ${serverCodeText(_lan, 'secret-pw')}');
      await t.tap(find.text('Hide Code'));
      await t.pump();

      // Any other trouble says so, and never falls back to the password.
      api.keyError = 500;
      final before = codes(mac).length;
      await show();
      expect(codes(mac), hasLength(before));
      expect(find.text("Couldn't draw the code."), findsOneWidget);
      api.keyError = null;
      await t.tap(find.text('Try Again'));
      await t.pump();
      await t.pump();
      expect(codes(mac).last, 'qr ${serverCodeText(_lan, 'lcs-key3')}');
    });

    testWidgets('the code hides when a device it knew takes its key',
        (t) async {
      final api = _Api()..devices = [device('a', clock.now())];
      await _pump(t, _status(), api: api);
      await t.tap(find.text('Show Code'));
      await t.pump();
      api.devices = [
        SeenDevice(id: 'a', name: 'iPad', lastSeen: clock.now(), keyId: 'k1')
      ];
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(find.text('Show Code'), findsOneWidget);
    });

    testWidgets('a device with a key can be removed, and only that one',
        (t) async {
      final old = clock.now().subtract(const Duration(days: 90));
      final api = _Api()
        ..devices = [
          SeenDevice(id: 'a', name: 'iPad', lastSeen: clock.now(), keyId: 'k8'),
          SeenDevice(id: 'b', name: 'Old iPhone', lastSeen: old, keyId: 'k9'),
          device('c', clock.now(), 'iPad mini'),
        ];
      await _pump(t, _status(), api: api);
      await t.pump();
      await t.ensureVisible(find.text('All Devices…'));
      await t.tap(find.text('All Devices…'));
      await t.pumpAndSettle();
      final panel = find.byType(Dialog);
      Finder inPanel(Finder f) => find.descendant(of: panel, matching: f);
      expect(inPanel(find.text('Old iPhone')), findsOneWidget,
          reason: 'it can still get in');
      expect(inPanel(find.text('Remove…')), findsNWidgets(2));
      expect(inPanel(find.textContaining('Uses the password.')), findsOneWidget);

      api.keyError = 500;
      await t.tap(inPanel(find.text('Remove…')).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(find.textContaining("Couldn't remove “iPad”"), findsOneWidget);
      expect(inPanel(find.text('Remove…')), findsNWidgets(2));

      api.keyError = null;
      await t.tap(inPanel(find.text('Remove…')).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(api.asks.last, 'DELETE /devices/keys/k8');
      expect(inPanel(find.text('iPad')), findsNothing);
      expect(inPanel(find.text('Old iPhone')), findsOneWidget);
      expect(inPanel(find.text('iPad mini')), findsOneWidget);
      // Not back with an answer that was on its way.
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(inPanel(find.text('iPad')), findsNothing);
    });

    testWidgets('AirDrop sends a link with a key, once SpinRack opens it',
        (t) async {
      await _pump(t, _status());
      expect(find.text('AirDrop…'), findsNothing);
      await t.pumpWidget(const SizedBox());

      spinRackLinks = true;
      addTearDown(() => spinRackLinks = false);
      final api = _Api();
      final (mac, _) = await _pump(t, _status(macName: 'Studio'), api: api);
      expect(find.textContaining('lets one device into your server, for'),
          findsOneWidget);
      await t.ensureVisible(find.text('AirDrop…'));
      await t.tap(find.text('AirDrop…'));
      await t.pump();
      await t.pump();
      expect(mac.calls,
          contains('airDrop ${serverCodeText(_lan, 'lcs-key1', name: 'Studio')}'));

      // No keys: the password is never sent in a link.
      api.keyError = 404;
      await t.tap(find.text('AirDrop…'));
      await t.pump();
      await t.pump();
      expect(mac.calls.where((c) => c.startsWith('airDrop')), hasLength(1));
      expect(find.textContaining("AirDrop isn't available"), findsOneWidget);
    });

    testWidgets('only SpinRacks of the last month are listed, three at most',
        (t) async {
      final now = DateTime(2026, 12, 31, 15);
      await withClock(Clock.fixed(now), () async {
        final api = _Api()
          ..devices = [
            device('ua:123', now, 'Safari'),
            device('claude-lcs', now, 'Claude (LCS)'),
            device('old-app', now, 'Dart/3.11'),
            device('b', DateTime(2026, 12, 31, 9, 5), 'iPhone'),
            device('c', DateTime(2026, 12, 22)),
            device('d', DateTime(2026, 12, 21), 'iPad mini'),
            device('gone', DateTime(2026, 11, 1), 'Gone'),
          ];
        // This window's own requests are on the list too.
        await _pump(t, _status(), api: api, saved: {'device_id': 'own'});
        api.devices = [device('own', now, 'Mac'), ...api.devices];
        await t.pump(ConnectDevice.askEvery);
        await t.pump();
        expect(find.text('SpinRack  Connected just now'), findsOneWidget);
        expect(find.text('iPhone  Last connected 9:05 AM'), findsOneWidget);
        expect(find.text('iPad  Last connected Dec 22'), findsOneWidget);
        expect(find.text('and 1 more'), findsOneWidget);
        for (final no in ['Safari', 'Claude', 'Mac ', 'Gone', 'iPad mini']) {
          expect(find.textContaining('$no  '), findsNothing, reason: no);
        }
      });
    });

    testWidgets('nobody asks while the server is off or the page is hidden',
        (t) async {
      final off = _Api();
      await _pump(t, _status(state: 'stopped'), api: off);
      await t.pump(ConnectDevice.askEvery);
      expect(off.asked, 0);
      await t.pumpWidget(const SizedBox());

      final api = _Api();
      await _pump(t, _status(), api: api);
      expect(api.asked, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await t.pump(ConnectDevice.askEvery);
      expect(api.asked, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(ConnectDevice.askEvery);
      expect(api.asked, 2);
    });

    testWidgets('the typed password has its own Show', (t) async {
      await _pump(t, _status());
      await t.tap(find.text('Show'));
      await t.pump();
      expect(find.text('secret-pw'), findsOneWidget);
      expect(find.textContaining('connected device'), findsNothing);
    });

    testWidgets('Copy copies the address and the password', (t) async {
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await _pump(t, _status());
      await t.tap(find.text('Copy').at(0));
      await t.pump();
      expect(find.text('Copied'), findsOneWidget);
      await t.tap(find.text('Copy'));
      await t.pump();
      expect(find.text('Copied'), findsNWidgets(2));
      expect(copied, [_lan, 'secret-pw']);
      await t.pump(CopyButton.saidFor);
      await t.pump();
      expect(find.text('Copied'), findsNothing);
    });

    testWidgets("Get SpinRack swaps the server's code for the App Store's",
        (t) async {
      final (mac, _) = await _pump(t, _status());
      await t.tap(find.text('Show Code'));
      await t.pump();
      await t.ensureVisible(find.text('Get SpinRack'));
      await t.tap(find.text('Get SpinRack'));
      await t.pump();
      await t.pump();
      // One code on screen, and it isn't the one with the password.
      expect(codes(mac).last, 'qr $spinRackStoreUrl');
      final link = Uri.parse(spinRackStoreUrl);
      expect(link.path, '/app/id6831270255');
      expect(link.queryParameters, {
        'pt': '129074378',
        'ct': 'lcs-mac',
        'mt': '8',
      });
      expect(find.bySemanticsLabel('QR code for SpinRack in the App Store'),
          findsOneWidget);
      // What it looks like, why, and what it runs on.
      expect(find.bySemanticsLabel(RegExp('^SpinRack on an iPad')), findsOneWidget);
      for (final (_, title, _) in spinRackReasons) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.text(spinRackNeeds), findsOneWidget);
      expect(find.text(_lan), findsNothing);
      expect(find.byType(ScanSteps), findsNothing); // they are for the other code

      await t.tap(find.text('Back to My Code'));
      await t.pump();
      expect(find.byType(Image), findsNothing); // hidden again, not left open
      expect(find.text('Show Code'), findsOneWidget);
    });

    testWidgets('Get SpinRack is there while the server is off', (t) async {
      await _pump(t, _status(state: 'stopped'));
      await t.ensureVisible(find.text('Get SpinRack'));
      await t.tap(find.text('Get SpinRack'));
      await t.pump();
      await t.pump();
      expect(find.bySemanticsLabel('QR code for SpinRack in the App Store'),
          findsOneWidget);
      expect(find.text('Copy Link'), findsOneWidget);
    });

    testWidgets('without a network there is no address or QR code', (t) async {
      final (mac, _) = await _pump(t, _status(urls: const []));
      expect(find.textContaining("isn't on a network right now"), findsOneWidget);
      // The sign above says the same.
      expect(find.text("Only this Mac can read: it isn't on a network."),
          findsOneWidget);
      expect(find.text('Your devices can read from this Mac.'), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(mac.calls.where((c) => c.startsWith('qr')), isEmpty);
    });

    testWidgets('a stopped server says the code is here and offers Start',
        (t) async {
      final (mac, _) = await _pump(t, _status(state: 'stopped'));
      expect(find.textContaining('your scan code shows here'), findsOneWidget);
      expect(find.text(_lan), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(codes(mac), isEmpty);
      await t.tap(find.text('Start Server'));
      expect(mac.calls, contains('start'));
    });

    testWidgets('with no folders it offers Add Folder… instead', (t) async {
      final (mac, _) =
          await _pump(t, _status(state: 'stopped', folders: const []));
      expect(find.text('Start Server'), findsNothing);
      await t.tap(find.text('Add Folder…').first);
      expect(mac.calls, contains('addFolder'));
    });

    /// Closes what is open, or the next test finds the panel still up.
    Future<void> closeAll(WidgetTester t) async {
      while (find.text('Close').evaluate().isNotEmpty) {
        await t.tap(find.text('Close').last);
        await t.pumpAndSettle();
      }
    }

    testWidgets('on two networks you pick by name; on one there is no choice',
        (t) async {
      const wifi = MacNetwork(id: 'en0', name: 'Wi-Fi', url: _lan, used: true);
      const vpn = MacNetwork(
          id: 'utun4', name: 'VPN', url: 'http://10.8.0.2:18081', vpn: true);
      await _pump(t, _status(networks: const [wifi]));
      expect(find.text('Wi-Fi'), findsNothing);
      await t.pumpWidget(const SizedBox());

      final (mac, _) = await _pump(t, _status(networks: const [wifi, vpn]));
      expect(find.text(_lan), findsOneWidget);
      expect(find.text(vpn.url), findsNothing);
      await t.tap(find.text('VPN'));
      expect(mac.calls, contains('network utun4'));
      await t.pumpWidget(const SizedBox());

      // The Mac has kept the pick and marks it.
      await _pump(
          t,
          _status(networks: [
            const MacNetwork(id: 'en0', name: 'Wi-Fi', url: _lan),
            MacNetwork(
                id: vpn.id, name: vpn.name, url: vpn.url, vpn: true, used: true),
          ]));
      expect(find.text(vpn.url), findsOneWidget);
      expect(find.text(_lan), findsNothing);
      expect(find.text('Only for a device on the same VPN.'), findsOneWidget);
    });

    testWidgets("the Mac's name is offered, and checked by its number",
        (t) async {
      const wifi = MacNetwork(id: 'en0', name: 'Wi-Fi', url: _lan);
      const name = MacNetwork(
          id: 'name',
          name: 'Name',
          url: 'http://Mac-mini.local:18081',
          lasting: true);
      final (mac, _) = await _pump(t, _status(networks: const [wifi, name]));
      expect(find.text(_lan), findsOneWidget); // never the name by itself
      await t.tap(find.text('Name'));
      expect(mac.calls, contains('network name'));
      await t.pumpWidget(const SizedBox());

      final asked = <String>[];
      await _pump(
          t,
          _status(networks: [
            wifi,
            MacNetwork(
                id: name.id,
                name: name.name,
                url: name.url,
                lasting: true,
                used: true),
          ]), connection: MockClient((r) async {
        asked.add(r.url.host);
        return http.Response('ok\nversion: 1\n', 200);
      }));
      expect(find.text(name.url), findsOneWidget);
      expect(find.textContaining(oldSpinRackWarning), findsOneWidget);
      await t.tap(find.text('Check Connection'));
      await t.pump();
      await t.pump();
      // Looking up a .local name makes macOS ask about the local network.
      expect(asked.toSet(), {'192.168.1.5'});
    });

    testWidgets('Check Connection says what is wrong, or that all is well',
        (t) async {
      var takes = 'other';
      final client = MockClient((r) async {
        expect('${r.url}', startsWith(_lan)); // the address in the code
        if (r.url.path == '/healthz') {
          return http.Response('ok\nversion: 1\n', 200);
        }
        final ok = r.headers['Authorization'] ==
            'Basic ${base64.encode(utf8.encode('spinrack:$takes'))}';
        return http.Response('{}', ok ? 200 : 401);
      });
      await _pump(t, _status(), connection: client);
      await t.tap(find.text('Check Connection'));
      await t.pump();
      await t.pump();
      expect(find.text(ConnectionFault.password.title), findsOneWidget);
      takes = 'secret-pw';
      await t.tap(find.text('Check Connection'));
      await t.pump();
      await t.pump();
      expect(find.text(ConnectionFault.password.title), findsNothing);
      expect(find.text('This Mac is ready'), findsOneWidget);
    });

    testWidgets("Can't connect? goes through the usual causes", (t) async {
      await _pump(t, _status());
      await t.tap(find.text("Can't connect?"));
      await t.pumpAndSettle();
      for (final (title, line) in cantConnectReasons) {
        expect(find.text(title), findsOneWidget);
        expect(find.text(line), findsOneWidget);
      }
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.text('A VPN'), findsNothing);
      // The scan code's own panel has it too.
      unawaited(showScanCode(t.element(find.byType(MacServerScreen))));
      await t.pumpAndSettle();
      await t.tap(find.descendant(
          of: find.byType(Dialog), matching: find.text("Can't connect?")));
      await t.pumpAndSettle();
      expect(find.text('A VPN'), findsOneWidget);
      await closeAll(t);
    });

    testWidgets('No camera? six digits, gone when the panel closes', (t) async {
      final api = _Api();
      await _pump(t, _status(), api: api);
      expect(api.codes, 0); // none until someone asks
      await t.tap(find.text('No camera?'));
      await t.pumpAndSettle();
      expect(find.text('042 711'), findsOneWidget);
      expect(find.text('$_lan/connect'), findsOneWidget);
      expect(find.textContaining('until 3:14 PM'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(api.asks.last, 'DELETE /devices/code');
      await closeAll(t);
    });

    testWidgets('the digits go once they are used, guessed at or too old',
        (t) async {
      final api = _Api();
      await _pump(t, _status(), api: api);
      await t.tap(find.text('No camera?'));
      await t.pumpAndSettle();
      for (final (i, (state, line)) in const [
        ('used', 'The digits were used.'),
        ('too_many_tries', 'wrong digits five times'),
        ('expired', 'five minutes are over'),
      ].indexed) {
        expect(find.text('042 71${i + 1}'), findsOneWidget);
        api.codeState = state;
        await t.pump(SixDigits.askEvery);
        await t.pump();
        expect(find.textContaining('042 71'), findsNothing);
        expect(find.textContaining(line), findsOneWidget);
        api.codeState = 'waiting';
        await t.tap(find.text('New Digits'));
        await t.pumpAndSettle();
      }
      await closeAll(t);
    });

    testWidgets('an older server has no digits, and one in trouble says so',
        (t) async {
      final api = _Api()..keyError = 404;
      await _pump(t, _status(), api: api);
      await t.tap(find.text('No camera?'));
      await t.pumpAndSettle();
      expect(find.textContaining("can't do that yet"), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(api.asks, isNot(contains('DELETE /devices/code')));
      api.keyError = 500;
      await t.tap(find.text('No camera?'));
      await t.pumpAndSettle();
      api.keyError = null;
      await t.tap(find.text('Try Again'));
      await t.pumpAndSettle();
      expect(find.text('042 711'), findsOneWidget);
      await closeAll(t);
    });

    const wifi = MacNetwork(id: 'en0', name: 'Wi-Fi', url: _lan, used: true);
    const tail = MacNetwork(
        id: 'utun4', name: 'VPN', url: 'http://100.101.2.3:18081', vpn: true);

    test('Tailscale is a tunnel with one of its numbers', () {
      MacNetwork net(String id, String ip, {bool vpn = true}) =>
          MacNetwork(id: id, name: 'VPN', url: 'http://$ip:8081', vpn: vpn);
      expect(tail.tailscale, isTrue);
      expect(tail.shownName, 'Tailscale');
      expect(net('utun3', '10.8.0.2').tailscale, isFalse); // a work VPN
      expect(net('utun3', '100.63.0.1').tailscale, isFalse);
      expect(net('utun3', '100.128.0.1').tailscale, isFalse);
      // A hotspot of a mobile carrier uses the same numbers.
      expect(net('en0', '100.72.0.9').tailscale, isFalse);
      expect(net('name', 'Mac-mini.local', vpn: false).tailscale, isFalse);
    });

    testWidgets('Away from Home without Tailscale says how to get it',
        (t) async {
      final (mac, _) = await _pump(t, _status(networks: const [wifi]));
      await t.tap(find.text('Away from Home'));
      await t.pumpAndSettle();
      expect(find.textContaining('another VPN'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      await t.tap(find.text('Get Tailscale'));
      expect(mac.calls, contains('open $tailscaleUrl'));
      await closeAll(t);
    });

    testWidgets('with Tailscale: its address, and a code with its own key',
        (t) async {
      final api = _Api();
      final (mac, _) =
          await _pump(t, _status(networks: const [wifi, tail]), api: api);
      mac.sleepSays = 'AC Power:\n sleep 10\n';
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      await t.tap(find.text('Away from Home'));
      await t.pumpAndSettle();
      final panel = find.byType(AwayFromHome);
      Finder inPanel(Finder f) => find.descendant(of: panel, matching: f);
      expect(inPanel(find.text(tail.url)), findsOneWidget);
      expect(inPanel(find.text('Keep It Awake')), findsOneWidget);
      expect(codes(mac), isEmpty);
      await t.tap(inPanel(find.text('Show Code')));
      await t.pumpAndSettle();
      expect(codes(mac), ['qr ${serverCodeText(tail.url, 'lcs-key1')}']);
      await t.pump(ConnectDevice.showFor);
      expect(inPanel(find.byType(Image)), findsNothing);
      // Nothing of the Mac was changed: the home address is still the one used.
      expect(mac.calls.where((c) => c.startsWith('network')), isEmpty);
      await closeAll(t);
    });

    testWidgets("Can't connect? is only there with a code", (t) async {
      await _pump(t, _status(state: 'stopped'));
      expect(find.text("Can't connect?"), findsNothing);
    });

    final busy = _status(
        state: 'stopped',
        detail: 'Port 8081 is in use by another app.',
        problem: 'port',
        suggestedPort: 8082);

    testWidgets('the scan code panel says why the server is off', (t) async {
      final (mac, _) = await _pump(t, busy);
      unawaited(showScanCode(t.element(find.byType(MacServerScreen))));
      await t.pumpAndSettle();
      Finder inPanel(String s) =>
          find.descendant(of: find.byType(Dialog), matching: find.text(s));
      expect(inPanel('Port 8081 is in use by another app.'), findsOneWidget);
      expect(inPanel('Start Server'), findsNothing);
      await t.tap(inPanel('Use port 8082'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Port 8082'));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget); // the same panel, no second
      expect(mac.calls, containsAllInOrder(['setPort 8082', 'start']));
      await closeAll(t);
    });

    testWidgets('on the Server page the reason shows once', (t) async {
      await _pump(t, busy);
      expect(find.text('Port 8081 is in use by another app.'), findsOneWidget);
      expect(find.text('Use port 8082'), findsOneWidget);
      expect(find.text('Start Server'), findsNothing);
      expect(find.textContaining("The server can't start."), findsOneWidget);
    });

    testWidgets('a folder that is refused says why, here and on the page',
        (t) async {
      final (mac, _) =
          await _pump(t, _status(state: 'stopped', folders: const []));
      mac.refuseFolder = 'No permission.';
      Future<void> refused(Finder button) async {
        await t.tap(button);
        await t.pumpAndSettle();
        expect(find.text('No permission.'), findsOneWidget);
        await t.tap(find.text('OK'));
        await t.pumpAndSettle();
      }

      expect(find.text('Add Folder…'), findsNWidgets(2));
      await refused(find.text('Add Folder…').first);
      await refused(find.text('Add Folder…').last);
      unawaited(showScanCode(t.element(find.byType(MacServerScreen))));
      await t.pumpAndSettle();
      await refused(find.descendant(
          of: find.byType(Dialog), matching: find.text('Add Folder…')));
      await closeAll(t);
    });

    testWidgets('Show Scan Code… opens it over any page, once', (t) async {
      final (mac, _) = await _pump(t, _status());
      final page = t.element(find.byType(MacServerScreen));
      unawaited(showScanCode(page));
      unawaited(showScanCode(page));
      await t.pumpAndSettle();
      final panel = find.byType(Dialog);
      expect(panel, findsOneWidget);
      await t.tap(
          find.descendant(of: panel, matching: find.text('Show Code')));
      await t.pump();
      await t.pump();
      expect(codes(mac), ['qr $withKey']); // never the password
      await t.tap(find.descendant(of: panel, matching: find.text('Close')));
      await t.pumpAndSettle();
      expect(panel, findsNothing);
    });
  });

  testWidgets('copy-locked ePUBs are named, with why they are missing', (t) async {
    await _pump(t, _status(),
        api: _Api()..locked = ['A.epub', 'B.epub', 'C.epub', 'D.epub', 'E.epub']);
    expect(
        find.text("A.epub, B.epub, C.epub and 2 more aren't listed: the stores "
            'they came from copy-locked them.'),
        findsOneWidget);
    expect(lockedEpubsLine(['A.epub']),
        "A.epub isn't listed: the store it came from copy-locked it.");
  });

  group("comics that can't be read", () {
    const bad = UnreadableComic(
        path: '/Users/me/Comics/Saga/Saga 001.cbz',
        text: 'This comic is damaged.');

    testWidgets('are listed with the reason and their file', (t) async {
      final (mac, _) = await _pump(t, _status(),
          api: _Api()
            ..locked = ['A.epub']
            ..unreadable = [bad]
            ..unreadableCount = 3);
      expect(find.textContaining('copy-locked'), findsNothing);
      await t.tap(find.text("3 comics can't be read in full"));
      await t.pumpAndSettle();
      expect(find.text('Saga 001.cbz'), findsOneWidget);
      expect(find.text('This comic is damaged.'), findsOneWidget);
      expect(find.text('And 2 more.'), findsOneWidget);
      await t.tap(find.text('Show in Finder'));
      expect(mac.calls, contains('reveal ${bad.path}'));
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(find.text('Saga 001.cbz'), findsNothing);
    });

    testWidgets('200 of them scroll in the smallest window', (t) async {
      await _pump(t, _status(),
          size: const Size(960, 640),
          api: _Api()
            ..unreadable = List.filled(200, bad)
            ..unreadableCount = 200);
      final link = find.text("200 comics can't be read in full");
      await t.ensureVisible(link);
      await t.tap(link);
      await t.pumpAndSettle();
      expect(find.text('Close').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('none shows nothing', (t) async {
      await _pump(t, _status(), api: _Api()..unreadable = []);
      expect(find.textContaining("can't be read in full"), findsNothing);
    });

    test('come from the status, which an older LCS sends without them', () {
      final s = ScanStatus.fromJson({
        'unreadable_comics': [
          {'id': 'x', 'series_id': 's', 'path': bad.path, 'code': 'damaged', 'text': bad.text}
        ],
        'unreadable_comic_count': 1,
      });
      expect(s.unreadable!.single.name, 'Saga 001.cbz');
      expect(s.unreadable!.single.text, bad.text);
      expect(s.unreadableCount, 1);
      expect(ScanStatus.fromJson({}).unreadable, isNull);
    });
  });

  testWidgets('annual folders inside other series are counted', (t) async {
    await _pump(t, _status(), api: _Api()..tucked = 3);
    expect(
        find.text('3 folders of annuals and specials are shown inside other series, so '
            "they aren't counted as series."),
        findsOneWidget);
    expect(tuckedAnnualsLine(1), startsWith('1 folder of annuals or specials is shown'));
    expect(ScanStatus.fromJson({'tucked_annuals': 3}).tuckedAnnuals, 3);
    expect(ScanStatus.fromJson({}).tuckedAnnuals, 0);

    await _pump(t, _status());
    expect(find.textContaining('of annuals'), findsNothing);
  });

  group('the sign', () {
    testWidgets('counts the series and dates the last scan', (t) async {
      final now = DateTime(2026, 12, 24, 19, 0);
      await withClock(Clock.fixed(now), () async {
        await _pump(t, _status(),
            library: [_series('Saga'), _series('Echo')],
            api: _Api()..lastScan = DateTime(2026, 12, 24, 18, 12));
        expect(find.text('2 series on the shelves. Last scan 6:12 PM.'),
            findsOneWidget);
      });
    });

    testWidgets('an older scan shows its day', (t) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 24)), () async {
        await _pump(t, _status(),
            api: _Api()..lastScan = DateTime(2026, 12, 22, 18, 12));
        expect(find.text('Last scan Dec 22.'), findsOneWidget);
      });
    });

    testWidgets('remembers the last scan when the server restarts', (t) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 24, 19)), () async {
        final (_, c) = await _pump(t, _status(),
            api: _Api()..lastScan = DateTime(2026, 12, 24, 18, 12));
        final prefs = c.read(sharedPrefsProvider);
        final saved = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
        await t.pumpWidget(const SizedBox());
        await _pump(t, _status(),
            saved: saved, api: _Api()..lastScan = DateTime.utc(1));
        expect(find.text('Last scan 6:12 PM.'), findsOneWidget);
      });
    });

    testWidgets("says nothing about a scan it can't date", (t) async {
      for (final api in [
        _Api(),
        _Api()..lastScan = DateTime.utc(1), // Go's zero time: never
        _Api()..fail = true,
      ]) {
        await _pump(t, _status(), api: api);
        expect(find.textContaining('Last scan'), findsNothing);
        await t.pumpWidget(const SizedBox());
      }
    });

    for (final size in const [Size(500, 900), Size(704, 640), Size(1700, 1000)]) {
      testWidgets('fits $size in every state', (t) async {
        for (final state in ['running', 'scanning', 'starting', 'offline', 'stopped']) {
          await _pump(t, _status(state: state, scanned: 1, total: 2),
              size: size, library: [for (var i = 0; i < 30; i++) _series('S$i')]);
          expect(t.takeException(), isNull, reason: state);
          await t.pumpWidget(const SizedBox());
        }
      });
    }
  });

  group('just in', () {
    testWidgets('newest first, and a click opens it in Series', (t) async {
      final (_, c) = await _pump(t, _status(), library: [
        _series('Old', added: '2026-11-01T00:00:00Z'),
        _series('New', added: '2026-12-20T00:00:00Z'),
        _series('Before dates', added: '1970-01-01T00:00:00Z'),
      ]);
      expect(find.text('Just in'), findsOneWidget);
      expect(find.byKey(const ValueKey('just-in-Before dates')), findsNothing);
      final fresh = find.byKey(const ValueKey('just-in-New'));
      expect(t.getTopLeft(fresh).dx,
          lessThan(t.getTopLeft(find.byKey(const ValueKey('just-in-Old'))).dx));
      await t.tap(fresh);
      expect(c.read(navigationProvider), NavDestination.library);
      expect(c.read(desktopSeriesProvider), 'New');
    });

    testWidgets('a series with new issues is first and says which', (t) async {
      NewIssue issue(String name, String at) =>
          (id: name, at: DateTime.parse(at), name: name);
      await _pump(t, _status(), library: [
        _series('Whole', added: '2026-12-20T00:00:00Z'),
        _series('One', added: '1970-01-01T00:00:00Z'),
        _series('More', added: '2020-01-01T00:00:00Z'),
      ], newIssues: {
        'Whole': [issue('#1', '2026-12-20T00:00:00Z')],
        'One': [issue('#12', '2026-12-30T00:00:00Z')],
        'More': [
          issue('#1', '2026-11-01T00:00:00Z'),
          issue('#2', '2026-12-24T00:00:00Z'),
          issue('#3', '2026-12-25T00:00:00Z'),
        ],
      });
      double x(String id) => t.getTopLeft(find.byKey(ValueKey('just-in-$id'))).dx;
      expect(x('One'), lessThan(x('More')));
      expect(x('More'), lessThan(x('Whole')));
      expect(find.text('#12'), findsOneWidget);
      expect(find.text('2 new'), findsOneWidget);
      expect(find.text('#1'), findsNothing);
      expect(find.bySemanticsLabel('One, new: #12'), findsOneWidget);
      expect(find.bySemanticsLabel('Whole'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('an empty library has no shelf', (t) async {
      await _pump(t, _status());
      expect(find.text('Just in'), findsNothing);
    });
  });

  group('folders', () {
    testWidgets('lists each with its state and how many series it has',
        (t) async {
      await _pump(
          t,
          _status(folders: const [
            _on,
            _off,
            MacFolder(
                path: '/Volumes/RO', online: true, writable: false, hasComics: false),
          ]),
          library: [_series('Saga'), _series('Echo'), _series('X', folder: '/Else')]);
      expect(find.text('/Users/me/Comics'), findsOneWidget);
      expect(find.text('2 series, online'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('No comics found, online'), findsOneWidget);
    });

    test("a folder counts only what's in it", () {
      final all = [
        _series('a', folder: '/C'),
        _series('b', folder: '/C/Sub'),
        _series('c', folder: '/Comics'),
      ];
      expect(seriesInFolder(all, '/C'), 2);
      expect(seriesInFolder(all, '/C/a'), 1);
      expect(seriesInFolder(all, '/None'), 0);
    });

    testWidgets('Scan Now starts a scan, once', (t) async {
      final api = _Api()..busy = true;
      await _pump(t, _status(), api: api);
      await t.tap(find.text('Scan Now'));
      await t.pump();
      await t.pump();
      expect(api.calls, ['scan']);
      expect(find.text('Scan Now'), findsNothing);

      // It can be stopped, once.
      expect(find.text('Stop Scan'), findsOneWidget);
      await t.tap(find.text('Stop Scan'));
      await t.pump();
      expect(api.calls, ['scan', 'stop scan']);
      api
        ..busy = false
        ..stopped = true;
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(find.text('Scan Now'), findsOneWidget);
      expect(find.text('The last scan was stopped. What it found stays.'),
          findsOneWidget);
      await t.pumpWidget(const SizedBox()); // ends the polling
    });

    testWidgets('a scan that fails says so and can be tried again', (t) async {
      final api = _Api()..fail = true;
      await _pump(t, _status(), api: api);
      await t.tap(find.text('Scan Now'));
      await t.pump();
      expect(find.text("Couldn't scan. Try again."), findsOneWidget);
      await t.tap(find.text('Scan Now'));
      expect(api.calls, ['scan', 'scan']);
    });

    testWidgets('no scan while the server is stopped', (t) async {
      final api = _Api();
      await _pump(t, _status(state: 'stopped'), api: api);
      await t.tap(find.text('Scan Now'));
      expect(api.calls, isEmpty);
    });

    testWidgets('a folder menu shows it in Finder; offline it only removes',
        (t) async {
      final (mac, _) = await _pump(t, _status(folders: const [_on, _off]));
      await t.tap(find.byTooltip('Options for ${_on.path}'));
      await t.pumpAndSettle();
      await t.tap(find.text('Show in Finder'));
      await t.pumpAndSettle();
      expect(mac.calls, contains('reveal ${_on.path}'));
      await t.tap(find.byTooltip('Options for ${_off.path}'));
      await t.pumpAndSettle();
      expect(find.text('Show in Finder'), findsNothing);
      expect(find.text('Remove…'), findsOneWidget);
    });

    const lost = MacFolder(path: '/Volumes/B', online: false, share: true);

    testWidgets('a lost share can be reconnected', (t) async {
      final (mac, _) = await _pump(t, _status(folders: const [_on, lost]));
      await t.tap(find.text('Reconnect'));
      expect(mac.calls, contains('reconnect /Volumes/B'));
    });

    testWidgets('while it connects the button waits', (t) async {
      final (mac, _) = await _pump(
          t,
          _status(folders: const [
            _on,
            MacFolder(
                path: '/Volumes/B', online: false, share: true, connecting: true)
          ]));
      await t.tap(find.text('Connecting…'));
      expect(mac.calls.where((c) => c.startsWith('reconnect')), isEmpty);
    });

    testWidgets('a share macOS has no login for goes to Finder', (t) async {
      final (mac, _) = await _pump(
          t,
          _status(folders: const [
            _on,
            MacFolder(path: '/Volumes/B', online: false, share: true, why: 'login')
          ]));
      await t.tap(find.text('Connect in Finder'));
      expect(mac.calls, contains('finder /Volumes/B'));
    });

    testWidgets('a server that hung says so until it is read', (t) async {
      final now = DateTime.now();
      final (mac, _) = await _pump(t,
          _status(frozeAt: DateTime(now.year, now.month, now.day, 18, 12)));
      expect(find.text('LCS restarted its server'), findsOneWidget);
      expect(find.text('It had stopped answering at 6:12 PM.'), findsOneWidget);
      await t.tap(find.text('OK'));
      expect(mac.calls, contains('dismissFroze'));
    });

    testWidgets('the sign says what a slow start waits for', (t) async {
      await _pump(
          t, _status(state: 'starting', detail: 'Checking your comics folders…'));
      expect(find.textContaining('Checking your comics folders…'), findsOneWidget);
    });

    testWidgets('adding a folder that is there already says so', (t) async {
      final (mac, _) = await _pump(t, _status());
      mac.listed = [_on];
      await t.tap(find.text('Add Folder…'));
      await t.pumpAndSettle();
      expect(find.text('This folder is already in LCS'), findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('This folder is already in LCS'), findsNothing);
    });

    testWidgets('adding one that is offline offers to reconnect it', (t) async {
      final (mac, _) = await _pump(t, _status());
      mac.listed = [lost];
      await t.tap(find.text('Add Folder…'));
      await t.pumpAndSettle();
      expect(find.textContaining('Its drive is offline.'), findsOneWidget);
      await t.tap(find.text('Reconnect'));
      await t.pumpAndSettle();
      expect(mac.calls, contains('reconnect /Volumes/B'));
    });

    testWidgets('Add Folder… opens the picker', (t) async {
      final (mac, _) = await _pump(t, _status());
      await t.tap(find.text('Add Folder…'));
      expect(mac.calls, contains('addFolder'));
    });

    testWidgets('Remove asks first', (t) async {
      final (mac, _) = await _pump(t, _status());
      await t.tap(find.byTooltip('Options for /Users/me/Comics'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove…'));
      await t.pumpAndSettle();
      expect(find.textContaining("Your files aren't touched."), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(mac.calls.where((c) => c.startsWith('remove')), isEmpty);

      await t.tap(find.byTooltip('Options for /Users/me/Comics'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove…'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Remove'));
      await t.pumpAndSettle();
      expect(mac.calls, contains('remove /Users/me/Comics'));
    });
  });

  group('the comic being read', () {
    final series = SeriesDetail.fromJson({
      'id': 's1',
      'name': 'Saga',
      'cover_url': '',
      'issues': [
        {
          'id': 'c4', 'name': 'Saga 004.cbz', 'number': '4', 'cover_url': '',
          'status': 'in_progress', 'current_page': 11, 'total_pages': 24,
        },
      ],
    });

    testWidgets('has a card with its page and Continue', (t) async {
      await _pump(t, _status(), last: (series: series, issue: series.issues.single));
      expect(find.text('Keep reading'), findsOneWidget);
      expect(find.text('Saga #4'), findsOneWidget);
      expect(find.text('Page 12 of 24'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
    });

    testWidgets('none: no card', (t) async {
      await _pump(t, _status());
      expect(find.text('Keep reading'), findsNothing);
      expect(find.text('Continue'), findsNothing);
    });

    test('is the last one with a page turned, and goes once finished', () async {
      final db = MirrorDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      Map<String, Object> place(String id, int page, int day) => {
            'comic_id': id, 'current_page': page, 'total_pages': 20,
            'updated_at': '2026-12-0${day}T00:00:00Z',
          };
      Future<void> sync(List<Map<String, Object>> progress) =>
          db.applySync(SyncResponse.fromJson({
            'server_time': 5000,
            'series': [
              {
                'id': 's1', 'name': 'Saga', 'cover_url': '',
                'issues': [
                  for (final n in [1, 2, 3])
                    {'id': 'c$n', 'name': 'Saga $n.cbz', 'number': '$n', 'cover_url': '', 'status': 'unread'},
                ],
              }
            ],
            'progress': progress,
            'series_ids': ['s1'],
            'progress_ids': [for (final p in progress) p['comic_id']],
          }));
      await sync([place('c1', 4, 1), place('c2', 9, 2), place('c3', 0, 3)]);
      final c = ProviderContainer(overrides: [
        mirrorDbProvider.overrideWithValue(db),
        macNoFoldersProvider.overrideWithValue(false),
      ]);
      addTearDown(c.dispose);
      final seen = <String?>[];
      c.listen(continueProvider, (_, v) => seen.add(v.value?.issue.id),
          fireImmediately: true);
      Future<void> until(String? id) async {
        for (var i = 0; i < 100 && (seen.isEmpty || seen.last != id); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(seen.last, id);
      }

      await until('c2');
      expect(c.read(continueProvider).value!.issue.currentPage, 9);
      await sync([place('c1', 4, 1), place('c2', 20, 4)]);
      await until('c1');
      await sync([place('c1', 20, 5), place('c2', 20, 4)]);
      await until(null);
    });
  });

  SeenDevice seen(String id, String name) => SeenDevice(
      id: id, name: name, lastSeen: clock.now(), userAgent: 'Dart/3.11');
  DeviceRead read(DateTime at, {bool reading = false}) =>
      (at: at, title: 'Saga #12', reading: reading);

  group('stopping while someone reads', () {
    testWidgets('names the device, and Cancel leaves the server on', (t) async {
      final api = _Api()
        ..devices = [seen('a', 'Living Room iPad'), seen('b', 'iPhone')]
        ..reads = {
          'a': read(clock.now(), reading: true),
          'b': read(clock.now()),
        };
      final (mac, _) = await _pump(t, _status(), api: api);
      await t.tap(find.text('Stop'));
      await t.pumpAndSettle();
      expect(find.text('Stop the server?'), findsOneWidget);
      expect(find.textContaining('Someone is reading on “Living Room iPad”.'),
          findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(mac.calls, isNot(contains('stop')));
      await t.tap(find.text('Stop'));
      await t.pumpAndSettle();
      await t.tap(find.descendant(
          of: find.byType(AlertDialog), matching: find.text('Stop')));
      await t.pumpAndSettle();
      expect(mac.calls, contains('stop'));
    });

    test('in words, for one, two and more', () {
      expect(stopQuestion([]), isNull);
      expect(stopQuestion(['A', 'B']), startsWith('“A” and “B” are being read on.'));
      expect(stopQuestion(['A', 'B', 'C']), startsWith('3 devices are being read on.'));
    });
  });

  group('a slow start', () {
    testWidgets('without an answer: the log and a restart', (t) async {
      final (mac, _) =
          await _pump(t, _status(state: 'starting', slowStart: 'silent'));
      expect(find.text('The server is taking long to start'), findsOneWidget);
      await t.tap(find.text('Show Logs'));
      await t.tap(find.text('Restart'));
      expect(mac.calls, containsAllInOrder(['showLogs', 'restart']));
    });

    testWidgets('while it gets the library ready: no restart', (t) async {
      await _pump(t, _status(state: 'starting', slowStart: 'preparing'));
      expect(find.text('LCS is getting your library ready'), findsOneWidget);
      expect(find.text('Restart'), findsNothing);
    });
  });

  testWidgets("the app that has LCS's port is named", (t) async {
    await _pump(
        t,
        _status(
            state: 'stopped',
            detail: 'Docker Desktop uses port 8081.',
            suggestedPort: 8082,
            portApp: 'Docker Desktop'));
    expect(find.textContaining('Quit Docker Desktop and LCS starts by itself'),
        findsOneWidget);
  });

  testWidgets('an offline folder says since when, and when it last worked',
      (t) async {
    await withClock(Clock.fixed(DateTime(2026, 12, 31, 9)), () async {
      MacFolder away(DateTime? since, DateTime? last) => MacFolder(
          path: '/Volumes/NAS/Comics',
          online: false,
          offlineSince: since,
          lastSeen: last);
      final ten = DateTime(2026, 12, 31, 2, 10);
      for (final (f, says) in [
        (away(null, null), null),
        (away(ten, ten), 'Offline since 2:10 AM.'),
        (
          away(DateTime(2026, 12, 30, 8), DateTime(2026, 12, 29, 23, 5)),
          'Offline since Dec 30 at 8:00 AM. It last worked on Dec 29 at 11:05 PM.'
        ),
      ]) {
        await _pump(t, _status(folders: [_on, f]));
        expect(find.textContaining('Offline since'),
            says == null ? findsNothing : findsOneWidget);
        if (says != null) expect(find.textContaining(says), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      }
    });
  });

  group('the scan code', () {
    testWidgets("carries the Mac's name", (t) async {
      final (mac, _) = await _pump(t, _status(macName: 'Studio'));
      await t.tap(find.text('Show Code'));
      await t.pump();
      final code = mac.calls.firstWhere((c) => c.startsWith('qr '));
      expect(scannedServer(code.substring(3))?.name, 'Studio');
    });

    testWidgets("that can't be drawn says so and tries again", (t) async {
      final (mac, _) = await _pump(t, _status());
      mac.noCode = true;
      await t.tap(find.text('Show Code'));
      await t.pump();
      await t.pump();
      expect(find.text("Couldn't draw the code."), findsOneWidget);
      expect(t.takeException(), isNull);
      mac.noCode = false;
      await t.tap(find.text('Try Again'));
      await t.pump();
      await t.pump();
      expect(find.text("Couldn't draw the code."), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('opens large, fits the smallest window, and hides with the code',
        (t) async {
      await _pump(t, _status(), size: const Size(960, 640));
      await t.ensureVisible(find.text('Show Code'));
      await t.pump();
      await t.tap(find.text('Show Code'));
      await t.pump();
      await t.pump();
      Future<void> open() async {
        await t.tap(find.byType(Image));
        await t.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
      }

      await open();
      expect(t.getSize(find.byType(Image).last).width, greaterThan(400));
      expect(t.takeException(), isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Hide Code'), findsOneWidget);

      await open();
      await t.pump(ConnectDevice.showFor);
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets("its panel has the offline folder's button", (t) async {
      final (mac, _) = await _pump(
          t, _status(state: 'offline', problem: 'offline', folders: const [_off]));
      unawaited(showScanCode(t.element(find.byType(MacServerScreen))));
      await t.pumpAndSettle();
      await t.tap(find.descendant(
          of: find.byType(Dialog), matching: find.text('Retry')));
      expect(mac.calls, contains('retry'));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
    });

    testWidgets('Use Another App has the catalog address', (t) async {
      await _pump(t, _status());
      await t.tap(find.text('Use Another App'));
      await t.pumpAndSettle();
      expect(find.text('$_lan/opds/'), findsOneWidget);
      expect(find.text('spinrack'), findsOneWidget);
      expect(find.text('secret-pw'), findsNothing);
    });
  });

  group('the connect card', () {
    testWidgets('is one line once a device has read, from the next visit on',
        (t) async {
      final api = _Api()..devices = [seen('a', 'iPad')];
      final (_, c) = await _pump(t, _status(), api: api);
      await t.pump();
      expect(find.text('Connect a Device'), findsNothing); // only connected

      api.reads = {'a': read(clock.now(), reading: true)};
      // What they read is asked less often than who is there.
      await withClock(Clock.fixed(clock.now().add(const Duration(seconds: 30))),
          () => c.read(connectedDevicesProvider.notifier).refresh());
      await t.pump();
      expect(find.text('Connect a Device'), findsNothing,
          reason: 'never while it is looked at');

      c.read(navigationProvider.notifier).go(NavDestination.library);
      await t.pump();
      expect(find.textContaining('iPad  Reading Saga #12'), findsOneWidget);
      expect(find.text('Read on your iPad or iPhone'), findsNothing);
      expect(find.text('Folders'), findsOneWidget);

      await t.tap(find.text('Connect a Device'));
      await t.pump();
      expect(find.text('Show Code'), findsOneWidget);
      // It stays open while the devices are asked again.
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(find.text('Show Code'), findsOneWidget);

      // The next start opens on the one line at once.
      final prefs = c.read(sharedPrefsProvider);
      final saved = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
      await t.pumpWidget(const SizedBox());
      await _pump(t, _status(), saved: saved, api: api);
      expect(find.text('Connect a Device'), findsOneWidget);
      // Nobody came by for a month: the whole card again.
      api.devices = [];
      await t.pump(ConnectDevice.askEvery);
      await t.pump();
      expect(find.text('Show Code'), findsOneWidget);
    });
  });

  group('scans', () {
    testWidgets('the sign says when the next one is', (t) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 24, 19)), () async {
        for (final (next, says) in [
          (DateTime(2026, 12, 24, 19, 12), 'Next scan 7:12 PM.'),
          (DateTime(2026, 12, 25, 2), 'Next scan Dec 25, 2:00 AM.'),
          (DateTime(2026, 12, 24, 18), 'The next scan starts soon.'),
          (null, 'Scans start by hand.'),
        ]) {
          await _pump(t, _status(),
              api: _Api()
                ..saysNext = true
                ..nextScan = next);
          expect(find.textContaining(says), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        }
        await _pump(t, _status(),
            api: _Api()
              ..saysNext = true
              ..waitsForPower = true
              ..nextScan = DateTime(2026, 12, 24, 18));
        expect(find.textContaining('when this Mac is plugged in.'),
            findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await _pump(t, _status());
        expect(find.textContaining('Next scan'), findsNothing);
      });
    });

    testWidgets("one the server did by itself between two looks shows its time",
        (t) async {
      final api = _Api()..lastScan = DateTime(2026, 12, 22, 18);
      final (_, c) = await _pump(t, _status(), api: api);
      expect(find.textContaining('Last scan Dec 22.'), findsOneWidget);
      api.lastScan = DateTime(2026, 12, 23, 18);
      (c.read(macServerProvider.notifier) as _FixedStatus)
          .now(_status(lastScan: DateTime(2026, 12, 23, 18)));
      await t.pump();
      await t.pump();
      expect(find.textContaining('Last scan Dec 23.'), findsOneWidget);
    });

    testWidgets('Scan This Folder scans that one and says what it found',
        (t) async {
      final api = _Api();
      await _pump(t, _status(folders: const [_on, _off]), api: api);
      await t.tap(find.byTooltip('Options for ${_off.path}'));
      await t.pumpAndSettle();
      expect(find.text('Scan This Folder'), findsNothing);
      await t.tapAt(Offset.zero);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Options for ${_on.path}'));
      await t.pumpAndSettle();
      api.folderScan = FolderScan(path: _on.path, newIssues: 2);
      await t.tap(find.text('Scan This Folder'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(api.calls, ['scan ${_on.path}']);
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    });

    test('of a folder, in words', () {
      expect(folderScanLine(const FolderScan(path: '/a/Comics', newIssues: 2)),
          '2 new issues in Comics.');
      expect(folderScanLine(const FolderScan(path: '/a/Comics')),
          'Nothing new in Comics.');
      expect(folderScanLine(const FolderScan(path: '/a/Comics', failed: true)),
          "Couldn't scan Comics. Is its drive connected?");
      expect(folderScanLine(const FolderScan(path: '/a/Comics', stopped: true)),
          startsWith('Scan stopped.'));
    });
  });

  testWidgets('read-only is explained', (t) async {
    await _pump(
        t,
        _status(folders: const [
          MacFolder(
              path: '/Volumes/RO', online: true, writable: false, hasComics: true)
        ]));
    await t.tap(find.text('Read-only'));
    await t.pumpAndSettle();
    expect(find.text(readOnlyNote), findsOneWidget);
  });

  testWidgets('a long folder path keeps its end', (t) async {
    const long = '/Volumes/Big Archive Disk Number Two/From the old computer in '
        'the attic/Everything I scanned/Comics';
    await _pump(
        t,
        _status(folders: const [
          MacFolder(path: long, online: true, hasComics: true)
        ]));
    expect(find.text(long), findsNothing);
    expect(find.textContaining(RegExp(r'….*/Comics$')), findsOneWidget);
    expect(find.byTooltip(long), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('large numbers have a comma', (t) async {
    await _pump(t, _status(), library: [for (var i = 0; i < 1700; i++) _series('S$i')]);
    expect(find.textContaining('1,700 series on the shelves.'), findsOneWidget);
    expect(find.text('1,700 series, online'), findsOneWidget);
  });

  testWidgets('Just in: names under the pointer, and See All newest first',
      (t) async {
    final (_, c) = await _pump(t, _status(),
        library: [_series('New', added: '2026-12-20T00:00:00Z')]);
    expect(find.byTooltip('New'), findsOneWidget);
    await t.tap(find.text('See All'));
    expect(c.read(navigationProvider), NavDestination.library);
    final f = c.read(libraryFilterProvider);
    expect((f.sort, f.order), ('recent', 'desc'));
  });
}

/// A 1×1 transparent PNG.
const _png = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0xDA, 0x63, 0x60, 0x00, 0x02, 0x00,
  0x00, 0x05, 0x00, 0x01, 0xE9, 0xFA, 0xDC, 0xD8, 0x00, 0x00, 0x00, 0x00,
  0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];
