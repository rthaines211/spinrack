// Next issue keeps the place of an issue begun before.
import 'dart:async';
import 'dart:io';

import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/reader_provider.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_comic_server.dart';
import 'harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;
  late StreamController<Map<String, dynamic>> commands;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..settings = {'page_fit': 'fitHeight'}
      ..comics['c1'] = List.filled(6, portraitPage)
      ..comics['c2'] = List.filled(6, portraitPage),
    (s) => server = s,
    () => server,
  );
  setUp(() => commands = StreamController<Map<String, dynamic>>.broadcast());
  tearDown(() => commands.close());

  // As old as the opening: what the mirror has by then is what counts.
  const issues = [
    SeriesIssue(id: 'c1', name: 'c1.cbz', coverUrl: '', status: 'unread'),
    SeriesIssue(id: 'c2', name: 'c2.cbz', coverUrl: '', status: 'unread'),
  ];

  /// Reads c1, with c2 left at [saved], and goes on to c2. The page c2 shows.
  Future<(ReaderHarness, int)> goOn(WidgetTester t,
      {int? saved, bool private = false, int? privatePlace}) async {
    final h = await pumpReader(t,
        server: server,
        tempDir: env,
        private: private,
        seriesIssues: issues,
        currentIssueIndex: 0,
        remoteCommands: () => commands.stream);
    await settlePage(t);
    if (saved != null) {
      await t.runAsync(() => h.mirrorDb.saveProgressLocal(
          comicId: 'c2', currentPage: saved, totalPages: 6));
    }
    final container = h.containerOf(t);
    if (privatePlace != null) {
      container
          .read(privateReadingProvider.notifier)
          .savePlace('c2', privatePlace, 6);
      await t.pump();
    }
    commands.add({'type': 'nextIssue'});
    final next = find.byWidgetPredicate(
        (w) => w is ReaderScreen && w.comicId == 'c2');
    await settleUntil(t, () => next.evaluate().isNotEmpty);
    await settleImages(t, rounds: 20);
    await settlePage(t);
    final page = container
        .read(readerProvider((
          comicId: 'c2',
          comicPath: 'c2.cbz',
          seriesIssues: issues,
          currentIssueIndex: 1,
        )))
        .value!
        .currentPage;
    return (h, page);
  }

  Future<int?> savedPage(WidgetTester t, ReaderHarness h) async =>
      (await t.runAsync(() => h.mirrorDb.progressForComic('c2')))?.currentPage;

  testWidgets('a half-read next issue opens where it was left', (t) async {
    final (h, page) = await goOn(t, saved: 3);
    expect(page, 3);
    await disposeReader(t);
    expect(await savedPage(t, h), 3);
  });

  testWidgets('one never opened starts at the first page', (t) async {
    final (_, page) = await goOn(t);
    expect(page, 0);
    await disposeReader(t);
  });

  testWidgets('a finished one starts at the first page', (t) async {
    final (_, page) = await goOn(t, saved: 6);
    expect(page, 0);
    await disposeReader(t);
  });

  testWidgets('privately, it opens there too and the place stays as it was',
      (t) async {
    final (h, page) = await goOn(t, saved: 3, private: true);
    expect(page, 3);
    await disposeReader(t);
    expect(await savedPage(t, h), 3);
    expect(server.requests.where((r) => '$r'.contains('PUT /reading/c2')),
        isEmpty);
  });

  testWidgets('the place kept from private reading wins', (t) async {
    final (h, page) = await goOn(t, saved: 3, privatePlace: 2);
    expect(page, 2);
    await disposeReader(t);
    expect(await savedPage(t, h), 3);
  });
}
