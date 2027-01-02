import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/comic_info.dart';
import 'package:comic_reader_app/services/handoff.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

/// Task 780: the comic open on the Mac is offered to the person's iPad.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;
  final said = <MethodCall>[];

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(5, portraitPage)
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );
  setUp(() {
    isMac = true;
    said.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(Handoff.channel, (c) async {
      said.add(c);
      return null;
    });
  });
  tearDown(() => isMac = false);

  const known = {'lcs_id_default': '0123456789abcdef0123456789abcdef'};
  Map<Object?, Object?> last() => said.last.arguments as Map;

  testWidgets('follows the page and goes with the reader', (t) async {
    await pumpReader(t, server: server, tempDir: env, initialPage: 2, extraPrefs: known);
    await settleUntil(t, () => said.isNotEmpty);
    await settleImages(t);
    expect(said.map((c) => (c.arguments as Map)['page']).toSet(), {2},
        reason: 'never page 1 on the way in');
    expect(last(), containsPair('comic', 'c1'));
    expect(last(), containsPair('server', known.values.single));
    expect(last(), containsPair('pages', 5));

    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settleUntil(t, () => last()['page'] == 3);

    await disposeReader(t);
    expect(said.last.method, 'clear');
  });

  testWidgets('private reading offers nothing', (t) async {
    await pumpReader(t, server: server, tempDir: env, private: true, extraPrefs: known);
    await settleImages(t);
    expect(said, isEmpty);
    await disposeReader(t);
  });

  testWidgets('an iPad offers nothing', (t) async {
    isMac = false;
    await pumpReader(t, server: server, tempDir: env, extraPrefs: known);
    await settleImages(t);
    expect(said, isEmpty);
    await disposeReader(t);
  });

  test('an LCS that does not say who it is offers nothing', () {
    const info = ComicInfo(title: 'x.cbz', series: 'Saga', number: '12', pageCount: 24);
    HandoffPage? of(String? server, {ComicInfo? i = info}) =>
        HandoffPage.of(server: server, comic: 'c', info: i, page: 99);
    expect(of(null), isNull);
    expect(of('abc', i: null), isNull);
    expect(of('abc')!.toMap(), {
      'v': 1, 'server': 'abc', 'comic': 'c', 'page': 23, 'pages': 24, 'title': 'Saga #12', //
    });
  });
}
