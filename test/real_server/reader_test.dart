// The reader itself, on a comic that the real LCS serves: the page on screen, a
// turn, and the place that arrives at the server.
//
// To run: tools/real_server_tests.sh
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/services/api_client.dart';

import '../reader/fake_comic_server.dart';
import '../reader/harness.dart';
import 'lcs.dart';

/// The reader's harness, at the real server's address.
class _Real extends FakeComicServer {
  _Real(this.url);
  @override
  final String url;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (lcsProgram == null) {
    test('the reader on the real LCS', () {},
        skip: 'needs a built LCS: tools/real_server_tests.sh');
    return;
  }

  late Directory env;
  late RealLcs lcs;
  setUpAll(() async {
    env = await initReaderTestEnv();
    lcs = await RealLcs.start(open: true);
  });
  tearDownAll(() => lcs.stop());
  setUp(() {
    isMac = true;
    resetImageCaches();
  });
  tearDown(() => isMac = false);

  testWidgets('a comic opens, turns, and its place is in LCS', (tester) async {
    final comic = idOf('Saga (2012)/Saga 001.cbz');
    final api = ApiClient(baseUrl: lcs.url, deviceId: 'test-device');
    await tester.runAsync(() async => api.updateSettings(
        (await api.getSettings()).copyWith(pageFit: 'fitHeight')));

    final reader = await pumpReader(tester, server: _Real(lcs.url),
        tempDir: env, comicId: comic, comicPath: 'Saga (2012)/Saga 001.cbz', seriesId: 'saga-2012');
    await settleUntil(tester, () => pageReady(tester));
    expect(reader.stateOf(tester).info?.pageCount, 4);
    expect([for (final w in tester.widgetList(pageImages)) pageUrlOf(w)],
        contains('${lcs.url}/comics/$comic/pages/0'));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settleImages(tester);
    expect(reader.stateOf(tester).currentPage, 1);

    int? saved;
    for (var i = 0; i < 40 && saved != 1; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      saved = await tester.runAsync<int?>(() async => (await api.getReadingList())
          .where((p) => p.comicId == comic).firstOrNull?.currentPage);
    }
    expect(saved, 1);

    await disposeReader(tester);
    // The connections that LCS keeps open for a next request.
    await tester.pump(const Duration(seconds: 20));
  });
}
