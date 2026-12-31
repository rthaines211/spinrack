import 'dart:async';
import 'dart:io';

import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/reader_provider.dart';
import 'package:comic_reader_app/providers/remote_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/opened_comic.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:comic_reader_app/widgets/open_comic.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

/// The helper: writes three pages, unless [fails] or [never].
class _Mac extends MacServer {
  String? fails;
  bool never = false, stopped = false;
  final unpackAsked = <String>[];

  @override
  Future<Map<String, dynamic>> unpackComic(String path, String dir) async {
    unpackAsked.add(path);
    if (never) return Completer<Map<String, dynamic>>().future;
    if (fails case final why?) {
      throw PlatformException(code: 'unpackComic', message: why);
    }
    final page = img.encodePng(img.Image(width: 65, height: 100));
    for (var i = 1; i <= 3; i++) {
      File(p.join(dir, '$i.jpg')).writeAsBytesSync(page);
    }
    return {
      'pages': 3,
      'title': 'Pages of Night',
      'series': 'Night',
      'number': '4',
      'right_to_left': false
    };
  }

  @override
  Future<void> stopUnpacking() async => stopped = true;
}

class _Status extends MacServerNotifier {
  _Status(this.up);
  final bool up;
  @override
  MacServerStatus? build() => MacServerStatus.fromMap(
      {'state': up ? 'running' : 'stopped', 'port': 18081, 'password': 'x'});
}

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
  @override
  void reportOutcome(bool reachedServer) {}
}

class _Api extends ApiClient {
  _Api(String url) : super(baseUrl: url, deviceId: 'd');
  NotListed why = const NotListed(listed: false, text: '');
  @override
  Future<NotListed> whyNotListed(String path) async => why;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;
  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
      () => FakeComicServer()
        ..comics['c9'] = [for (var i = 0; i < 4; i++) const PageSpec(65, 100)],
      (s) => server = s,
      () => server);
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<(_Mac, _Api, MirrorDatabase, WidgetRef)> pump(WidgetTester t,
      {bool up = false}) async {
    SharedPreferences.setMockInitialValues({
      'server_url': server.url,
      'tap_zone_onboarding_v2_shown': true,
      'bedtime_reminder_on': false
    });
    final prefs = await SharedPreferences.getInstance();
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final mac = _Mac();
    final api = _Api(server.url);
    late WidgetRef ref;
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        apiClientProvider.overrideWithValue(api),
        mirrorDbProvider.overrideWithValue(db),
        syncQueueProvider
            .overrideWithValue(SyncQueue(queuePath: '${env.path}/open.json')),
        connectivityProvider.overrideWith(_Online.new),
        remoteCommandsProvider.overrideWithValue(
            () => const Stream<Map<String, dynamic>>.empty()),
        macServerClientProvider.overrideWithValue(mac),
        macServerProvider.overrideWith(() => _Status(up)),
        docsDirProvider.overrideWith((_) async => env.path),
      ],
      child: MaterialApp(
          navigatorKey: navigatorKey,
          home: Consumer(builder: (_, r, _) {
            ref = r;
            return const Text('window');
          })),
    ));
    return (mac, api, db, ref);
  }

  ReaderState state(WidgetTester t) {
    final s = t.widget<ReaderScreen>(find.byType(ReaderScreen));
    return ProviderScope.containerOf(t.element(find.byType(ReaderScreen)))
        .read(readerProvider((
          comicId: s.comicId,
          comicPath: s.comicPath,
          seriesIssues: s.seriesIssues,
          currentIssueIndex: s.currentIssueIndex
        )))
        .value!;
  }

  Directory pagesOf(String path) => Directory(
      p.join(env.path, 'downloads', 'default', openedComicId(path)));

  testWidgets('a comic in no folder opens, also with the server off', (t) async {
    final (mac, _, _, ref) = await pump(t);
    unawaited(openComicFile(ref, '/Users/me/Downloads/Night 4.cbz'));
    await settleUntil(
        t, () => find.byType(ReaderScreen).evaluate().isNotEmpty && pageReady(t));
    expect(mac.unpackAsked, ['/Users/me/Downloads/Night 4.cbz']);
    expect(state(t).info?.pageCount, 3);
    expect(state(t).info?.title, 'Pages of Night');
    expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).private, isTrue);
    expect(server.requestsWhere((r) => r.path.contains('/comics/')), isEmpty);

    // Nothing of it stays behind, on the server or here.
    final dirs = Directory(p.join(env.path, 'downloads'))
        .listSync(recursive: true)
        .whereType<File>();
    expect(dirs, isNotEmpty);
    await t.runAsync(() async => navigatorKey.currentState!.pop());
    await settleUntil(t, () => find.byType(ReaderScreen).evaluate().isEmpty);
    await settleImages(t, rounds: 5);
    expect(
        Directory(p.join(env.path, 'downloads'))
            .listSync(recursive: true)
            .whereType<File>(),
        isEmpty);
    expect(server.requestsWhere((r) => r.method != 'GET'), isEmpty);
    await disposeReader(t);
  });

  testWidgets("one that can't be read says why", (t) async {
    final (mac, _, _, ref) = await pump(t);
    mac.fails = 'This file is damaged. Download it again.';
    unawaited(openComicFile(ref, '/a/Bad.cbz'));
    await settleUntil(
        t, () => find.text("LCS can't open Bad.cbz").evaluate().isNotEmpty);
    expect(find.text('This file is damaged. Download it again.'), findsOneWidget);
    expect(find.byType(ReaderScreen), findsNothing);
    expect(pagesOf('/a/Bad.cbz').existsSync(), isFalse);
  });

  testWidgets('Cancel stops the unpacking and opens nothing', (t) async {
    final (mac, _, _, ref) = await pump(t);
    mac.never = true;
    unawaited(openComicFile(ref, '/a/Big.cbz'));
    await settleUntil(t, () => find.text('Cancel').evaluate().isNotEmpty);
    expect(find.text('Opening Big.cbz…'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await settleUntil(t, () => find.text('Cancel').evaluate().isEmpty);
    expect(mac.stopped, isTrue);
    expect(find.byType(ReaderScreen), findsNothing);
    expect(find.textContaining("can't open"), findsNothing);
  });

  testWidgets('one in the library opens there, not as a loose file', (t) async {
    final (mac, api, _, ref) = await pump(t, up: true);
    api.why = const NotListed(listed: true, text: '', comicId: 'c9');
    unawaited(openComicFile(ref, '/Comics/Saga 9.cbz'));
    await settleUntil(
        t, () => find.byType(ReaderScreen).evaluate().isNotEmpty && pageReady(t));
    final reader = t.widget<ReaderScreen>(find.byType(ReaderScreen));
    expect((reader.comicId, reader.private), ('c9', false));
    expect(mac.unpackAsked, isEmpty);
    await disposeReader(t);
  });
}
