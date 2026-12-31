import 'dart:io';

import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/widgets/filmstrip_scrubber.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'fake_comic_server.dart';
import 'harness.dart';

/// Scroll mode on a comic that is on the device, with page cleanup off (as
/// tests have it): its pages load from files, a moment after they are laid out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(FakeComicServer.new, (s) => server = s, () => server);

  Future<ReaderHarness> open(WidgetTester tester, {int page = 0, String mode = 'scroll'}) async {
    final id = (await tester.runAsync(() async {
      final cbz = File(p.join(env.path, 'Pepper&Carrot 001.cbz'));
      await cbz.writeAsBytes(
          await File('assets/sample/pepper_carrot_001.cbz').readAsBytes());
      final id = (await importCbz(
              cbzPath: cbz.path, docsDir: env.path, sourceId: 'loc'))
          .comicId;
      // Longer than what is loaded around the page on screen.
      final pages = p.join(env.path, 'downloads', 'loc', id, 'pages');
      final first = Directory(pages).listSync().whereType<File>().first;
      for (var n = 6; n <= 20; n++) {
        await first.copy(p.join(pages,
            '${n.toString().padLeft(3, '0')}${p.extension(first.path)}'));
      }
      return id;
    }))!;
    server.comics[id] = List.filled(20, portraitPage);
    server.settings = {'reading_mode': mode, 'page_fit': 'fitHeight'};
    return pumpReader(tester,
        server: server,
        tempDir: env,
        comicId: id,
        initialPage: page,
        seriesIssues: [
          SeriesIssue(id: id, name: 'one', coverUrl: '', status: 'reading'),
          const SeriesIssue(id: 'c2', name: 'two', coverUrl: '', status: 'unread'),
        ],
        currentIssueIndex: 0,
        extraOverrides: [
          activeSourceProvider.overrideWithValue(
              const ServerSource.local(id: 'loc', isDefault: true)),
        ]);
  }

  /// The furthest page saved: 20 is "finished".
  Future<int?> saved(WidgetTester tester, ReaderHarness h) async =>
      (await tester.runAsync(
              () => h.mirrorDb.progressForComic(h.readerKey.comicId)))
          ?.currentPage;

  tearDown(() {
    final d = Directory(p.join(env.path, 'downloads'));
    if (d.existsSync()) d.deleteSync(recursive: true);
  });

  testWidgets('opening it part way does not finish it', (tester) async {
    final h = await open(tester, page: 9);
    await settleImages(tester);
    await tester.pump(const Duration(seconds: 3));
    await settleImages(tester, rounds: 3);
    final at = h.stateOf(tester).currentPage, kept = await saved(tester, h);
    await disposeReader(tester);
    expect(at, 9);
    expect(kept, isNot(20));
  });

  testWidgets('jumping ahead in it does not finish it', (tester) async {
    final h = await open(tester);
    await settleImages(tester);
    final reader =
        tester.state<ReaderScreenState>(find.byType(ReaderScreen));
    reader.showChrome();
    await tester.pump(const Duration(milliseconds: 400));
    tester
        .widget<FilmstripScrubber>(find.byType(FilmstripScrubber))
        .onPageSelected(12);
    await settleImages(tester);
    await tester.pump(const Duration(seconds: 3));
    await settleImages(tester, rounds: 3);
    final at = h.stateOf(tester).currentPage, kept = await saved(tester, h);
    await disposeReader(tester);
    expect(at, 12);
    expect(kept, isNot(20));
  });

  testWidgets('pages ahead are read from the device, not asked for again',
      (tester) async {
    await open(tester, mode: 'page');
    await settlePage(tester);
    await tester.fling(find.byType(ReaderScreen), const Offset(-500, 0), 2000);
    await settleImages(tester);
    final asked =
        server.requestsWhere((r) => RegExp(r'/pages/\d+$').hasMatch(r.path));
    await disposeReader(tester);
    expect(asked, isEmpty);
  });
}
