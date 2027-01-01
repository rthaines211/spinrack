import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:comic_reader_app/models/seen_device.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/reader_settings.dart';
import 'package:comic_reader_app/providers/annuals_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scheme_provider.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/drawn_steps.dart';
import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/mac_actions.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_comicvine.dart';

/// Records calls instead of reaching Swift; [fail] makes the next one throw.
class _Mac extends MacServer {
  final calls = <String>[];
  PlatformException? fail;
  bool hasKey = false;

  Future<void> _call(String c) async {
    calls.add(c);
    if (fail case final e?) throw e;
  }

  @override
  Future<void> setPort(int port) => _call('setPort $port');
  @override
  Future<String> suggestPassword() async => 'four-easy-made-words';
  bool refusePassword = false;
  @override
  Future<void> setPassword(String password) => refusePassword
      ? throw PlatformException(code: 'keychain')
      : _call('setPassword $password');
  @override
  Future<void> setGuestPassword(String password) => _call('guests "$password"');
  String? answer;
  @override
  Future<String?> backUp() async {
    await _call('backUp');
    return answer;
  }

  @override
  Future<String?> restoreBackup({required bool keepPlaces}) async {
    await _call('restore, keep $keepPlaces');
    return answer;
  }

  @override
  Future<void> setLaunchAtLogin(bool on) => _call('launch $on');
  @override
  Future<void> setAnnounced(bool on) => _call('announce $on');
  @override
  Future<void> setKeepDockIcon(bool on) => _call('dock $on');
  @override
  Future<void> setKeepAwake(bool on) => _call('awake $on');
  @override
  Future<void> setNotify(MacNotice about, bool on) =>
      _call('notify ${about.name} $on');

  @override
  Future<void> openSettings(MacSettingsPane pane) =>
      _call('settings ${pane.name}');
  String? picked;
  @override
  Future<String?> chooseCopiesFolder() async => picked;
  @override
  Future<void> chooseMatchingData() => _call('choose');
  @override
  Future<void> clearMatchingData() => _call('clear');
  @override
  Future<void> revealInFinder(String path) => _call('reveal $path');
  @override
  Future<void> showLogs() => _call('logs');
  @override
  Future<void> copyDiagnostics({int? series, int? issues, List<String> window = const []}) => _call('diagnostics');
  @override
  Future<void> startOver() => _call('startOver');
  @override
  Future<void> showStartOverCopies() => _call('copies');
  @override
  Future<bool> hasComicVineKey() async => hasKey;
  @override
  Future<void> setComicVineKey(String key) async {
    await _call('key $key');
    hasKey = key.isNotEmpty;
  }

  MacReadingServer reading = const MacReadingServer();
  int readingReads = 0;
  Object? readingFails;

  /// Holds a save back.
  Completer<void>? saveGate;
  @override
  Future<MacReadingServer> readingServer() async {
    readingReads++;
    if (readingFails case final e?) throw e;
    return reading;
  }

  @override
  Future<void> setReadingServer(
      String url, String password, int issuesRead,
      {bool own = false}) async {
    try {
      await _call('reading $url $password $issuesRead${own ? ' own' : ''}');
    } catch (_) {
      // As the Mac side does when it can't read the new password back: the old
      // server stays, without a password.
      reading = MacReadingServer(
          url: reading.url,
          issuesRead: reading.issuesRead,
          passwordReadable: false);
      rethrow;
    }
    await saveGate?.future;
    reading = MacReadingServer(url: url, issuesRead: issuesRead, own: own);
  }

  @override
  Future<void> removeReadingServer() async {
    await _call('removeReading');
    reading = const MacReadingServer();
  }

  @override
  Future<void> setQueuesAllowed(bool on) async {
    await _call('queues $on');
    reading = MacReadingServer(
        url: reading.url,
        issuesRead: reading.issuesRead,
        queuesAllowed: on,
        matchesAllowed: reading.matchesAllowed);
  }

  @override
  Future<void> setMatchesAllowed(bool on) async {
    await _call('matches $on');
    reading = MacReadingServer(
        url: reading.url,
        issuesRead: reading.issuesRead,
        queuesAllowed: reading.queuesAllowed,
        matchesAllowed: on);
  }

  @override
  Future<void> setPagesAllowed(bool on) async {
    await _call('pages $on');
    reading = MacReadingServer(
        url: reading.url,
        issuesRead: reading.issuesRead,
        connectedAt: reading.connectedAt,
        pagesAllowed: on);
  }

  @override
  Future<void> connectClaude() => _call('connect');

  ({bool ok, String text})? tried;
  Completer<void>? tryGate;
  @override
  Future<({bool ok, String text})?> tryClaude() async {
    await _call('try');
    await tryGate?.future;
    return tried;
  }
  @override
  Future<void> openUrl(String url) => _call('open $url');

  ({bool automatic, DateTime? lastCheck})? update;
  @override
  Future<({bool automatic, DateTime? lastCheck})?> updates() async => update;
  @override
  Future<void> setUpdatesAutomatic(bool on) async {
    await _call('automatic $on');
    update = (automatic: on, lastCheck: update?.lastCheck);
  }

  @override
  Future<void> checkForUpdates() async {
    await _call('check');
    update = (automatic: update!.automatic, lastCheck: DateTime(2026, 12, 22, 15, 14));
  }
}

/// A reading server that answers from memory. [gate] holds `/sync` back.
class _Homelab {
  int finished = 2, syncStatus = 200;
  String health = 'ok\nversion: 1\n';
  bool down = false;
  Completer<void>? gate;
  int made = 0, closed = 0;
  final requests = <String>[];

  http.Client client() {
    made++;
    return _HomelabClient(this);
  }

  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add('${request.url}');
    if (down) throw http.ClientException('no route');
    http.StreamedResponse answer(int status, String body) =>
        http.StreamedResponse(Stream.value(utf8.encode(body)), status);
    if (request.url.path.endsWith('/healthz')) return answer(200, health);
    await gate?.future;
    return answer(
        syncStatus,
        jsonEncode({
          'server_time': 1,
          'progress': [
            for (var i = 0; i < finished; i++)
              {'current_page': 20, 'total_pages': 20},
            {'current_page': 3, 'total_pages': 20},
          ],
        }));
  }

}

class _HomelabClient extends http.BaseClient {
  _HomelabClient(this.homelab);
  final _Homelab homelab;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      homelab.send(request);
  @override
  void close() => homelab.closed++;
}

class _Status extends MacServerNotifier {
  _Status(this.value);
  final MacServerStatus value;
  @override
  MacServerStatus? build() => value;
}

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  final requests = <String>[];
  String interval = '1h0m0s';
  Map<String, dynamic> lookups = {};
  bool fail = false;
  String? badFile;
  String? quiet = ''; // null: a server without quiet hours
  String? language = ''; // null: a server that can't look for editions
  Map<String, dynamic>? storage = {
    'covers': 3 << 20,
    'pages': 800 << 20,
    'reading': 0,
    'limit_gb': 2,
  };

  /// Null: a server that keeps its copies on one disk.
  Map<String, dynamic>? otherDisk = {'dir': '', 'folder': ''};
  String? refuseCopies;

  List<SeenDevice> devices = [];
  @override
  Future<List<SeenDevice>> fetchSeenDevices() async => devices;
  @override
  Future<List<SeenDevice>> fetchReadingDevices() async => devices;

  // What saves details in the comics.
  bool saving = false, writable = true;

  /// The comics are written after the answer, as on a real server.
  bool slowly = false;
  int waiting = 0, failedFiles = 0, copies = 0;

  @override
  Future<dynamic> requestJson(String method, String path,
      {Object? body, Duration timeout = const Duration(seconds: 60)}) async {
    requests.add('$method $path${body == null ? '' : ' $body'}');
    if (fail) throw ApiException(500, 'no');
    if (path == '/enrichment/status') return lookups;
    if (path == '/admin/match/data') {
      return {'path': '/x', if (badFile != null) 'text': badFile};
    }
    if (path == '/admin/writeback') {
      if (body is Map) {
        saving = body['enabled'] as bool;
        if (saving && !slowly) waiting = 0;
      }
      return {
        'enabled': saving,
        'writable': writable,
        'counts': {'error': failedFiles},
        'waiting': {'comics': waiting, 'series': 2},
      };
    }
    if (path == '/admin/writeback/originals') {
      return {
        'comics': copies,
        'bytes': copies * 1024 * 1024 * 50,
        'folders': [if (copies > 0) '/c/.lcs-originals'],
      };
    }
    if (path.startsWith('/admin/writeback/waiting')) {
      return {
        'items': [
          for (var i = 1; i <= waiting; i++)
            {'comic_id': 'c$i', 'filename': 'Saga 00$i.cbr'}
        ]
      };
    }
    if (path == '/admin/writeback/preview/c1') {
      return {
        'filename': 'Saga 001.cbr',
        'new_filename': 'Saga 001.cbz',
        'changes': [
          {'field': 'Title', 'old': 'Old', 'new': 'New'},
          {'field': 'Penciller', 'old': '', 'new': 'Ann Artist'},
        ],
      };
    }
    if (path.startsWith('/admin/writeback/preview/')) {
      throw ApiException(409, '{"error":"The comic isn\'t there."}');
    }
    if (path == '/admin/language') {
      if (language == null) throw ApiException(404, 'not found');
      if (body is Map) language = body['language'] as String;
      return {
        'language': language,
        'languages': [
          {'code': 'fr', 'name': 'French'},
          {'code': 'de', 'name': 'German'},
        ],
      };
    }
    if (path == '/library/copies') {
      if (otherDisk == null) throw ApiException(404, 'not found');
      if (body is Map) {
        if (refuseCopies case final why?) {
          throw ApiException(400, jsonEncode({'error': why}));
        }
        final dir = body['dir'] as String;
        otherDisk = {
          'dir': dir,
          'folder': dir.isEmpty ? '' : 'LCS copies 999d2341',
          if (dir.isNotEmpty)
            'last': DateTime(2027, 1, 2, 3, 30).toUtc().toIso8601String(),
        };
      }
      return otherDisk;
    }
    if (path == '/library/storage') {
      if (storage == null) throw ApiException(404, 'not found');
      if (body is Map) storage!['limit_gb'] = body['limit_gb'];
      if (method == 'DELETE') storage!['pages'] = 0;
      return storage;
    }
    if (body is Map && body['quiet_hours'] != null) {
      quiet = body['quiet_hours'] as String;
    }
    if (body is Map && body['interval'] != null) {
      interval = body['interval'] == 'off' ? '' : body['interval'] as String;
    }
    return {'interval': interval, 'quiet_hours': ?quiet};
  }
}

