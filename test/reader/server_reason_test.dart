import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/comic_info.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

const _why = 'This file is damaged. Copy it to the folder again.';

/// LCS says why a comic won't open, and the reader passes it on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  setUp(() => isStore = newLook = true);
  tearDown(() => isStore = newLook = isMac = false);
  useComicServer(
    () => FakeComicServer()
      ..comics['empty'] = []
      ..settings = {'page_fit': 'fitHeight'}
      ..infoError = {'error': _why, 'code': 'some_new_code'},
    (s) => server = s,
    () => server,
  );

  Future<void> open(WidgetTester t, String id) async {
    await pumpReader(t, server: server, tempDir: env, comicId: id);
    await settleImages(t);
  }

  for (final (id, what) in [
    ('broken', "a comic it can't open"),
    ('empty', 'a comic with no pages')
  ]) {
    testWidgets("$what: the server's own words, then Try again opens it",
        (t) async {
      await open(t, id);
      expect(find.text(_why), findsOneWidget);
      expect(find.text('No pages here'), findsNothing);

      server.comics[id] = List.filled(3, portraitPage);
      await t.tap(find.text('Try again'));
      await settleImages(t);
      expect(find.text(_why), findsNothing);
      expect(t.state<ReaderScreenState>(find.byType(ReaderScreen)), isNotNull);
      await settleUntil(t, () => pageReady(t));
      await disposeReader(t);
    });
  }

  testWidgets("an older server's error, with no code, isn't shown", (t) async {
    server.infoError = {'error': 'zip: not a valid zip file'};
    await open(t, 'broken');
    expect(find.textContaining('zip:'), findsNothing);
    expect(find.textContaining("check that it's connected"), findsOneWidget);
    await disposeReader(t);
  });

  testWidgets('the Mac app says what it said before', (t) async {
    isMac = true;
    await open(t, 'broken');
    expect(find.text(_why), findsNothing);
    expect(find.textContaining("check that it's connected"), findsOneWidget);
    await disposeReader(t);
  });

  test('only a sentence with a code counts', () {
    expect(ComicInfo.problemIn({'error': ' $_why ', 'code': 'x'}), _why);
    for (final json in [
      null,
      'text',
      {'error': _why},
      {'error': _why, 'code': 7},
      {'error': ' ', 'code': 'x'},
      {'code': 'x'},
    ]) {
      expect(ComicInfo.problemIn(json), isNull, reason: '$json');
    }
    expect(comicProblem(ApiException(502, '<html>Bad gateway</html>')), isNull);
    expect(comicProblem(const SocketException('gone')), isNull);
  });
}
