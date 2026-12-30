import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:comic_reader_app/widgets/bubble_pop_overlay.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

/// Panels zoom on a comic that is only on the device: the bundled sample, read
/// from its files, with the panels the model finds in it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(FakeComicServer.new, (s) => server = s, () => server);

  int? shown(WidgetTester tester) {
    final f = find.byType(BubblePopOverlay);
    return f.evaluate().isEmpty
        ? null
        : tester.widget<BubblePopOverlay>(f).label;
  }

  Future<void> tapRight(WidgetTester tester) async {
    await tester.tapAt(const Offset(700, 300));
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('the sample comic steps through its panels', (tester) async {
    const channel = MethodChannel('app.comic_reader/panels');
    final messenger = tester.binding.defaultBinaryMessenger;
    var asked = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked++;
      // About what the bundled model finds on the sample's second page (three
      // wide panels), in its own 640-pixel square.
      return Float32List.fromList([
        230.7, 101.2, 409.8, 202.4, .98, .98, //
        229.2, 318.5, 412.1, 191.2, .98, .98,
        229.2, 529.5, 412.9, 192.4, .98, .98,
      ]);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final id = (await tester.runAsync(() async {
      final cbz = File(p.join(env.path, 'Pepper&Carrot 001.cbz'));
      await cbz.writeAsBytes(
          await File('assets/sample/pepper_carrot_001.cbz').readAsBytes());
      return (await importCbz(
              cbzPath: cbz.path, docsDir: env.path, sourceId: 'loc'))
          .comicId;
    }))!;
    server.comics[id] = List.filled(5, portraitPage);
    server.settings = {'zoom_mode': 'panels', 'page_fit': 'fitHeight'};

    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        comicId: id,
        initialPage: 1,
        extraOverrides: [
          activeSourceProvider.overrideWithValue(
              const ServerSource.local(id: 'loc', isDefault: true)),
        ]);
    await settleUntil(tester, () => pageReady(tester) && asked > 0);
    await settleImages(tester, rounds: 20);
    for (final step in [1, 2, 3]) {
      await tapRight(tester);
      expect(shown(tester), step);
      expect(h.stateOf(tester).currentPage, 1);
    }
    await tapRight(tester);
    expect(h.stateOf(tester).currentPage, 2, reason: 'after the last panel');
    await settleUntil(tester, () => asked > 2);
    await settleImages(tester, rounds: 20);
    await tapRight(tester);
    expect(shown(tester), 1, reason: 'the next page too');
    await disposeReader(tester);
  });
}
