import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/opds_client.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

// A comic that takes its time to open can be left at any moment.

const _source = ServerSource(
    id: 'cw',
    name: 'Calibre-Web',
    type: SourceType.opds,
    baseUrl: 'https://books.example.com',
    authType: AuthType.none,
    catalogPath: '/opds');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;
  late Completer<void> hold;
  final close = find.byKey(const Key('reader.closeEarly'));

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
      () => FakeComicServer()
        ..comics['c1'] = List.filled(4, const PageSpec(650, 1000)),
      (s) => server = s,
      () => server);
  setUp(() => hold = Completer<void>());
  tearDown(() {
    if (!hold.isCompleted) hold.complete();
    isMac = newLook = false;
  });

  Future<void> leaves(WidgetTester t) async {
    await settleUntil(t, () => close.evaluate().isNotEmpty);
    await t.tap(close);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(ReaderScreen), findsNothing);
    expect(find.text('below'), findsOneWidget);
    // Nothing was read.
    expect(server.requestsWhere((r) => r.path.startsWith('/reading')), isEmpty);
    hold.complete();
    await settleImages(t, rounds: 5);
    expect(t.takeException(), isNull);
    await disposeReader(t);
  }

  for (final look in [false, true]) {
    testWidgets('while the server is asked about it (look D: $look)',
        (t) async {
      newLook = look;
      server.holdInfo = hold.future;
      await pumpReader(t, server: server, tempDir: env, overRoute: true);
      await leaves(t);
    });
  }

  for (final mode in ['page', 'scroll']) {
    testWidgets('while its first page is on its way ($mode)', (t) async {
      server.settings = {'page_fit': 'fitHeight', 'reading_mode': mode};
      server.holdPages = hold.future;
      await pumpReader(t, server: server, tempDir: env, overRoute: true);
      await leaves(t);
    });

    testWidgets('gone once a page shows ($mode)', (t) async {
      server.settings = {'page_fit': 'fitHeight', 'reading_mode': mode};
      server.holdPages = hold.future;
      await pumpReader(t, server: server, tempDir: env, overRoute: true);
      await settleUntil(t, () => close.evaluate().isNotEmpty);
      hold.complete();
      await settleUntil(t, () => close.evaluate().isEmpty);
      await settleImages(t);
      expect(close, findsNothing);
      expect(find.byType(ReaderScreen), findsOneWidget);
      await disposeReader(t);
    });
  }

  testWidgets('while its whole file downloads, which stops', (t) async {
    final id = opdsFileComicId('/opds/download/7/cbz/', '/opds');
    final manager = DownloadManager(
        baseDir: env.path,
        httpClient: MockClient((_) async {
          await hold.future;
          return http.Response('', 500);
        }));
    addTearDown(manager.dispose);
    await pumpReader(t,
        server: server,
        tempDir: env,
        overRoute: true,
        comicId: id,
        comicPath: 'Saga #1',
        extraOverrides: [
          activeSourceProvider.overrideWithValue(_source),
          downloadManagerProvider.overrideWithValue(manager),
        ]);
    await t.pump();
    expect(find.text('Downloading this comic…'), findsOneWidget);
    await leaves(t);
    expect(manager.currentState.all, isEmpty);
  });

  testWidgets('not on the Mac', (t) async {
    isMac = true;
    server.holdInfo = hold.future;
    await pumpReader(t, server: server, tempDir: env, overRoute: true);
    await settleImages(t, rounds: 30);
    expect(close, findsNothing);
    hold.complete();
    await settleImages(t, rounds: 5);
    await disposeReader(t);
  });
}
