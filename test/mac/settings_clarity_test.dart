import 'dart:typed_data';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/seen_device.dart';
import 'package:comic_reader_app/providers/connected_devices_provider.dart';
import 'package:comic_reader_app/providers/mac_data_file_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/data_file_problem.dart';
import 'package:comic_reader_app/widgets/get_spinrack.dart';
import 'package:comic_reader_app/widgets/mac_help.dart';
import 'package:comic_reader_app/widgets/match_key_form.dart';
import 'package:comic_reader_app/widgets/server_problem.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_comicvine.dart';

class _Mac extends MacServer {
  final did = <String>[];
  Rect? sharedFrom;
  @override
  Future<Uint8List> qrCode(String text) async => Uint8List.fromList(kPng);
  @override
  Future<void> share(String url, Rect from) async {
    did.add('share $url');
    sharedFrom = from;
  }

  @override
  Future<void> openUrl(String url) async => did.add('open $url');
  @override
  Future<void> setComicVineKey(String key) async => did.add('key');
  @override
  Future<bool> hasComicVineKey() async => true;
}

/// One white pixel.
const kPng = [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, //
  0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84, 120, //
  156, 99, 248, 255, 255, 255, 127, 0, 9, 251, 3, 253, 5, 67, 69, 202, 0, 0, //
  0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
];

MacServerStatus _status(Map<String, Object?> m) => MacServerStatus.fromMap({
      'state': 'running',
      'port': 18081,
      'password': 'pw',
      'folders': [
        {'path': '/c', 'online': true}
      ],
      ...m,
    });

class _Server extends MacServerNotifier {
  _Server(this.first);
  final MacServerStatus first;
  @override
  MacServerStatus? build() => first;
  void now(Map<String, Object?> m) => state = _status(m);
}

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  bool up = false;
  @override
  Future<List<VolumeHit>> searchReviewVolumes(String query,
          {String? seriesId}) async =>
      up ? const [] : throw Exception('no answer');
}

class _Devices extends ConnectedDevicesNotifier {
  _Devices(this.answer);
  List<SeenDevice>? answer;
  @override
  Future<void> refresh() async => state = answer;
}

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<(_Mac, ProviderContainer)> pump(WidgetTester t, Widget child,
      {Map<String, Object> prefs = const {},
      MacServerStatus? status,
      _Api? api,
      _Devices? devices}) async {
    t.view.physicalSize = const Size(1000, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues(prefs);
    final saved = await SharedPreferences.getInstance();
    final mac = _Mac();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(saved),
        macServerClientProvider.overrideWithValue(mac),
        macServerProvider.overrideWith(() => _Server(status ?? _status({}))),
        apiClientProvider.overrideWithValue(api ?? _Api()),
        FakeComicVine().override,
        if (devices != null) connectedDevicesProvider.overrideWith(() => devices),
      ],
      child: MaterialApp(
          home: Scaffold(
              body: Center(child: SizedBox(width: 560, child: child)))),
    ));
    await t.pumpAndSettle();
    return (
      mac,
      ProviderScope.containerOf(t.element(find.byType(Scaffold)))
    );
  }

  testWidgets('Share… opens the Mac share menu under the button', (t) async {
    final (mac, _) = await pump(t, GetSpinRack(onBack: () {}));
    await t.tap(find.text('Share…'));
    expect(mac.did, ['share $spinRackStoreUrl']);
    expect(mac.sharedFrom!.contains(t.getCenter(find.text('Share…'))), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('a part of LCS that is missing: words, and where to get it',
      (t) async {
    final p = serverProblems(
        _status({'state': 'stopped', 'problem': 'missing', 'detail': 'x'}), 0);
    expect(p.single.kind, ServerProblemKind.missing);
    final (mac, _) = await pump(t, ServerProblemRow(problem: p.single));
    expect(find.text('A part of LCS is missing'), findsOneWidget);
    await t.tap(find.text('Download LCS'));
    expect(mac.did, ['open $lcsDownloadUrl']);
  });

  testWidgets('a data file that is gone leads to its place in Settings',
      (t) async {
    await pump(
        t, const DataFileProblem(BadDataFile(path: '/x', text: 'It is gone.')));
    await t.tap(find.text('Open Settings'));
    await t.pumpAndSettle();
    expect(find.byType(MacSettingsScreen), findsOneWidget);
    expect(find.text('Matching data:'), findsOneWidget);
  });

  group('after a key is saved', () {
    Future<(ProviderContainer, _Api, List<int>)> save(
        WidgetTester t, String state) async {
      final api = _Api();
      final done = <int>[];
      final (_, c) = await pump(
          t, MatchKeyForm(query: 'Saga', onDone: () => done.add(1)),
          status: _status({'state': state}), api: api);
      await t.enterText(find.byType(TextField), 'abc');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pump();
      return (c, api, done);
    }

    testWidgets('it waits as long as the server is starting, and says so',
        (t) async {
      final (_, api, done) = await save(t, 'starting');
      expect(find.textContaining('still starting'), findsNothing);
      for (var i = 0; i < 180; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(find.textContaining('The server is still starting'),
          findsOneWidget);
      expect(find.textContaining("didn't start again"), findsNothing);
      api.up = true;
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(done, [1]);
    });

    testWidgets("a server that doesn't start is said after a while", (t) async {
      final (c, _, done) = await save(t, 'starting');
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      (c.read(macServerProvider.notifier) as _Server).now({'state': 'stopped'});
      for (var i = 0; i < 45; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(find.textContaining("didn't start again"), findsOneWidget);
      expect(find.textContaining('still starting'), findsNothing);
      expect(done, isEmpty);
    });
  });

  group('SpinRack is mentioned', () {
    final iPad = SeenDevice(id: 'a', name: 'iPad', lastSeen: DateTime.now());

    Future<ProviderContainer> finish(WidgetTester t,
        {int finished = 3, _Devices? devices}) async {
      final (_, c) = await pump(t, const SizedBox(),
          prefs: {'review_finished_count': finished},
          devices: devices ?? _Devices([]));
      return c;
    }

    Future<void> leave(WidgetTester t, ProviderContainer c) async {
      mentionSpinRack(t.state<NavigatorState>(find.byType(Navigator).first), c);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
    }

    final intro = find.textContaining("You've finished three comics");

    testWidgets('once, with the App Store code', (t) async {
      final c = await finish(t);
      await leave(t, c);
      expect(intro, findsOneWidget);
      expect(find.bySemanticsLabel('QR code for SpinRack in the App Store'),
          findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      await leave(t, c);
      expect(intro, findsNothing);
    });

    testWidgets('not before the third comic, nor to someone who has it',
        (t) async {
      await leave(t, await finish(t, finished: 2));
      expect(intro, findsNothing);
      await t.pumpWidget(const SizedBox());
      await leave(t, await finish(t, devices: _Devices([iPad])));
      expect(intro, findsNothing);
      await t.pumpWidget(const SizedBox());
      final c = await finish(t);
      c.read(iPadLineProvider.notifier).hide();
      await leave(t, c);
      expect(intro, findsNothing);
    });

    testWidgets("another time when LCS can't tell", (t) async {
      final devices = _Devices(null);
      final c = await finish(t, devices: devices);
      await leave(t, c);
      expect(intro, findsNothing);
      devices.answer = [];
      await leave(t, c);
      expect(intro, findsOneWidget);
    });
  });
}