class _Settings extends SettingsNotifier {
  static final saved = <ReaderSettings>[];
  @override
  Future<ReaderSettings> build() async =>
      const ReaderSettings(zoomMode: 'panels', thumbHand: 'left');
  @override
  Future<void> save(ReaderSettings settings) async {
    saved.add(settings);
    state = AsyncData(settings);
  }
}

void main() {
  late FakeComicVine vine;
  setUp(() {
    isMac = true;
    vine = FakeComicVine();
    _Settings.saved.clear();
  });
  tearDown(() => isMac = false);

  Future<void> show(WidgetTester t, SettingsSection section) async {
    await t.tap(find.text(section.title).first); // the tab, not the heading
    await t.pumpAndSettle();
  }

  Future<(_Mac, _Api, ProviderContainer)> pump(WidgetTester t,
      {String state = 'running',
      String? matchingData,
      bool hasKey = false,
      bool loginNeedsApproval = false,
      bool keyBlocked = false,
      bool startedOver = false,
      bool notificationsDenied = false,
      MacReadingServer reading = const MacReadingServer(),
      _Homelab? homelab,
      double width = 1000,
      SettingsSection section = SettingsSection.general,
      ({bool automatic, DateTime? lastCheck})? update,
      _Api? api}) async {
    if (reading.url != null) homelab ??= _Homelab();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final mac = _Mac()
      ..hasKey = hasKey
      ..reading = reading
      ..update = update;
    api ??= _Api();
    t.view.physicalSize = Size(width, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        apiClientProvider.overrideWithValue(api),
        settingsProvider.overrideWith(_Settings.new),
        macServerClientProvider.overrideWithValue(mac),
        vine.override,
        readingHttpProvider.overrideWithValue(() {
          if (homelab == null) throw StateError('no request expected');
          return homelab.client();
        }),
        macServerProvider.overrideWith(() => _Status(MacServerStatus.fromMap({
              'state': state,
              'port': 18081,
              'password': 'old-pw',
              'matchingData': matchingData,
              'loginNeedsApproval': loginNeedsApproval,
              'keyBlocked': keyBlocked,
              'startedOver': startedOver,
              'notificationsDenied': notificationsDenied,
            }))),
      ],
      child: const MaterialApp(home: MacSettingsScreen()),
    ));
    await t.pumpAndSettle();
    await show(t, section);
    return (mac, api,
        ProviderScope.containerOf(t.element(find.byType(MacSettingsScreen))));
  }

  Finder inRow(String label, Finder what) => find.descendant(
      of: find.ancestor(of: find.text('$label:'), matching: find.byType(Row)).first,
      matching: what);

  Future<void> choose(WidgetTester t, String label, String option) async {
    await t.tap(inRow(label, find.byWidgetPredicate((w) => w is ShopPopup)));
    await t.pumpAndSettle();
    await t.tap(find.text(option).last);
    await t.pumpAndSettle();
  }

  testWidgets('Reader: annuals count until you say no', (t) async {
    final (_, _, c) = await pump(t, section: SettingsSection.reader);
    expect(c.read(countAnnualsProvider), isTrue);
    await t.tap(find.text('Count annuals'));
    await t.pumpAndSettle();
    expect(c.read(countAnnualsProvider), isFalse);
  });

  testWidgets('Reader: how a page is shown is saved for every comic',
      (t) async {
    await pump(t, section: SettingsSection.reader);
    ReaderSettings last() => _Settings.saved.last;
    await choose(t, 'Page fit', 'Original');
    expect(last().pageFit, 'original');
    await choose(t, 'Background', 'Sepia');
    expect(last().theme, 'sepia');
    await choose(t, 'Page turn', 'None');
    expect(last().pageAnimation, 'none');
    final (crop, sharpen) = (last().cropBorders, last().sharpenPages);
    await t.tap(find.text('Crop empty borders'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sharpen soft scans'));
    await t.pumpAndSettle();
    expect((last().cropBorders, last().sharpenPages), (!crop, !sharpen));
    // One change keeps the others.
    expect((last().pageFit, last().theme, last().pageAnimation),
        ('original', 'sepia', 'none'));
    // What the iPad set is said in the Mac's words.
    expect(last().zoomMode, 'panels');
  });

  testWidgets('has exactly the six Mac sections, one shown at a time', (t) async {
    await pump(t);
    expect(SettingsSection.values.map((s) => s.title),
        ['General', 'Server', 'Metadata', 'Claude', 'Reader', 'Advanced']);
    for (final section in SettingsSection.values) {
      await show(t, section);
      // Its tab and its heading; the others only their tab.
      for (final other in SettingsSection.values) {
        expect(find.text(other.title),
            other == section ? findsNWidgets(2) : findsOneWidget);
      }
      for (final s in [
        'Servers', 'Download', 'Sleep', 'Pro', 'Offline', 'offline', 'Rename',
        'Grid Density', 'API Key', 'About', 'Privacy',
      ]) {
        expect(find.textContaining(s), findsNothing, reason: s);
      }
    }
  });

  testWidgets('the tabs stay put from one section to the next', (t) async {
    await pump(t);
    final at = t.getTopLeft(find.text('Advanced').first);
    for (final section in SettingsSection.values) {
      await show(t, section);
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('Advanced').first), at,
          reason: section.title);
    }
  });

  testWidgets('a click outside, or Close, closes it; a click inside does not',
      (t) async {
    await pump(t);
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    Future<void> open() async {
      nav.push(macSettingsRoute());
      await t.pumpAndSettle();
      expect(find.byType(MacSettingsScreen), findsNWidgets(2));
    }

    await open();
    await t.tap(find.text('Startup:').last);
    await t.pumpAndSettle();
    expect(find.byType(MacSettingsScreen), findsNWidgets(2));
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.byType(MacSettingsScreen), findsOneWidget);
    await open();
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.byType(MacSettingsScreen), findsOneWidget);
    await open();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(MacSettingsScreen), findsOneWidget);
  });

  testWidgets('general: launch at login, theme and accent', (t) async {
    final h = t.ensureSemantics();
    final (mac, _, c) = await pump(t);
    await t.tap(find.byType(Checkbox).first);
    expect(mac.calls, ['launch true']);
    await choose(t, 'Theme', 'Ink');
    expect(c.read(schemeProvider), SchemeId.oledBlack);
    expect(find.bySemanticsLabel('comic red accent'), findsOneWidget);
    h.dispose();
  });

  testWidgets('a login item macOS holds up says so, and opens the setting',
      (t) async {
    final (mac, _, _) = await pump(t, loginNeedsApproval: true);
    expect(t.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
    expect(find.textContaining('macOS is waiting for you'), findsOneWidget);
    await t.tap(find.text('Open Login Items'));
    expect(mac.calls, ['settings login']);
    await t.tap(find.byType(Checkbox).first);
    expect(mac.calls.last, 'launch false');
  });

  testWidgets('macOS refusing the login item shows why', (t) async {
    final (mac, _, _) = await pump(t);
    mac.fail = PlatformException(code: 'x', message: 'Not allowed.');
    await t.tap(find.byType(Checkbox).first);
    await t.pump();
    expect(find.text('Not allowed.'), findsOneWidget);
  });

  testWidgets('password: warns first, rejects empty, then saves', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    expect(find.textContaining('old-pw'), findsNothing);
    await t.tap(inRow('Password', find.text('Change…')));
    await t.pumpAndSettle();
    expect(find.textContaining('Devices that use the password'), findsOneWidget);
    await t.enterText(find.byType(TextField), '  ');
    await t.tap(find.text('Change Password'));
    await t.pump();
    expect(find.text('Enter a password.'), findsOneWidget);
    expect(mac.calls, isEmpty);
    await t.enterText(find.byType(TextField), 'new-pw');
    await t.tap(find.text('Change Password'));
    await t.pumpAndSettle();
    expect(mac.calls, ['setPassword new-pw']);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Connect your devices again'), findsOneWidget);
    expect(find.textContaining('Devices that use the password need the new one. In SpinRack'),
        findsOneWidget);
    expect(find.byType(ConnectDevice), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
  });

  testWidgets('password: a short one is warned about, spaces go, one is offered',
      (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    Future<void> open() async {
      await t.tap(inRow('Password', find.text('Change…')));
      await t.pumpAndSettle();
    }

    await open();
    await t.enterText(find.byType(TextField), 'a');
    await t.tap(find.text('Change Password'));
    await t.pump();
    expect(find.textContaining('someone on your network could guess it'),
        findsOneWidget);
    expect(mac.calls, isEmpty);
    // Another text is looked at again.
    await t.enterText(find.byType(TextField), 'ab');
    await t.pump();
    expect(find.text('Change Password'), findsOneWidget);
    await t.tap(find.text('Change Password'));
    await t.pump();
    await t.tap(find.text('Use It Anyway'));
    await t.pumpAndSettle();
    expect(mac.calls, ['setPassword ab']);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();

    await open();
    await t.enterText(find.byType(TextField), ' long enough ');
    await t.tap(find.text('Change Password'));
    await t.pumpAndSettle();
    expect(mac.calls.last, 'setPassword long enough');
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();

    await open();
    await t.tap(find.text('Suggest One'));
    await t.pump();
    await t.tap(find.text('Change Password'));
    await t.pumpAndSettle();
    expect(mac.calls.last, 'setPassword four-easy-made-words');
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
  });

  testWidgets('devices: who read last, first', (t) async {
    final now = DateTime.now();
    SeenDevice d(String id, String name, DeviceRead? read) => SeenDevice(
        id: id, name: name, lastSeen: now, userAgent: 'Dart/3', read: read);
    final api = _Api()
      ..devices = [
        d('a', 'iPhone', null),
        d('b', 'Old iPad', (at: DateTime(2026, 1, 2), title: 'X', reading: false)),
        d('c', 'iPad', (at: now, title: 'Saga #12', reading: true)),
      ];
    await pump(t, section: SettingsSection.server, api: api);
    await t.pump();
    expect(
        find.textContaining('iPad: Reading Saga #12\n'
            'Old iPad: Last read Jan 2\n'
            'iPhone: Connected just now\n'),
        findsOneWidget);
  });

  testWidgets('guest password: set, never the same as yours', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    expect(inRow('Guest password', find.text('Off')), findsOneWidget);
    expect(find.text('Turn Off'), findsNothing);
    await t.tap(inRow('Guest password', find.text('Set…')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'old-pw');
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.textContaining('Use another than your own'), findsOneWidget);
    expect(mac.calls, isEmpty);
    await t.enterText(find.byType(TextField), 'friends');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(mac.calls, ['guests "friends"']);
  });

  testWidgets('a password the keychain refuses says so, with no new code',
      (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    mac.refusePassword = true;
    await t.tap(inRow('Password', find.text('Change…')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'new-pw');
    await t.tap(find.text('Change Password'));
    await t.pumpAndSettle();
    expect(find.textContaining("didn't save the new password"), findsOneWidget);
    expect(find.byType(ConnectDevice), findsNothing);
  });

  testWidgets('finding this Mac by name is off until you say so', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    final box = find.byType(Checkbox);
    expect(t.widget<Checkbox>(box).value, isFalse);
    await t.tap(box);
    expect(mac.calls, ['announce true']);
  });

  testWidgets('port: warns first, rejects bad ones, then saves', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    expect(find.text('18081'), findsOneWidget);
    await t.tap(inRow('Port', find.text('Change…')));
    await t.pumpAndSettle();
    expect(find.textContaining('Every connected device'), findsOneWidget);
    expect(find.textContaining('removes its downloaded comics'), findsOneWidget);
    for (final bad in ['', '0', '65536', '-1', 'abc', '80.5']) {
      await t.enterText(find.byType(TextField), bad);
      await t.tap(find.text('Change Port'));
      await t.pump();
      expect(find.text('Enter a port from 1 to 65535.'), findsOneWidget,
          reason: bad);
    }
    expect(mac.calls, isEmpty);
    await t.enterText(find.byType(TextField), '65535');
    await t.tap(find.text('Change Port'));
    await t.pumpAndSettle();
    expect(mac.calls, ['setPort 65535']);
    expect(find.textContaining('needs the new address. In SpinRack'),
        findsOneWidget);
    expect(find.byType(ConnectDevice), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
  });

  testWidgets('port: one that another app has is refused in the form',
      (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    mac.fail = PlatformException(
        code: 'port',
        message: 'Another app on this Mac uses port 9000. Port 9001 is free.');
    await t.tap(inRow('Port', find.text('Change…')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '9000');
    await t.tap(find.text('Change Port'));
    await t.pumpAndSettle();
    expect(find.textContaining('Port 9001 is free.'), findsOneWidget);
    expect(find.byType(ConnectDevice), findsNothing);
    mac.fail = null;
    await t.enterText(find.byType(TextField), '9001');
    await t.tap(find.text('Change Port'));
    await t.pumpAndSettle();
    expect(mac.calls, ['setPort 9000', 'setPort 9001']);
    expect(find.byType(ConnectDevice), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
  });

  testWidgets('the Mac can be kept awake', (t) async {
    final (mac, _, _) = await pump(t);
    await t.tap(find.text('Keep this Mac awake while LCS is open'));
    await t.pumpAndSettle();
    expect(mac.calls, ['awake true']);
  });

  testWidgets('the same port, or Cancel, restarts nothing', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.server);
    await t.tap(inRow('Port', find.text('Change…')));
    await t.pumpAndSettle();
    await t.tap(find.text('Change Port'));
    await t.pumpAndSettle();
    await t.tap(inRow('Port', find.text('Change…')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '9000');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(mac.calls, isEmpty);
  });

  testWidgets('ComicVine key: set, then remove', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.metadata);
    expect(inRow('ComicVine key', find.text('Not set')), findsOneWidget);
    await t.tap(inRow('ComicVine key', find.text('Add…')));
    await t.pumpAndSettle();
    // Where to find one, as setup shows it.
    expect(find.byType(VineKeySteps), findsOneWidget);
    await t.tap(find.text('Open ComicVine'));
    expect(mac.calls, ['open https://comicvine.gamespot.com/api/']);
    mac.calls.clear();
    await t.enterText(find.byType(TextField), ' abc ');
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(mac.calls, ['key abc']);
    expect(inRow('ComicVine key', find.text('Set')), findsOneWidget);
    expect(inRow('ComicVine key', find.text('Change…')), findsOneWidget);
    await t.tap(inRow('ComicVine key', find.text('Remove')));
    await t.pumpAndSettle();
    expect(find.text('Remove the ComicVine key?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(mac.calls, ['key abc']);
    await t.tap(inRow('ComicVine key', find.text('Remove')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Remove')));
    await t.pumpAndSettle();
    expect(mac.calls.last, 'key ');
    expect(inRow('ComicVine key', find.text('Not set')), findsOneWidget);
  });

  testWidgets('a wrong ComicVine key is refused, and the old one stays',
      (t) async {
    final (mac, _, _) =
        await pump(t, section: SettingsSection.metadata, hasKey: true);
    await t.tap(inRow('ComicVine key', find.text('Change…')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'wrong');
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.textContaining("ComicVine doesn't know this key."), findsOneWidget);
    expect(mac.calls, isEmpty);
    await t.enterText(find.byType(TextField), 'better');
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(mac.calls, ['key better']);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('cancelling a key check saves nothing', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.metadata);
    await t.tap(inRow('ComicVine key', find.text('Add…')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'abc');
    await t.pump();
    vine.hold = Completer();
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.text('Checking…'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    vine.hold!.complete();
    await t.pumpAndSettle();
    expect(mac.calls, isEmpty);
  });

  testWidgets('a saved key that ComicVine refused says so', (t) async {
    await pump(t,
        section: SettingsSection.metadata,
        hasKey: true,
        api: _Api()..lookups = {'problem': 'key', 'total': 3, 'waiting': 3});
    await t.pumpAndSettle();
    expect(inRow('ComicVine key', find.text('Refused')), findsOneWidget);
    expect(inRow('ComicVine key', find.text('Set')), findsNothing);
    expect(find.textContaining("ComicVine didn't accept this key"), findsOneWidget);
    expect(inRow('ComicVine key', find.text('Change…')), findsOneWidget);
  });

  testWidgets('a key the keychain keeps from LCS says so', (t) async {
    final (mac, _, _) =
        await pump(t, section: SettingsSection.metadata, keyBlocked: true);
    expect(inRow('ComicVine key', find.text('Blocked')), findsOneWidget);
    expect(find.textContaining("won't give it to LCS"), findsOneWidget);
    expect(find.text('Get a Key'), findsNothing);
    await t.tap(find.text('Save Again…'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    await t.tap(inRow('ComicVine key', find.text('Remove')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Remove')));
    await t.pumpAndSettle();
    expect(mac.calls, ['key ']);
  });

  testWidgets('Start Over asks first, and names what goes and what stays',
      (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.advanced);
    expect(find.text('Show Copies'), findsNothing);
    await t.tap(find.text('Start Over…'));
    await t.pumpAndSettle();
    expect(find.textContaining('on your iPad and iPhone too'), findsOneWidget);
    // As wide as LCS's other questions, whatever it says.
    expect(t.getSize(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first).width,
        lessThanOrEqualTo(460));
    expect(find.textContaining('Your comics stay as they are, and'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(mac.calls, isEmpty);
    await t.tap(find.text('Start Over…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start Over'));
    await t.pumpAndSettle();
    expect(mac.calls, ['startOver']);
  });

  testWidgets('after starting over, the copies are one click away', (t) async {
    final (mac, _, _) =
        await pump(t, section: SettingsSection.advanced, startedOver: true);
    await t.tap(find.text('Show Copies'));
    await t.pump();
    expect(mac.calls, ['copies']);
  });

  testWidgets('diagnostics say what they hold before the copy', (t) async {
    await pump(t, section: SettingsSection.advanced);
    expect(find.textContaining('where your folders are'), findsOneWidget);
    expect(find.textContaining('public'), findsOneWidget);
  });

  testWidgets('matching data off: choose; a bad file says so', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.advanced);
    expect(inRow('Matching data', find.text('Remove')), findsNothing);
    await t.tap(find.text('Choose…'));
    await t.pump();
    expect(mac.calls, ['choose']);
    expect(find.byType(SnackBar), findsNothing); // cancelled: silence
    mac.fail = PlatformException(
        code: 'matchingData', message: "That file isn't a matching data file.");
    await t.tap(find.text('Choose…'));
    await t.pump();
    expect(find.text("That file isn't a matching data file."), findsOneWidget);
  });

  testWidgets('matching data on: shows the file, and removes it', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.advanced, matchingData: '/Users/me/localcv.db');
    expect(find.textContaining('/Users/me/localcv.db'), findsOneWidget);
    expect(find.textContaining("Most people don't need this"), findsOneWidget);
    mac.fail = PlatformException(code: 'matchingData', message: 'Disk full.');
    await t.tap(inRow('Matching data', find.text('Remove')));
    await t.pump();
    expect(mac.calls, ['clear']);
    expect(find.text('Disk full.'), findsOneWidget);
  });

  testWidgets("matching data that can't be read is named", (t) async {
    final (mac, _, _) = await pump(t,
        section: SettingsSection.advanced,
        matchingData: '/Volumes/D/localcv.db',
        api: _Api()..badFile = '"localcv.db" is damaged.');
    expect(find.text('"localcv.db" is damaged.'), findsOneWidget);
    await t.tap(find.text('Choose Again…'));
    await t.pump();
    expect(mac.calls, ['choose']);
    expect(inRow('Matching data', find.text('Remove')), findsOneWidget);
  });

  testWidgets('General: updates by themselves, and when it last looked',
      (t) async {
    await withClock(Clock.fixed(DateTime(2026, 12, 22, 18)), () async {
      final (mac, _, _) =
          await pump(t, update: (automatic: false, lastCheck: null));
      expect(inRow('Updates', find.text('Not checked yet.')), findsOneWidget);
      await t.tap(find.text('Check for updates by itself'));
      await t.pumpAndSettle();
      await t.tap(find.text('Check Now…'));
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(mac.calls, ['automatic true', 'check']);
      expect(find.text('Last checked today at 3:14 PM.'), findsOneWidget);
    });
  });

  testWidgets("General: a copy that doesn't update itself says so", (t) async {
    await pump(t);
    expect(find.text("This copy of LCS doesn't update itself."), findsOneWidget);
    expect(find.text('Check Now…'), findsNothing);
  });

  testWidgets('Settings opens where it was left, or where a link points',
      (t) async {
    final (_, _, c) = await pump(t, section: SettingsSection.reader);
    expect(c.read(sharedPrefsProvider).getString('mac_settings_tab'), 'reader');
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    nav.pushReplacement(MaterialPageRoute<void>(
        builder: (context) => TextButton(
            onPressed: () => openMacSettings(context,
                section: SettingsSection.advanced),
            child: const Text('A link'))));
    await t.pumpAndSettle();
    nav.push(macSettingsRoute());
    await t.pumpAndSettle();
    expect(find.text('Reading direction:'), findsOneWidget);
    nav.pop();
    await t.pumpAndSettle();
    await t.tap(find.text('A link'));
    await t.pumpAndSettle();
    expect(find.text('Library backup:'), findsOneWidget);
  });

  testWidgets('General: the Dock icon and what LCS notifies about', (t) async {
    final (mac, _, _) = await pump(t);
    expect(find.text('Open Settings'), findsNothing);
    await t.tap(find.text('Keep LCS in the Dock when its window is closed'));
    await t.tap(find.text('New comics'));
    await t.tap(find.text("Comics can't be read"));
    await t.tap(find.text('A new device connects'));
    await t.pumpAndSettle();
    expect(mac.calls, [
      'dock true',
      'notify newComics false',
      'notify problems false',
      'notify newDevices false',
    ]);
  });

  testWidgets("notifications macOS doesn't show say so", (t) async {
    final (mac, _, _) = await pump(t, notificationsDenied: true);
    expect(find.textContaining("macOS doesn't show them."), findsOneWidget);
    await t.tap(find.text('Open Settings'));
    expect(mac.calls, ['settings notifications']);
  });

  testWidgets('the language of editions reads and writes the server',
      (t) async {
    final (_, api, _) = await pump(t, section: SettingsSection.metadata);
    expect(find.text('Original language'), findsOneWidget);
    await choose(t, 'Editions in', 'German');
    expect(api.requests, contains('PUT /admin/language {language: de}'));
    expect(find.text('German'), findsOneWidget);
    expect(find.textContaining('already stay'), findsOneWidget);
    await choose(t, 'Editions in', 'Original language');
    expect(api.requests, contains('PUT /admin/language {language: }'));
  });

  testWidgets('an older server has no language to choose', (t) async {
    final api = _Api()..language = null;
    await pump(t, section: SettingsSection.metadata, api: api);
    expect(find.text('Editions in:'), findsNothing);
    expect(find.text('Every hour'), findsOneWidget);
  });

  testWidgets('scan schedule reads and writes the server', (t) async {
    final (_, api, _) = await pump(t, section: SettingsSection.metadata);
    expect(find.textContaining('On battery'), findsOneWidget);
    expect(find.text('Every hour'), findsOneWidget);
    await choose(t, 'Scan for new comics', 'Only when I ask');
    expect(api.requests, contains('PUT /admin/scan/schedule {interval: off}'));
    expect(find.text('Only when I ask'), findsOneWidget);
    api.fail = true;
    await choose(t, 'Scan for new comics', 'Every day');
    expect(find.text("Couldn't change the scan schedule."), findsOneWidget);
    expect(find.text('Only when I ask'), findsOneWidget);
  });

  testWidgets('quiet hours: off, chosen, changed, and off again', (t) async {
    final (_, api, _) = await pump(t, section: SettingsSection.metadata);
    Finder popup(String name) => find.byWidgetPredicate(
        (w) => w is ShopPopup && w.semanticLabel == name);
    Future<void> pick(String name, String option) async {
      await t.tap(popup(name));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(option).last);
      await t.tap(find.text(option).last);
      await t.pumpAndSettle();
    }

    expect(find.text('to'), findsNothing);
    await pick('Quiet hours', '1:00 AM');
    expect(api.quiet, '01:00-09:00');
    await pick('Quiet hours to', '7:00 AM');
    expect(api.quiet, '01:00-07:00');
    expect(find.text('1:00 AM'), findsOneWidget);
    // Only those: the interval stays as it is.
    expect(api.interval, '1h0m0s');
    api.fail = true;
    await pick('Quiet hours to', '6:00 AM');
    expect(find.text("Couldn't change the quiet hours."), findsOneWidget);
    expect(find.text('7:00 AM'), findsOneWidget);
    api.fail = false;
    await pick('Quiet hours from', 'Off');
    expect(api.quiet, '');
    expect(find.text('to'), findsNothing);
  });

  testWidgets('quiet hours written by hand show; an older server has none',
      (t) async {
    await pump(t,
        section: SettingsSection.metadata, api: _Api()..quiet = '22:30-06:15');
    expect(find.text('10:30 PM'), findsOneWidget);
    expect(find.text('6:15 AM'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await pump(t, section: SettingsSection.metadata, api: _Api()..quiet = null);
    expect(find.text('Every hour'), findsOneWidget);
    expect(find.text('Quiet hours:'), findsNothing);
  });

  testWidgets('advanced: nightly copies go to another disk too', (t) async {
    final (mac, api, _) = await pump(t, section: SettingsSection.advanced);
    expect(find.textContaining('If this disk breaks'), findsOneWidget);
    await t.tap(find.text('Choose Folder…')); // and Cancel
    await t.pumpAndSettle();
    expect(api.requests.where((r) => r.startsWith('PUT')), isEmpty);

    mac.picked = '/Volumes/Spare';
    api.refuseCopies = "That disk isn't answering. Connect it again.";
    await t.tap(find.text('Choose Folder…'));
    await t.pumpAndSettle();
    expect(find.text("That disk isn't answering. Connect it again."),
        findsOneWidget);

    api.refuseCopies = null;
    await t.tap(find.text('Choose Folder…'));
    await t.pumpAndSettle();
    expect(api.requests, contains('PUT /library/copies {dir: /Volumes/Spare}'));
    expect(find.text('/Volumes/Spare'), findsOneWidget);
    expect(
        find.text('Last copy Jan 2, 3:30 AM. LCS keeps seven, in “LCS copies '
            '999d2341” there.'),
        findsOneWidget);

    await t.tap(find.text('Turn Off'));
    await t.pumpAndSettle();
    expect(find.textContaining('If this disk breaks'), findsOneWidget);
  });

  testWidgets('advanced: a missing disk shows, an older server has no row',
      (t) async {
    await pump(t,
        section: SettingsSection.advanced,
        api: _Api()
          ..otherDisk = {
            'dir': '/Volumes/Spare',
            'folder': 'LCS copies 999d2341',
            'problem': 'The disk with your copies is not connected.',
          });
    expect(find.textContaining('not connected. LCS keeps'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await pump(t, section: SettingsSection.advanced, api: _Api()..otherDisk = null);
    expect(find.text('Copies on another disk:'), findsNothing);
  });

  testWidgets('advanced: disk space has a limit and Clear', (t) async {
    final (_, api, _) = await pump(t, section: SettingsSection.advanced);
    expect(find.textContaining('unpacked pages 800'), findsOneWidget);
    await choose(t, 'Disk space', 'Pages up to 5 GB');
    expect(api.requests, contains('PUT /library/storage {limit_gb: 5}'));
    expect(find.text('Pages up to 5 GB'), findsOneWidget);
    await t.tap(find.text('Clear'));
    await t.pumpAndSettle();
    expect(api.requests, contains('DELETE /library/storage'));
    expect(find.textContaining('unpacked pages 800'), findsNothing);
    expect(find.textContaining('Cleared.'), findsOneWidget);
    api.fail = true;
    await t.tap(find.text('Clear'));
    await t.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    api.fail = false;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('Pages up to 5 GB'), findsOneWidget);
  });

  testWidgets('disk space: not from an older server, nor from a stopped one',
      (t) async {
    await pump(t, section: SettingsSection.advanced, api: _Api()..storage = null);
    expect(find.text('Disk space:'), findsNothing);
    await t.pumpWidget(const SizedBox());
    final (_, api, _) =
        await pump(t, section: SettingsSection.advanced, state: 'stopped');
    expect(find.text('Available while the server is running.'), findsOneWidget);
    expect(api.requests, isEmpty);
  });

  testWidgets('an interval written by hand still shows', (t) async {
    await pump(t, section: SettingsSection.metadata, api: _Api()..interval = '2h0m0s');
    expect(find.text('2h0m0s'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a schedule that fails to load can be retried', (t) async {
    final api = _Api()..fail = true;
    await pump(t, section: SettingsSection.metadata, api: api);
    api.fail = false;
    await t.tap(inRow('Scan for new comics', find.text('Retry')));
    await t.pumpAndSettle();
    expect(find.text('Every hour'), findsOneWidget);
    await t.tap(inRow('Comic files', find.text('Retry')));
    await t.pumpAndSettle();
    expect(find.text('Save details in the comics'), findsOneWidget);
  });

  group('Save details in the comics', () {
    const box = 'Save details in the comics';
    Iterable<String> puts(_Api api) =>
        api.requests.where((r) => r.startsWith('PUT /admin/writeback'));

    testWidgets('is off, and Cancel leaves it off', (t) async {
      final api = _Api()..waiting = 3;
      await pump(t, section: SettingsSection.metadata, api: api);
      expect(find.textContaining("doesn't change your comics"), findsOneWidget);
      await t.tap(find.text(box));
      await t.pumpAndSettle();
      expect(find.textContaining('This changes your comic files.'),
          findsOneWidget);
      expect(find.textContaining('first kept as it was'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(puts(api), isEmpty);
    });

    testWidgets('says how many comics, and shows one before it saves', (t) async {
      final api = _Api()..waiting = 3;
      await pump(t, section: SettingsSection.metadata, api: api);
      await t.tap(find.text(box));
      await t.pumpAndSettle();
      expect(find.text('3 comics in 2 series have details waiting.'),
          findsOneWidget);
      expect(find.text('Saga 001.cbr'), findsOneWidget);
      expect(find.textContaining('Old  →  New'), findsOneWidget);
      expect(find.text('Pencils'), findsOneWidget);
      expect(find.text('The file becomes Saga 001.cbz.'), findsOneWidget);
      await t.tap(find.text('Next Comic'));
      await t.pumpAndSettle();
      expect(find.text("The comic isn't there."), findsOneWidget);
      await t.tap(find.text('Save 3 Comics'));
      await t.pumpAndSettle();
      expect(puts(api).single,
          'PUT /admin/writeback {enabled: true, keep_originals: true}');
      expect(find.textContaining('Every match and edit'), findsOneWidget);
    });

    testWidgets('New Edits Only leaves the ones that wait', (t) async {
      final api = _Api()..waiting = 1;
      await pump(t, section: SettingsSection.metadata, api: api);
      await t.tap(find.text(box));
      await t.pumpAndSettle();
      expect(find.text('Save 1 Comic'), findsOneWidget);
      await t.tap(find.text('New Edits Only'));
      await t.pumpAndSettle();
      expect(puts(api).single, contains('only_new: true'));
    });

    testWidgets('nothing waits: no preview, just Turn On', (t) async {
      final api = _Api();
      await pump(t, section: SettingsSection.metadata, api: api);
      await t.tap(find.text(box));
      await t.pumpAndSettle();
      expect(find.text('New Edits Only'), findsNothing);
      await t.tap(find.text('Turn On'));
      await t.pumpAndSettle();
      expect(puts(api), hasLength(1));
    });

    testWidgets('on: what waits, what failed and the copies; off asks nothing',
        (t) async {
      final api = _Api()
        ..saving = true
        ..waiting = 4
        ..failedFiles = 1
        ..copies = 2;
      final (mac, _, _) =
          await pump(t, section: SettingsSection.metadata, api: api);
      for (final said in [
        '4 comics still to be written.',
        "1 comic couldn't be written.",
        '2 comics kept as they were, 100 MB.',
      ]) {
        expect(find.textContaining(said), findsOneWidget, reason: said);
      }
      await t.tap(find.text('Show Copies'));
      await t.pumpAndSettle();
      expect(mac.calls, ['reveal /c/.lcs-originals']);
      await t.tap(find.text(box));
      await t.pumpAndSettle();
      expect(puts(api).single, 'PUT /admin/writeback {enabled: false}');
    });

    testWidgets('the count goes down by itself, and then nothing is asked',
        (t) async {
      final api = _Api()
        ..waiting = 3
        ..slowly = true;
      await pump(t, section: SettingsSection.metadata, api: api);
      int asked() =>
          api.requests.where((r) => r == 'GET /admin/writeback').length;
      // Off: comics wait, but nobody writes them.
      var n = asked();
      await t.pump(const Duration(seconds: 30));
      expect(asked(), n);

      await t.tap(find.text(box));
      await t.pumpAndSettle();
      await t.tap(find.text('Save 3 Comics'));
      await t.pumpAndSettle();
      expect(find.textContaining('3 comics still to be written.'), findsOneWidget);
      expect(find.text('Show Copies'), findsNothing);

      Future<void> wait() async {
        await t.pump(const Duration(seconds: 4));
        await t.pump();
      }

      api
        ..waiting = 1
        ..copies = 2;
      await wait();
      expect(find.textContaining('1 comic still to be written.'), findsOneWidget);
      expect(find.text('Show Copies'), findsOneWidget);

      // A moment without an answer keeps the row, and doesn't end the asking.
      api.fail = true;
      await wait();
      expect(find.textContaining('1 comic still to be written.'), findsOneWidget);
      api
        ..fail = false
        ..waiting = 0
        ..copies = 3;
      await wait();
      expect(find.textContaining('Every match and edit'), findsOneWidget);
      expect(find.textContaining('3 comics kept as they were'), findsOneWidget);

      n = asked();
      await t.pump(const Duration(seconds: 30));
      expect(asked(), n);
    });

    testWidgets("a folder that can't be written says so", (t) async {
      final api = _Api()..writable = false;
      await pump(t, section: SettingsSection.metadata, api: api);
      expect(find.textContaining("LCS can't write in one of"), findsOneWidget);
      await t.tap(find.text(box));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  for (final state in ['stopped', 'offline', 'starting']) {
    testWidgets('$state: the schedule and saving say why they are off, and ask nothing',
        (t) async {
      final (_, api, _) = await pump(t, section: SettingsSection.metadata, state: state);
      expect(find.text('Available while the server is running.'), findsNWidgets(2));
      expect(api.requests, isEmpty);
    });
  }

  testWidgets('reader: layout and direction keep the other settings', (t) async {
    await pump(t, section: SettingsSection.reader);
    await choose(t, 'Page layout', 'Continuous');
    expect(_Settings.saved.last.readingMode, 'scroll');
    expect(_Settings.saved.last.zoomMode, 'panels');
    await choose(t, 'Page layout', 'Two Pages');
    final two = _Settings.saved.last;
    // Two Pages has no zoom steps, as in the reader.
    expect((two.readingMode, two.pageLayout, two.zoomMode, two.thumbHand),
        ('page', 'double', 'off', 'left'));
    await choose(t, 'Reading direction', 'Right to left');
    expect(_Settings.saved.last.readingDirection, 'rtl');
    expect(_Settings.saved.last.pageLayout, 'double');
  });

  testWidgets('advanced: logs and diagnostics', (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.advanced);
    await t.tap(find.text('Show Logs'));
    await t.tap(find.text('Copy Diagnostics'));
    await t.pump();
    expect(mac.calls, ['logs', 'diagnostics']);
    expect(find.text('Diagnostics copied.'), findsOneWidget);
  });

  testWidgets('advanced: backs up and restores, and says how it went',
      (t) async {
    final (mac, _, _) = await pump(t, section: SettingsSection.advanced);
    mac.answer = 'Your library is saved in LCS Backup.db.';
    await t.tap(find.text('Back Up Now…'));
    await t.pumpAndSettle();
    expect(find.text('Your library is saved in LCS Backup.db.'), findsOneWidget);

    await t.tap(find.text('Restore…'));
    await t.pumpAndSettle();
    expect(find.textContaining('LCS keeps the library you have now'),
        findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(mac.calls, ['backUp']);

    mac.answer = 'Restored from LCS Backup.db.';
    await t.tap(find.text('Restore…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Choose Backup…'));
    await t.pumpAndSettle();
    expect(mac.calls, ['backUp', 'restore, keep true']);
    expect(find.text('Restored from LCS Backup.db.'), findsOneWidget);

    mac.fail = PlatformException(
        code: 'x', message: "Nothing was restored: that file isn't a backup.");
    await t.tap(find.text('Restore…'));
    await t.pumpAndSettle();
    await t.tap(find.text('Keep newer reading places'));
    await t.pump();
    await t.tap(find.text('Choose Backup…'));
    await t.pumpAndSettle();
    expect(mac.calls.last, 'restore, keep false');
    expect(find.text("Nothing was restored: that file isn't a backup."),
        findsOneWidget);
  });

  group('Claude', () {
    const saved = MacReadingServer(url: 'http://homelab:8080', issuesRead: 412);
    const hint = 'Opens the Claude app, which asks before it installs.';
    const unreadable =
        "LCS can't read the saved password. Choose the server again.";
    String on(int issues) =>
        "It's on. You had finished $issues issues when you chose it.";
    const httpNote = "The password isn't encrypted on the network.";
    final address = find.byType(TextField).first;
    final password = find.byType(TextField).last;
    final connect = find.widgetWithText(TextButton, 'Connect…');
    bool enabled(WidgetTester t) => t.widget<TextButton>(connect).enabled;
    bool focused(WidgetTester t, Finder field) => t
        .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)))
        .focusNode
        .hasFocus;

    Future<void> open(WidgetTester t) async {
      final another = inRow('Comic server', find.text('Another Server…'));
      await t.tap(another.evaluate().isNotEmpty
          ? another
          : inRow('Comic server', find.text('Change…')));
      await t.pumpAndSettle();
    }

    /// Closes Settings, then opens it again.
    Future<void> reopen(WidgetTester t) async {
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      for (final screen in [const SizedBox(), const MacSettingsScreen()]) {
        nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => screen));
        await t.pumpAndSettle();
      }
      await show(t, SettingsSection.claude);
    }

    Future<void> fill(WidgetTester t, String url, String pw) async {
      await t.enterText(address, url);
      await t.enterText(password, pw);
      await t.pump();
    }

    Future<void> check(WidgetTester t, String url, String pw) async {
      await fill(t, url, pw);
      await t.tap(find.text('Check and Save'));
      await t.pumpAndSettle();
    }

    for (final (name, label, note) in [
      (
        'queues',
        'Let Claude add to your queues',
        'Claude asks you first, one series at a time.'
      ),
      (
        'matches',
        'Let Claude save matches',
        'Claude asks you first. Saving can also change your comic files.'
      ),
      ('pages', 'Let Claude see comic pages', claudePages),
    ]) {
      group('the $name switch', () {
        final toggle = find.descendant(
            of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
            matching: find.byType(Checkbox));
        Checkbox read(WidgetTester t) => t.widget<Checkbox>(toggle);
        Future<void> press(WidgetTester t) async {
          await t.ensureVisible(toggle);
          await t.tap(toggle);
          await t.pumpAndSettle();
        }

        testWidgets('is off and locked with no server saved', (t) async {
          await pump(t, section: SettingsSection.claude);
          expect(read(t).value, isFalse);
          expect(read(t).onChanged, isNull);
        });

        testWidgets('turns on and off, and goes off with the server', (t) async {
          final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
          expect(read(t).value, isFalse);
          expect(find.text(note), findsOneWidget);
          await press(t);
          expect(read(t).value, isTrue);
          await press(t);
          expect(read(t).value, isFalse);
          expect(mac.calls, ['$name true', '$name false']);
          await press(t);
          await t.tap(inRow('Comic server', find.text('Remove')));
          await t.pumpAndSettle();
          expect(read(t).value, isFalse);
        });

        testWidgets('stays as it was when the change fails', (t) async {
          final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
          mac.fail = PlatformException(code: 'switch', message: 'x');
          await press(t);
          expect(read(t).value, isFalse);
          expect(find.text("Couldn't change that. Try again."), findsOneWidget);
        });
      });
    }

    testWidgets('nothing saved: Connect… is off', (t) async {
      await pump(t, section: SettingsSection.claude);
      expect(inRow('Comic server', find.text('Another Server…')), findsOneWidget);
      expect(inRow('Comic server', find.text('Remove')), findsNothing);
      expect(find.text('Choose the comic server first.'), findsNWidgets(5),
          reason: 'everything grey says why');
      expect(enabled(t), isFalse);
    });

    testWidgets('a good check saves the address, password and count',
        (t) async {
      final homelab = _Homelab();
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      expect(
          find.text('Enter the address and password that SpinRack uses for it on '
              'your iPad or iPhone. $claudeSees'),
          findsOneWidget);
      expect(find.text(httpNote), findsNothing);
      await check(t, ' homelab:8080/ ', 'secret');
      expect(mac.calls, ['reading http://homelab:8080 secret 2']);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('http://homelab:8080\n${on(2)}'),
          findsOneWidget);
      expect(enabled(t), isTrue);
      expect(find.textContaining('secret'), findsNothing);
      // The check's, and the row's own look whether it's on.
      expect((homelab.made, homelab.closed), (2, 1));
      expect(homelab.requests, [
        'http://homelab:8080/healthz',
        'http://homelab:8080/sync?since=0',
        'http://homelab:8080/healthz',
      ]);
    });

    testWidgets('one issue read is singular', (t) async {
      await pump(t, section: SettingsSection.claude,
          reading: const MacReadingServer(url: 'https://a.b', issuesRead: 1));
      expect(find.text('https://a.b\nIt\'s on. You had finished 1 issue when you chose it.'), findsOneWidget);
    });

    testWidgets('the http note follows what is typed', (t) async {
      await pump(t, section: SettingsSection.claude);
      await open(t);
      for (final (text, shown) in [
        ('homelab', true),
        ('https://homelab', false),
        ('http://homelab', true),
        ('', false),
      ]) {
        await t.enterText(address, text);
        await t.pump();
        expect(find.text(httpNote), shown ? findsOneWidget : findsNothing,
            reason: text);
      }
    });

    testWidgets('the form starts with the saved address, never the password',
        (t) async {
      await pump(t, section: SettingsSection.claude, reading: saved);
      await open(t);
      expect(t.widget<TextField>(address).controller!.text, saved.url);
      expect(find.text(httpNote), findsOneWidget);
      final field = t.widget<TextField>(password);
      expect(field.controller!.text, '');
      expect(field.obscureText, isTrue);
      expect(field.decoration!.hintText, isNull);
    });

    testWidgets('a bad address or no password asks nothing', (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude); // no homelab: a request would throw
      await open(t);
      await check(t, 'http://me:pw@homelab', 'x');
      expect(find.text('Enter an address like http://192.168.1.20:8081.'),
          findsOneWidget);
      expect(focused(t, address), isTrue);
      await check(t, 'homelab:8080', '');
      expect(find.text('Enter a password.'), findsOneWidget);
      expect(focused(t, password), isTrue);
      expect(mac.calls, isEmpty);
    });

    for (final (name, setUp, text) in <(String, void Function(_Homelab), String)>[
      (
        'wrong password',
        (h) => h.syncStatus = 401,
        'The comic server refused the password.'
      ),
      (
        'unreachable',
        (h) => h.down = true,
        "Can't reach your comic server at http://homelab:8080. Check that it's "
            'on, and that this Mac is on the same network. Away from home you '
            'need a VPN, such as Tailscale.'
      ),
      (
        'not comics',
        (h) => h.health = '<html>',
        "http://homelab:8080 answered, but it isn't a comic server."
      ),
    ]) {
      testWidgets('$name: says so and saves nothing', (t) async {
        final homelab = _Homelab();
        setUp(homelab);
        final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
        await open(t);
        await check(t, 'homelab:8080', 'secret');
        expect(find.text(text), findsOneWidget);
        expect(find.text('Check and Save'), findsOneWidget);
        expect(mac.calls, isEmpty);
        expect(homelab.closed, 1);
        expect(focused(t, name == 'wrong password' ? password : address), isTrue);
        // Typing clears it.
        await t.enterText(password, 'other');
        await t.pump();
        expect(find.text(text), findsNothing);
      });
    }

    testWidgets('Cancel ends the check, and its late answer saves nothing',
        (t) async {
      final homelab = _Homelab()..gate = Completer();
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      await check(t, 'homelab:8080', 'secret');
      expect(find.text('Checking…'), findsOneWidget);
      expect(find.text('Check and Save'), findsNothing);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(homelab.closed, 1);
      expect(find.text('Check and Save'), findsOneWidget);
      homelab.gate!.complete();
      await t.pumpAndSettle();
      expect(mac.calls, isEmpty);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(t.widget<TextField>(address).controller!.text, 'homelab:8080');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('a cancelled check never ends the next one', (t) async {
      final first = Completer<void>(), second = Completer<void>();
      final homelab = _Homelab()..gate = first;
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      await check(t, 'one', 'pw1');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      homelab.gate = second;
      await check(t, 'two', 'pw2');
      first.complete();
      await t.pumpAndSettle();
      expect(mac.calls, isEmpty);
      expect(find.text('Checking…'), findsOneWidget);
      second.complete();
      await t.pumpAndSettle();
      expect(mac.calls, ['reading http://two pw2 2']);
    });

    testWidgets('keyboard: Return moves on, then checks; Esc cancels, then '
        'closes', (t) async {
      final homelab = _Homelab()..gate = Completer();
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      expect(focused(t, address), isTrue);
      await t.enterText(address, 'homelab:8080');
      await t.testTextInput.receiveAction(TextInputAction.next);
      await t.pumpAndSettle();
      expect(focused(t, password), isTrue);
      expect(homelab.requests, isEmpty);
      await t.enterText(password, 'secret');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Checking…'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Check and Save'), findsOneWidget);
      expect(homelab.closed, 1);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      homelab.gate!.complete();
      await t.pumpAndSettle();
      expect(mac.calls, isEmpty);
    });

    testWidgets('leaving the screen during a check cancels it', (t) async {
      final homelab = _Homelab()..gate = Completer();
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      await check(t, 'homelab', 'secret');
      await t.pumpWidget(const SizedBox());
      expect(homelab.closed, 1);
      homelab.gate!.complete();
      await t.pumpAndSettle();
      expect(mac.calls, isEmpty);
      expect(t.takeException(), isNull);
    });

    testWidgets('a menu command that closes the form cancels the check at once',
        (t) async {
      final homelab = _Homelab()..gate = Completer();
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      await check(t, 'homelab', 'secret');
      Navigator.of(t.element(address)).popUntil((r) => r.isFirst);
      homelab.gate!.complete(); // answers while the form is still fading out
      await t.pumpAndSettle();
      expect(homelab.closed, 1);
      expect(mac.calls, isEmpty);
      expect(find.byType(MacSettingsScreen), findsOneWidget);
    });

    testWidgets('a screen opened over the form stays; the saved form goes',
        (t) async {
      final homelab = _Homelab()..gate = Completer();
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      await check(t, 'homelab', 'secret');
      final nav = Navigator.of(t.element(address));
      nav.push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Over'))));
      await t.pumpAndSettle();
      homelab.gate!.complete();
      await t.pumpAndSettle();
      expect(mac.calls, ['reading http://homelab secret 2']);
      expect(find.text('Over'), findsOneWidget);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      nav.pop();
      await t.pumpAndSettle();
      expect(find.text('http://homelab\n${on(2)}'),
          findsOneWidget);
    });

    testWidgets('a problem found under another screen leaves its focus alone',
        (t) async {
      final homelab = _Homelab()
        ..gate = Completer()
        ..syncStatus = 401;
      await pump(t, section: SettingsSection.claude, homelab: homelab);
      await open(t);
      await check(t, 'homelab', 'secret');
      final nav = Navigator.of(t.element(address));
      nav.push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
              body: TextField(key: Key('over'), autofocus: true))));
      await t.pumpAndSettle();
      homelab.gate!.complete();
      await t.pumpAndSettle();
      expect(focused(t, find.byKey(const Key('over'))), isTrue);
      nav.pop();
      await t.pumpAndSettle();
      expect(find.text('The comic server refused the password.'),
          findsOneWidget);
    });

    testWidgets('a form closed during the save leaves Settings open',
        (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, homelab: _Homelab());
      mac.saveGate = Completer();
      await open(t);
      await check(t, 'homelab', 'secret');
      expect(mac.calls, hasLength(1));
      Navigator.of(t.element(address)).popUntil((r) => r.isFirst);
      mac.saveGate!.complete(); // answers while the form is still fading out
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(MacSettingsScreen), findsOneWidget);
      expect(find.text('http://homelab\n${on(2)}'),
          findsOneWidget);
    });

    testWidgets('a saved server that fails to load is not "Not set"',
        (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
      mac.readingFails = PlatformException(code: 'x');
      await reopen(t);
      expect(find.text("LCS couldn't read which one is saved."), findsOneWidget);
      expect(inRow('Comic server', find.text('Another Server…')), findsNothing);
      expect(find.textContaining('Not used yet.'), findsNothing);
      expect(enabled(t), isFalse);
      await open(t);
      expect(find.text('Check and Save'), findsOneWidget);
    });

    testWidgets('last used is read again when Settings opens again', (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
      expect(find.text(hint), findsOneWidget);
      mac.reading = MacReadingServer(
          url: saved.url, issuesRead: 412, lastUsed: DateTime(2025, 1, 2, 9));
      await reopen(t);
      expect(
          find.text(
              'Claude last used this on Jan 2, 2025 at 9:00 AM.'),
          findsOneWidget);
    });

    testWidgets('a failed save keeps the form and reads the row again',
        (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved, homelab: _Homelab());
      mac.fail = PlatformException(code: 'keychain', message: 'could not');
      final before = mac.readingReads;
      await open(t);
      await check(t, 'other', 'secret');
      expect(find.text("Couldn't save the comic server. Try again."),
          findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(mac.readingReads, before + 1);
      expect(find.text('http://homelab:8080\n$unreadable'), findsOneWidget);
      expect(find.textContaining("It's on."), findsNothing);
      expect(enabled(t), isFalse);
      mac.fail = null;
      await t.tap(find.text('Check and Save'));
      await t.pumpAndSettle();
      expect(mac.calls.last, 'reading http://other secret 2');
      expect(find.text('http://other\n${on(2)}'), findsOneWidget);
      expect(enabled(t), isTrue);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('Remove clears the row; a failure says so and reads again',
        (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
      expect(find.text('http://homelab:8080\n${on(412)}'),
          findsOneWidget);
      mac.fail = PlatformException(code: 'keychain', message: 'could not');
      final before = mac.readingReads;
      await t.tap(inRow('Comic server', find.text('Remove')));
      await t.pumpAndSettle();
      expect(find.text("Couldn't remove the comic server. Try again."),
          findsOneWidget);
      expect(mac.readingReads, before + 1);
      expect(enabled(t), isTrue);
      mac.fail = null;
      await t.tap(inRow('Comic server', find.text('Remove')));
      await t.pumpAndSettle();
      expect(mac.calls, ['removeReading', 'removeReading']);
      expect(inRow('Comic server', find.text('Another Server…')), findsOneWidget);
      expect(enabled(t), isFalse);
    });

    testWidgets('Connect… asks Claude, and claims nothing', (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
      await t.tap(connect);
      await t.pumpAndSettle();
      expect(mac.calls, ['connect']);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('Connected to Claude'), findsNothing);
      expect(find.text(hint), findsOneWidget);
    });

    testWidgets('no Claude: says so, and the button opens the download page',
        (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
      mac.fail = PlatformException(code: 'noClaude', message: 'x');
      await t.tap(connect);
      await t.pumpAndSettle();
      expect(find.text("Claude isn't installed on this Mac."), findsOneWidget);
      mac.fail = null;
      await t.tap(find.text('Get Claude'));
      await t.pumpAndSettle();
      expect(mac.calls, ['connect', 'open https://claude.ai/download']);
    });

    for (final (error, text) in <(PlatformException, String)>[
      (
        PlatformException(
            code: 'moveLCS',
            message: 'Move LCS to your Applications folder first.'),
        'Move LCS to your Applications folder first.'
      ),
      (
        PlatformException(code: 'extension', message: 'ditto: 1'),
        "Couldn't connect Claude. Try again."
      ),
    ]) {
      testWidgets('connect fails with ${error.code}', (t) async {
        final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
        mac.fail = error;
        await t.tap(connect);
        await t.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        expect(find.text('Get Claude'), findsNothing);
      });
    }

    for (final (used, text) in [
      (DateTime(2026, 12, 22, 14, 15), 'today at 2:15 PM'),
      (DateTime(2026, 12, 21, 23, 5), 'yesterday at 11:05 PM'),
      (DateTime(2026, 11, 3, 9), 'on Nov 3, 2026 at 9:00 AM'),
    ]) {
      testWidgets('last used $text', (t) async {
        await withClock(Clock.fixed(DateTime(2026, 12, 22, 18)), () async {
          await pump(t, section: SettingsSection.claude,
              reading: MacReadingServer(
                  url: 'http://a', issuesRead: 1, lastUsed: used));
          expect(find.text('Claude last used this $text.'),
              findsOneWidget);
        });
      });
    }

    testWidgets('coming back to LCS reads the last use again', (t) async {
      final (mac, _, _) = await pump(t, section: SettingsSection.claude, reading: saved);
      expect(find.text(hint), findsOneWidget);
      mac.reading = MacReadingServer(
          url: saved.url, issuesRead: 412, lastUsed: DateTime(2025, 1, 2, 9));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.textContaining('Claude last used this'), findsOneWidget);
    });

    testWidgets('Use This Mac saves its own address, with nothing typed',
        (t) async {
      final homelab = _Homelab();
      final (mac, _, _) =
          await pump(t, section: SettingsSection.claude, homelab: homelab);
      expect(find.textContaining(claudeSees), findsOneWidget,
          reason: 'said before the press');
      await t.tap(find.text('Use This Mac'));
      await t.pumpAndSettle();
      expect(mac.calls, ['reading http://127.0.0.1:18081 old-pw 2 own']);
      expect(inRow('Comic server', find.text('This Mac')), findsOneWidget);
      expect(find.text(on(2)), findsOneWidget);
      expect(find.text('Use This Mac'), findsNothing);
      expect(enabled(t), isTrue);
    });

    testWidgets("Use This Mac waits for the server, and says when it doesn't "
        'answer', (t) async {
      await pump(t, state: 'stopped', section: SettingsSection.claude);
      expect(
          t.widget<TextButton>(find.widgetWithText(TextButton, 'Use This Mac'))
              .enabled,
          isFalse);
      expect(find.textContaining('To use this Mac, start its server'),
          findsOneWidget);
      await t.pumpWidget(const SizedBox());
      final (mac, _, _) = await pump(t,
          section: SettingsSection.claude, homelab: _Homelab()..down = true);
      await t.tap(find.text('Use This Mac'));
      await t.pumpAndSettle();
      expect(find.textContaining("This Mac's server didn't answer"),
          findsOneWidget);
      expect(mac.calls, isEmpty);
      expect(find.text('Use This Mac'), findsOneWidget);
    });

    testWidgets("a server that's off says so with the time, until it's back",
        (t) async {
      final homelab = _Homelab()..down = true;
      await withClock(Clock.fixed(DateTime(2026, 12, 22, 15, 14)), () async {
        await pump(t,
            section: SettingsSection.claude, reading: saved, homelab: homelab);
        expect(
            find.text("http://homelab:8080\nCan't reach it. Last tried today at "
                "3:14 PM. Check that it's on, and that this Mac is on the same "
                'network.'),
            findsOneWidget);
        homelab.down = false;
        await t.tap(find.text('Try Again'));
        await t.pumpAndSettle();
        expect(find.text('http://homelab:8080\n${on(412)}'), findsOneWidget);
        expect(find.text('Try Again'), findsNothing);
        // Looked at again each time the tab opens.
        homelab.down = true;
        await show(t, SettingsSection.general);
        await show(t, SettingsSection.claude);
        expect(find.textContaining("Can't reach it"), findsOneWidget);
      });
    });

    testWidgets("this Mac's own server, stopped, isn't asked", (t) async {
      final homelab = _Homelab();
      await pump(t,
          state: 'stopped',
          section: SettingsSection.claude,
          homelab: homelab,
          reading: const MacReadingServer(
              url: 'http://127.0.0.1:18081', issuesRead: 2, own: true));
      expect(find.textContaining('Start the server on the Server page.'),
          findsOneWidget);
      expect(homelab.requests, isEmpty);
    });

    testWidgets('after Connect… it says to press Install, until Claude uses it',
        (t) async {
      final at = DateTime(2026, 12, 22, 15);
      final (mac, _, _) = await pump(t,
          section: SettingsSection.claude,
          reading: MacReadingServer(
              url: saved.url, issuesRead: 412, connectedAt: at));
      expect(find.textContaining('Press Install in its window'), findsOneWidget);
      mac.reading = MacReadingServer(
          url: saved.url,
          issuesRead: 412,
          connectedAt: at,
          lastUsed: at.add(const Duration(minutes: 2)));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.textContaining('Press Install'), findsNothing);
      expect(find.textContaining('Claude last used this'), findsOneWidget);
    });

    testWidgets('LCS that moved asks to connect again', (t) async {
      final (mac, _, _) = await pump(t,
          section: SettingsSection.claude,
          reading: MacReadingServer(
              url: saved.url,
              issuesRead: 412,
              moved: true,
              connectedAt: DateTime(2026),
              lastUsed: DateTime(2026, 2)));
      expect(find.textContaining("LCS isn't where it was"), findsOneWidget);
      await t.tap(find.text('Connect Again…'));
      await t.pumpAndSettle();
      expect(mac.calls, ['connect']);
    });

    testWidgets('an update for Claude says so, until it is connected again',
        (t) async {
      MacReadingServer server({required bool outdated}) => MacReadingServer(
          url: saved.url,
          issuesRead: 412,
          outdated: outdated,
          connectedAt: DateTime(2026),
          lastUsed: DateTime(2026, 2));
      final (mac, _, _) = await pump(t,
          section: SettingsSection.claude, reading: server(outdated: true));
      expect(find.textContaining('something newer for Claude'), findsOneWidget);
      mac.reading = server(outdated: false); // as Connect leaves it
      await t.tap(find.text('Update…'));
      await t.pumpAndSettle();
      expect(mac.calls, ['connect']);
      expect(find.textContaining('something newer'), findsNothing);
      expect(connect, findsOneWidget);
    });

    group('Test', () {
      final button = find.widgetWithText(TextButton, 'Test');
      Future<void> press(WidgetTester t) async {
        await t.ensureVisible(button);
        await t.tap(button);
        await t.pumpAndSettle();
      }

      testWidgets('shows what Claude would get', (t) async {
        final (mac, _, _) =
            await pump(t, section: SettingsSection.claude, reading: saved);
        mac.tried = (
          ok: true,
          text: '{"totals":{"series":1,"issues":12,"issues_finished":3},'
              '"recent_sessions":[{"series":"Saga (2012)","issue":"Saga 3"}]}'
        );
        mac.tryGate = Completer();
        await press(t);
        expect(find.text('Asking what Claude would ask…'), findsOneWidget);
        expect(t.widget<TextButton>(find.widgetWithText(TextButton, 'Testing…')).enabled,
            isFalse);
        mac.tryGate!.complete();
        await t.pumpAndSettle();
        expect(
            find.text('It works. Claude can see 12 comics in 1 series, 3 '
                'finished. You last read Saga (2012), Saga 3.'),
            findsOneWidget);
        expect(mac.calls, ['try']);
      });

      testWidgets('shows each problem as Claude would, with what to do',
          (t) async {
        final (mac, _, _) =
            await pump(t, section: SettingsSection.claude, reading: saved);
        // The helper's own sentences (gutter-server's mcpserver/client.go).
        for (final problem in const [
          "LCS isn't running on this Mac, or its server is stopped. Open LCS, start the server, and ask again.",
          'The comic server refused the password. In LCS, open Settings, then Claude, and save the new one.',
          "LCS can't read the saved password. In LCS, open Settings, then Claude, and save the comic server again.",
          "Can't reach your comic server at http://homelab:8080. Check that it's on, and that this Mac is on the same network.",
        ]) {
          mac.tried = (ok: false, text: problem);
          await press(t);
          expect(find.text(problem), findsOneWidget);
        }
        mac.tried = null;
        await press(t);
        expect(find.text(claudeSilent), findsOneWidget);
        mac.tried = (ok: true, text: 'nonsense');
        await press(t);
        expect(find.text(claudeSilent), findsOneWidget);
        mac.tried = (ok: true, text: '{"totals":{"series":0,"issues":0}}');
        await press(t);
        expect(find.textContaining('has no comics yet'), findsOneWidget);
      });

      testWidgets('an LCS that moved works, but not for Claude', (t) async {
        final (mac, _, _) = await pump(t,
            section: SettingsSection.claude,
            reading: MacReadingServer(
                url: saved.url, issuesRead: 1, moved: true, lastUsed: DateTime(2026)));
        mac.tried = (ok: true, text: '{"totals":{"series":1,"issues":1}}');
        await press(t);
        expect(find.textContaining("Claude can't find it: LCS was moved"),
            findsOneWidget);
      });
    });

    testWidgets("this Mac's own address, typed, is saved as This Mac",
        (t) async {
      final (mac, _, _) = await pump(t,
          section: SettingsSection.claude, homelab: _Homelab());
      await open(t);
      await check(t, 'localhost:18081', 'not this one');
      expect(mac.calls.last, endsWith('not this one 2'));
      await open(t);
      await check(t, 'localhost:18081', 'old-pw');
      expect(mac.calls.last, startsWith('reading http://127.0.0.1:18081 '));
      expect(mac.calls.last, endsWith(' own'));
    });

    testWidgets('a password that is gone is why Connect… is grey', (t) async {
      await pump(t,
          section: SettingsSection.claude,
          reading: const MacReadingServer(
              url: 'http://a', issuesRead: 1, passwordReadable: false));
      expect(enabled(t), isFalse);
      expect(find.textContaining('First choose the comic server again'),
          findsOneWidget);
    });

    testWidgets('questions to copy, once Claude is connected', (t) async {
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      await pump(t, section: SettingsSection.claude, reading: saved);
      expect(find.text('Ask Claude:'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await pump(t,
          section: SettingsSection.claude,
          reading: MacReadingServer(
              url: saved.url, issuesRead: 412, connectedAt: DateTime(2026)));
      expect(find.text('Copy'), findsNWidgets(claudeQuestions.length));
      for (var i = 0; i < claudeQuestions.length; i++) {
        await t.ensureVisible(find.text('Copy').at(i));
        await t.tap(find.text('Copy').at(i));
        await t.pump();
      }
      expect(copied, claudeQuestions);
      await t.pumpAndSettle();
      expect(find.text('Copied. Paste it in Claude.'), findsOneWidget);
    });

    testWidgets('the page question comes with the switch, which says where '
        'pages go', (t) async {
      await pump(t,
          section: SettingsSection.claude,
          reading: MacReadingServer(
              url: saved.url, issuesRead: 1, connectedAt: DateTime(2026)));
      expect(find.textContaining('is sent to Anthropic'), findsOneWidget);
      expect(find.textContaining(claudePageQuestion), findsNothing);
      await t.tap(find.text('Let Claude see comic pages'));
      await t.pumpAndSettle();
      expect(find.textContaining(claudePageQuestion), findsOneWidget);
    });

    testWidgets('a long address fits the smallest window', (t) async {
      final long = 'http://${'averylonghostname' * 12}.example:8080';
      await pump(t, section: SettingsSection.claude,
          width: 960,
          homelab: _Homelab()..down = true,
          reading: MacReadingServer(url: long, issuesRead: 9));
      expect(t.takeException(), isNull);
      t.view.physicalSize = const Size(960, 640);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(connect, 100,
          scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(inRow('Comic server', find.text('Change…')));
      await t.pumpAndSettle();
      await open(t);
      await t.enterText(password, 'x');
      await t.tap(find.text('Check and Save'));
      await t.pumpAndSettle();
      expect(find.textContaining("Can't reach your comic server"),
          findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
