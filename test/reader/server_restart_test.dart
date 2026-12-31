import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/widgets/scroll_reader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens/mac_first_run_fakes.dart';
import 'fake_comic_server.dart';
import 'harness.dart';

/// LCS restarts its server for a new password or key, or when a drive comes and
/// goes. The login goes away while it is down, which used to open the comic
/// again at page 1.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async => env = await initReaderTestEnv());
  useComicServer(
    () => FakeComicServer()
      ..comics['c1'] = List.filled(30, portraitPage)
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  int port() => Uri.parse(server.url).port;

  Future<(ReaderHarness, FakeMacServer)> open(WidgetTester tester,
      {String state = 'running', int page = 3,
      Map<String, Object> prefs = const {}}) async {
    final mac = FakeMacServer(macStatus(state: state, port: port()));
    final h = await pumpReader(tester,
        server: server,
        tempDir: env,
        initialPage: page,
        sourceClient: true,
        extraPrefs: prefs,
        extraOverrides: [macServerClientProvider.overrideWithValue(mac)]);
    h.containerOf(tester).listen(macServerProvider, (_, _) {});
    await settleImages(tester);
    return (h, mac);
  }

  // The two-page layout draws a page as a plain Image.
  Finder shown(int page) => find.byWidgetPredicate((w) =>
      (w is CachedNetworkImage && w.imageUrl.endsWith('/pages/$page')) ||
      (w is Image && imageUrlOf(w.image)?.endsWith('/pages/$page') == true));

  for (final layout in ['single', 'double', 'scroll']) {
  testWidgets('a restart keeps the page and the saved place ($layout)',
      (tester) async {
    // Pages asked for ahead of time fail too, and say so.
    final report = FlutterError.onError;
    FlutterError.onError = (d) =>
        d.library == 'image resource service' ? null : report!(d);
    addTearDown(() => FlutterError.onError = report);
    if (layout == 'scroll') server.settings = {'reading_mode': 'scroll'};
    final (h, mac) = await open(tester,
        prefs: {'reader_page_layout': layout == 'double' ? 'double' : 'single'});
    void turnTo(int page) => layout == 'scroll'
        ? tester
            .state<ScrollReaderState>(find.byType(ScrollReader))
            .jumpToPage(page)
        : tester
            .widget<PageView>(find.byType(PageView))
            .controller!
            .jumpToPage(layout == 'double' ? (page + 1) ~/ 2 : page);
    turnTo(5);
    await settleImages(tester);
    await tester.pump(const Duration(seconds: 3)); // the save waits a moment
    await settleImages(tester);
    final client = h.containerOf(tester).read(apiClientProvider);

    await tester.runAsync(server.stop);
    mac.push(macStatus(state: 'starting', port: port()));
    await settleImages(tester);
    expect(h.stateOf(tester).currentPage, 5);
    // A page turned while it is down is kept too.
    turnTo(19);
    await settleImages(tester);
    await tester.pump(const Duration(seconds: 3)); // the save waits a moment
    await settleImages(tester);
    expect(find.byIcon(Icons.broken_image), findsWidgets);
    await tester.runAsync(server.startAgain);
    mac.push(macStatus(state: 'running', port: port(), password: 'new'));
    await settleImages(tester);

    expect(h.containerOf(tester).read(apiClientProvider), isNot(same(client)));
    expect(h.stateOf(tester).currentPage, 19);
    expect(tester.getRect(shown(19).first).overlaps(const Rect.fromLTWH(1, 1, 798, 598)),
        isTrue);
    expect(find.byIcon(Icons.broken_image), findsNothing);
    if (layout == 'single') expect(pageReady(tester), isTrue);
    final row = await tester.runAsync(() => h.mirrorDb.progressForComic('c1'));
    expect(row!.currentPage, 19);

    // And the next save goes out with the new login.
    server.requests.clear();
    turnTo(21);
    await settleImages(tester);
    await tester.pump(const Duration(seconds: 3)); // the save waits a moment
    await settleImages(tester);
    await disposeReader(tester);
    final saves = server.requestsWhere(
        (r) => r.method == 'PUT' && r.path == '/reading/c1');
    expect(saves.map((r) => r.jsonBody!['current_page']).toSet(), {21});
    FlutterError.onError = report;
  });
  }

  testWidgets('a comic that found no server opens once it is up',
      (tester) async {
    late ReaderHarness h;
    late FakeMacServer mac;
    final pages = server.comics.remove('c1')!;
    (h, mac) = await open(tester, state: 'starting', page: 0);
    expect(h.stateOf(tester).info?.pageCount ?? 0, 0);
    server.comics['c1'] = pages;
    mac.push(macStatus(state: 'running', port: port()));
    await settleImages(tester);
    expect(h.stateOf(tester).info?.pageCount, 30);
    await disposeReader(tester);
  });
}
