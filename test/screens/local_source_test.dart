import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/creator_profile.dart';
import 'package:comic_reader_app/models/download_item.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/local_import_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/comic_files.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/local_client.dart';
import 'package:comic_reader_app/services/local_import.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/connectivity_overlay.dart';
import 'package:comic_reader_app/widgets/download_button.dart';
import 'package:comic_reader_app/widgets/import_sheet.dart';
import 'package:comic_reader_app/widgets/issue_list_view.dart';
import 'package:comic_reader_app/widgets/local_import_button.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:comic_reader_app/widgets/series_detail_header.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;
import '../reader/harness.dart' show initReaderTestEnv;
import '../services/local_import_test.dart'
    show FakePdfPages, writePdf, writeZip;

/// A real 1×1 PNG, so cover tiles decode it.
final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

const local = ServerSource.local(id: 'loc', isDefault: true);

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

late Directory tmp;

/// Files with [paths] picked, as if already on the device, or [pickNext]'s
/// answer. A path in [clouds] fails to arrive, with that problem, as many
/// times as it is listed.
class FakeComicFiles implements ComicFiles {
  FakeComicFiles(List<String> paths) {
    pickNext = () async => pickOf(paths);
  }

  late Future<ComicPick?> Function() pickNext;
  final clouds = <String, List<FetchProblem>>{};
  final fetched = <String>[];
  bool? pickedFolder;
  int closed = 0;

  /// When set, a fetch waits for it, or for [stop].
  Completer<void>? gate;

  /// [paths] picked one by one, or found under [root].
  static ComicPick pickOf(List<String> paths,
          {String? root, List<String> unread = const []}) =>
      (
        comics: [
          for (final (i, path) in paths.indexed)
            (
              index: i,
              name: p.basename(path),
              folder: root == null
                  ? ''
                  : p.dirname(p.relative(path, from: p.dirname(root))),
              size: File(path).existsSync() ? File(path).lengthSync() : null,
            ),
        ],
        unread: unread,
      );

  @override
  Future<ComicPick?> pick({bool folder = false}) {
    pickedFolder = folder;
    return pickNext();
  }

  @override
  Future<String> fetch(PickedComic comic, {required String name}) async {
    await gate?.future;
    fetched.add(name);
    final problems = clouds[comic.name];
    if (problems != null && problems.isNotEmpty) {
      throw ComicFetchException(problems.removeAt(0));
    }
    // Under a folder of its own, as the app's temp directory is.
    final to = p.join(tmp.path, 'fetched', name);
    Directory(p.dirname(to)).createSync();
    final from = Directory(tmp.path)
        .listSync(recursive: true)
        .whereType<File>()
        .firstWhere((f) =>
            p.basename(f.path) == comic.name &&
            (comic.folder.isEmpty ||
                p.dirname(f.path).endsWith(comic.folder)));
    from.copySync(to);
    return to;
  }

  @override
  Future<void> stop() async => gate?.completeError(
      const ComicFetchException(FetchProblem.stopped));

  @override
  Future<void> close() async => closed++;
}

Future<ProviderContainer> container(
    {ComicFiles? files,
    List<String> picked = const [],
    bool realConnectivity = false,
    ServerSource start = local}) async {
  SharedPreferences.setMockInitialValues({
    'server_sources': jsonEncode([start.toJson()]),
    'active_source_id': start.id,
  });
  FlutterSecureStorage.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final manager = DownloadManager(baseDir: tmp.path);
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(prefs),
    proStoreProvider.overrideWithValue(FakeProStore()),
    if (!realConnectivity) connectivityProvider.overrideWith(_Online.new),
    docsDirProvider.overrideWith((_) async => tmp.path),
    mirrorDbProvider.overrideWith((ref) {
      final db = MirrorDatabase(NativeDatabase.memory());
      ref.onDispose(db.close);
      return db;
    }),
    downloadManagerProvider.overrideWithValue(manager),
    comicFilesProvider.overrideWithValue(files ?? FakeComicFiles(picked)),
    pdfPagesProvider.overrideWithValue(const FakePdfPages(3)),
  ]);
  addTearDown(c.dispose);
  addTearDown(manager.dispose);
  return c;
}

/// Real file and isolate work only moves on the real event loop.
/// Lets real file work and the frames after it happen: 20 rounds, and more
/// (up to 20 s) while [until] isn't true yet. Pass it after a tap that starts
/// an import or a delete, which take longer than 20 rounds on a busy machine.
Future<void> settle(WidgetTester t, {bool Function()? until}) async {
  for (var i = 0; i < 20 || (until != null && i < 800 && !until()); i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 25)));
    await t.pump();
  }
}

bool Function() shows(Finder f) => () => f.evaluate().isNotEmpty;

/// Taps [what] in the import sheet, once it has slid in.
Future<void> choose(WidgetTester t, String what,
    {bool Function()? until}) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  await t.tap(find.text(what));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
  await settle(t, until: until);
}

void main() {
  // Where the image cache keeps its files. Without it a cover that starts to
  // load fails the test it's in, when no earlier one has opened the cache.
  late Directory imageCache;
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    imageCache = Directory.systemTemp.createTempSync('local_source_cache');
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => imageCache.path,
    );
  });
  tearDownAll(() => imageCache.deleteSync(recursive: true));
  setUp(() async {
    await AppLogger.init(logDirFactory: () async => null);
    tmp = Directory.systemTemp.createTempSync('local_source');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('the local source is always online and is not a Gutter server', () async {
    final c = await container();
    await c.read(docsDirProvider.future);
    expect(c.read(apiClientProvider), isA<LocalClient>());
    expect(c.read(isLocalSourceProvider), true);
    expect(c.read(isCustomSourceProvider), false);
    expect(c.read(gutterFeaturesProvider), false);
  });

  test('pickAndImport: the series is in the mirror and in Downloads at once',
      () async {
    final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png, '2.png': png});
    final bad = p.join(tmp.path, 'Bad.cbz');
    File(bad).writeAsStringSync('not a zip');
    final c = await container(picked: [good, bad, good]);
    await c.read(docsDirProvider.future);
    final seen = <({int done, int total})?>[];
    c.listen(localImportProvider, (_, next) => seen.add(next));

    final outcomes = (await c.read(localImportProvider.notifier).pickAndImport())!.outcomes;

    expect(outcomes, [
      (fileName: 'Saga 001.cbz', problem: null),
      (fileName: 'Bad.cbz', problem: 'Not a CBZ, CBR, PDF or ePUB file.'),
      (fileName: 'Saga 001.cbz', problem: 'Already imported.'),
    ]);
    expect(seen.first, (done: 0, total: 3));
    expect(seen.last, isNull);
    final series = await c.read(mirrorDbProvider).watchLibrary().first;
    expect(series.map((s) => s.series.name), ['Saga']);
    final done = c.read(downloadManagerProvider)!.currentState.completed;
    expect(done.map((i) => i.seriesName), ['Saga']);
    expect(done.single.sourceId, 'loc');
  });

  test('pickAndImport: a PDF counts its pages, then a CBZ follows it',
      () async {
    final c = await container(picked: [
      writePdf(tmp, 'Bone 001.pdf'),
      writeZip(tmp, 'Saga 001.cbz', {'1.png': png}),
    ]);
    await c.read(docsDirProvider.future);
    final pages = <({int page, int pages})?>[];
    c.listen(pdfImportProvider, (_, next) => pages.add(next));

    final outcomes = (await c.read(localImportProvider.notifier).pickAndImport())!.outcomes;

    expect(outcomes.map((o) => o.problem), [null, null]);
    expect(pages, [
      (page: 1, pages: 3),
      (page: 2, pages: 3),
      (page: 3, pages: 3),
      null,
    ]);
    expect(Directory(p.join(tmp.path, 'fetched')).listSync(), isEmpty,
        reason: 'the fetched copies are deleted');
    final series = await c.read(mirrorDbProvider).watchLibrary().first;
    expect(series.map((s) => s.series.name).toSet(), {'Bone', 'Saga'});
  });

  test('pickAndImport(intoLocal): opens the Library, and a cancel does nothing',
      () async {
    final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png});
    final files = FakeComicFiles([good]);
    final pick = files.pickNext;
    files.pickNext = () async => null;
    final c = await container(files: files);
    await c.read(docsDirProvider.future);
    c.read(navigationProvider.notifier).go(NavDestination.downloads);
    final import = c.read(localImportProvider.notifier);

    expect(await import.pickAndImport(intoLocal: true), isNull);
    expect(c.read(navigationProvider), NavDestination.downloads);

    files.pickNext = pick;
    expect((await import.pickAndImport(intoLocal: true))!.outcomes.single.problem, isNull);
    expect(c.read(navigationProvider), NavDestination.library);
    expect(c.read(activeSourceProvider).id, 'loc');
    // The readers look pages up by the download names (001, 002…).
    final comicId = c.read(downloadManagerProvider)!.currentState.completed.single.comicId;
    expect(File(p.join(tmp.path, 'downloads', 'loc', comicId, 'pages', '001.png')).existsSync(), true);
  });

  test('importSample: Pepper&Carrot #1 in the local source, once', () async {
    final c = await container();
    await c.read(docsDirProvider.future);
    final import = c.read(localImportProvider.notifier);

    await import.importSample();
    await import.importSample();

    expect(c.read(navigationProvider), NavDestination.library);
    final done = c.read(downloadManagerProvider)!.currentState.completed;
    expect(done.map((i) => (i.seriesName, i.sourceId)), [('Pepper&Carrot', 'loc')]);
    final meta = jsonDecode(File(p.join(tmp.path, 'downloads', 'loc',
            done.single.comicId, 'metadata.json'))
        .readAsStringSync());
    expect(meta['number'], '1');
    final series = await c.read(mirrorDbProvider).watchLibrary().first;
    expect(series.map((s) => s.series.name), ['Pepper&Carrot']);
  });

  test('the sample is sharp from cover to last page, and keeps its credit', () {
    final zip = ZipDecoder()
        .decodeBytes(File(sampleComicAsset).readAsBytesSync());
    final pages = [
      for (final f in zip.files)
        if (f.name.endsWith('.jpg')) f,
    ];
    expect(pages.map((f) => f.name),
        ['000.jpg', '001.jpg', '002.jpg', '003.jpg']);
    for (final f in pages) {
      final page = img.decodeJpg(f.content)!;
      expect(page.width, greaterThanOrEqualTo(1200), reason: f.name);
      // No strip: every page is as tall as a page.
      expect(page.height, greaterThan(page.width), reason: f.name);
    }
    final info = utf8.decode(
        zip.files.singleWhere((f) => f.name == 'ComicInfo.xml').content);
    expect(info, contains('<PageCount>4</PageCount>'));
    expect(info, contains('by David Revoy, www.peppercarrot.com'));
    expect(info, contains('https://creativecommons.org/licenses/by/4.0/'));
  });

  test('every import problem has its own message', () {
    expect({for (final e in LocalImportError.values) importProblem(e)}.length,
        LocalImportError.values.length);
  });

  group('Library', () {
    Future<ProviderContainer> pumpLibrary(WidgetTester t,
        {List<String> picked = const [], Size size = const Size(1024, 1366)}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = await container(picked: picked);
      // The launch sync, so the library is "empty", not "loading".
      await t.runAsync(() async {
        await c.read(docsDirProvider.future);
        await c.read(syncEngineProvider)!.sync(force: true);
      });
      await t.pumpWidget(UncontrolledProviderScope(
          container: c, child: const MaterialApp(home: LibraryScreen())));
      await settle(t, until: shows(find.textContaining('Import CBZ,')));
      return c;
    }

    for (final size in const [Size(1024, 1366), Size(600, 900)]) {
      testWidgets('empty local library offers Import comics at $size', (t) async {
        await pumpLibrary(t, size: size);
        expect(t.takeException(), isNull);
        expect(find.textContaining('Import CBZ, CBR, PDF or ePUB files'), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Import comics'), findsOneWidget);
        // And the header button.
        expect(find.byTooltip('Import comics'), findsOneWidget);
        expect(find.textContaining('Offline'), findsNothing);
      });
    }

    testWidgets('no import controls on Android', (t) async {
      isAndroid = true;
      addTearDown(() => isAndroid = false);
      await pumpLibrary(t);
      expect(find.byType(LocalImportButton), findsNothing);
      expect(find.textContaining('Import CBZ, CBR, PDF or ePUB files'), findsOneWidget);
    });

    testWidgets('import: the series appears, and each bad file is named',
        (t) async {
      final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png});
      final empty = writeZip(tmp, 'Notes.cbz', {'readme.txt': [1]});
      final c = await pumpLibrary(t, picked: [good, empty]);

      await t.tap(find.widgetWithText(FilledButton, 'Import comics'));
      await choose(t, 'Choose comics',
          until: shows(find.text('Imported 1 of 2')));

      expect(find.text('Imported 1 of 2'), findsOneWidget);
      expect(find.text('Notes.cbz: No pages found in it.'), findsOneWidget);
      await t.tap(find.text('OK'));
      await settle(t, until: shows(find.text('Saga')));
      expect(find.text('Saga'), findsOneWidget);
      expect(find.textContaining('Import CBZ, CBR, PDF or ePUB files'), findsNothing);
      // Free: the Pro sheet never opened.
      expect(find.byType(ProSheet), findsNothing);
      expect(c.read(downloadManagerProvider)!.currentState.completed.length, 1);
    });

    testWidgets('one bad CBR in a batch does not stop the others', (t) async {
      String fixture(String name, String as) => File('test/fixtures/rar/$name')
          .copySync(p.join(tmp.path, as))
          .path;
      final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png});
      final locked = fixture('encrypted.rar', 'Locked 001.cbr');
      final cbr = fixture('synthetic_comic.cbr', 'Saga 002.cbr');
      final c = await pumpLibrary(t, picked: [good, locked, cbr]);

      await t.tap(find.widgetWithText(FilledButton, 'Import comics'));
      await choose(t, 'Choose comics');
      await settle(t); // three isolates

      expect(find.text('Imported 2 of 3'), findsOneWidget);
      expect(
          find.text('Locked 001.cbr: '
              'Password-protected. Remove the password and try again.'),
          findsOneWidget);
      expect(c.read(downloadManagerProvider)!.currentState.completed.length, 2);
    });

    testWidgets('a clean import says so in a snackbar', (t) async {
      final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png});
      await pumpLibrary(t, picked: [good]);
      await t.tap(find.byTooltip('Import comics'));
      await choose(t, 'Choose comics',
          until: shows(find.text('Imported 1 comic')));
      expect(find.text('Imported 1 comic'), findsOneWidget);
    });

  });

  testWidgets('from onboarding, a bad file is still reported after the home '
      'swaps to the shell', (t) async {
    final empty = writeZip(tmp, 'Notes.cbz', {'readme.txt': [1]});
    final c = await container(
        picked: [empty],
        start: const ServerSource(
            id: 'blank',
            name: 'My Server',
            type: SourceType.custom,
            baseUrl: '',
            authType: AuthType.none,
            isDefault: true));
    // As app.dart: onboarding until the active source has an address.
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            home: Consumer(
                builder: (_, ref, _) =>
                    ref.watch(activeSourceProvider).baseUrl.isEmpty
                        ? const Scaffold(
                            body: LocalImportButton(intoLocal: true))
                        : const Scaffold(body: Text('shell'))))));
    await t.tap(find.text('Import comics from Files'));
    await choose(t, 'Choose comics',
        until: shows(find.text('Notes.cbz: No pages found in it.')));
    expect(find.text('shell'), findsOneWidget);
    expect(find.text('Notes.cbz: No pages found in it.'), findsOneWidget);
  });

  group('one comic opens', () {
    // The reader's plugins, answered as in the reader suite.
    setUp(() async {
      final dir = await initReaderTestEnv();
      addTearDown(() => dir.deleteSync(recursive: true));
    });

    /// As app.dart: [button] until the active source has an address.
    Future<ProviderContainer> first(WidgetTester t, Widget button,
        {List<String> picked = const []}) async {
      final c = await container(
          picked: picked,
          start: const ServerSource(
              id: 'blank',
              name: 'My Server',
              type: SourceType.custom,
              baseUrl: '',
              authType: AuthType.none,
              isDefault: true));
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
              home: Consumer(
                  builder: (_, ref, _) => Scaffold(
                      body: ref.watch(activeSourceProvider).baseUrl.isEmpty
                          ? button
                          : const Text('shell'))))));
      return c;
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await settle(t);
      await t.pump(const Duration(seconds: 31));
    }

    testWidgets('the sample, with the Library behind it', (t) async {
      final c = await first(t, const SampleComicButton());
      await t.tap(find.text('Try a sample comic'));
      await settle(t, until: shows(find.byType(ReaderScreen)));
      final reader = t.widget<ReaderScreen>(find.byType(ReaderScreen));
      expect((reader.seriesName, reader.initialPage), ('Pepper&Carrot', 0));
      expect(c.read(navigationProvider), NavDestination.library);
      await close(t);
    });

    testWidgets('a single import, instead of a snackbar', (t) async {
      await first(t, const LocalImportButton(intoLocal: true),
          picked: [writeZip(tmp, 'Saga 001.cbz', {'1.png': png})]);
      await t.tap(find.text('Import comics from Files'));
      await choose(t, 'Choose comics', until: shows(find.byType(ReaderScreen)));
      expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).seriesName,
          'Saga');
      expect(find.text('Imported 1 comic'), findsNothing);
      await close(t);
    });

    testWidgets('not two', (t) async {
      await first(t, const LocalImportButton(intoLocal: true), picked: [
        writeZip(tmp, 'Saga 001.cbz', {'1.png': png}),
        writeZip(tmp, 'Saga 002.cbz', {'1.png': png}),
      ]);
      await t.tap(find.text('Import comics from Files'));
      await choose(t, 'Choose comics',
          until: shows(find.text('Imported 2 comics')));
      expect(find.text('Imported 2 comics'), findsOneWidget);
      expect(find.byType(ReaderScreen), findsNothing);
      await close(t);
    });

    testWidgets('not in a locked series', (t) async {
      final c = await first(t, const LocalImportButton(intoLocal: true),
          picked: [writeZip(tmp, 'Saga 001.cbz', {'1.png': png})]);
      await c.read(sharedPrefsProvider).setString('series_locks_blank',
          jsonEncode({'ids': [localId('s', 'Saga')]}));
      await t.tap(find.text('Import comics from Files'));
      await choose(t, 'Choose comics',
          until: shows(find.text('Imported 1 comic')));
      expect(find.byType(ReaderScreen), findsNothing);
      await close(t);
    });
  });

  testWidgets('look D: importing from a server\'s Library says where it goes '
      'and offers the way back', (t) async {
    newLook = true;
    addTearDown(() => newLook = false);
    final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png});
    final c = await container(
        picked: [good],
        start: const ServerSource(
            id: 'home',
            name: 'comics.home',
            type: SourceType.komga,
            baseUrl: 'http://127.0.0.1:1',
            authType: AuthType.none,
            isDefault: true));
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
            home: Scaffold(
                body: LocalImportButton(compact: true, intoLocal: true)))));
    await t.tap(find.byTooltip('Import comics'));
    await settle(t, until: shows(find.text('Choose comics')));
    expect(find.textContaining('apart from your server'), findsOneWidget);
    await t.tap(find.text('Choose comics'));
    await settle(t, until: shows(find.text('Imported 1 comic')));
    expect(c.read(activeSourceProvider).type, SourceType.local);
    // It slides in.
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Back to server'));
    await t.pump();
    expect(c.read(activeSourceProvider).id, 'home');
  });

  group('file picker channel', () {
    const channel = MethodChannel('app.comic_reader/files');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    testWidgets('pick, fetch, stop and close reach the platform', (t) async {
      final calls = <(String, Object?)>[];
      Object? answer = {
        'files': [
          {'name': '1.cbz', 'folder': 'Comics/Saga', 'size': 5},
          {'name': 'Bone.pdf', 'folder': 'Comics'},
        ],
        'unread': ['Comics/Locked'],
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return answer;
      });
      const files = ComicFiles();
      final pick = await files.pick(folder: true);
      expect(pick!.comics, [
        (index: 0, name: '1.cbz', folder: 'Comics/Saga', size: 5),
        (index: 1, name: 'Bone.pdf', folder: 'Comics', size: null),
      ]);
      expect(pick.unread, ['Comics/Locked']);
      answer = '/tmp/Bone.pdf';
      expect(await files.fetch(pick.comics[1], name: 'Bone.pdf'), '/tmp/Bone.pdf');
      answer = null;
      expect(await files.pick(), isNull, reason: 'cancelled');
      await files.stop();
      await files.close();
      expect([for (final (m, a) in calls) (m, '$a')], [
        ('pickComics', '${{'folder': true, 'extensions': comicFileExtensions}}'),
        ('fetchComic', '${{'index': 1, 'name': 'Bone.pdf'}}'),
        ('pickComics', '${{'folder': false, 'extensions': comicFileExtensions}}'),
        ('stopComics', 'null'),
        ('closeComics', 'null'),
      ]);
    });

    testWidgets('every failure ComicFiles.swift names is understood', (t) async {
      final swift = File('ios/Runner/ComicFiles.swift').readAsStringSync();
      final body = RegExp(r'enum Failure[^{]*\{([^}]*)\}').firstMatch(swift)![1]!;
      final names = RegExp(r'case (\w+)').allMatches(body).map((m) => m[1]!);
      expect(names.toSet(), {for (final f in FetchProblem.values) f.name});
      for (final name in names) {
        messenger.setMockMethodCallHandler(
            channel, (_) async => throw PlatformException(code: name));
        await expectLater(
            const ComicFiles().pick(),
            throwsA(isA<ComicFetchException>()
                .having((e) => e.problem.name, 'problem', name)));
      }
      messenger.setMockMethodCallHandler(
          channel, (_) async => throw PlatformException(code: 'busy'));
      await expectLater(
          const ComicFiles().pick(), throwsA(isA<PlatformException>()));
    });

    testWidgets('no picker on this platform: a message, not a crash', (t) async {
      // No handler, as on Android.
      final files = FakeComicFiles(const [])
        ..pickNext = () => throw MissingPluginException('pickComics');
      final c = await container(files: files);
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: Scaffold(body: LocalImportButton()))));
      await t.tap(find.text('Import comics'));
      await choose(t, 'Choose comics');
      expect(find.text('Could not open the file picker.'), findsOneWidget);
    });
  });

  test('the fetched copies are deleted, imported or not; the originals stay',
      () async {
    final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png});
    final bad = p.join(tmp.path, 'Bad.cbz');
    File(bad).writeAsStringSync('not a zip');
    final c = await container(picked: [good, bad]);
    await c.read(docsDirProvider.future);
    final outcomes = (await c.read(localImportProvider.notifier).pickAndImport())!.outcomes;
    expect(outcomes.map((o) => o.problem), [null, 'Not a CBZ, CBR, PDF or ePUB file.']);
    expect(Directory(p.join(tmp.path, 'fetched')).listSync(), isEmpty);
    expect(File(good).existsSync(), true);
    expect(File(bad).existsSync(), true);
    // The comic itself is in the library.
    expect(c.read(downloadManagerProvider)!.currentState.completed.length, 1);
  });

  test('a failed import holds the rating ask that day, a second copy does not',
      () async {
    isStore = true;
    addTearDown(() => isStore = false);
    final good = writeZip(tmp, 'Saga 001.cbz', {'1.png': png});
    final c = await container(picked: [good]);
    final prefs = c.read(sharedPrefsProvider);
    await c.read(docsDirProvider.future);
    final import = c.read(localImportProvider.notifier);
    await import.pickAndImport();
    expect((await import.pickAndImport())!.imported, 0);
    expect(prefs.getString('review_trouble_day'), isNull);

    final bad = p.join(tmp.path, 'Bad.cbz');
    File(bad).writeAsStringSync('not a zip');
    final c2 = await container(picked: [bad]);
    await c2.read(docsDirProvider.future);
    await c2.read(localImportProvider.notifier).pickAndImport();
    expect((await SharedPreferences.getInstance()).getString('review_trouble_day'),
        isNotNull);
  });

  group('from a cloud', () {
    test('one that was cut off is tried again; one that is broken is named',
        () async {
      final files = FakeComicFiles([
        writeZip(tmp, 'Saga 001.cbz', {'1.png': png}),
        writeZip(tmp, 'Saga 002.cbz', {'1.png': png}),
      ]);
      files.clouds['Saga 001.cbz'] = [FetchProblem.network];
      files.clouds['Saga 002.cbz'] = [FetchProblem.read];
      final c = await container(files: files);
      final report = (await c.read(localImportProvider.notifier).pickAndImport())!;
      expect(report.outcomes, [
        (fileName: 'Saga 001.cbz', problem: null),
        (fileName: 'Saga 002.cbz', problem: "Files couldn't open it."),
      ]);
      expect(files.fetched, ['Saga 001.cbz', 'Saga 001.cbz', 'Saga 002.cbz']);
      expect((report.ended, report.notTried), (null, 0));
      expect(files.closed, 1);
    });

    for (final problem in [
      FetchProblem.network,
      FetchProblem.signIn,
      FetchProblem.space
    ]) {
      test('${problem.name} ends it and counts what is left', () async {
        final files = FakeComicFiles([
          for (var i = 1; i <= 4; i++)
            writeZip(tmp, 'Saga 00$i.cbz', {'1.png': png}),
        ]);
        files.clouds['Saga 002.cbz'] = [problem, problem];
        final c = await container(files: files);
        final report =
            (await c.read(localImportProvider.notifier).pickAndImport())!;
        expect((report.imported, report.ended, report.notTried), (1, problem, 3));
        expect(files.fetched, isNot(contains('Saga 003.cbz')));
        expect(c.read(localImportProvider), isNull);
        final series = await c.read(mirrorDbProvider).watchLibrary().first;
        expect(series.map((s) => s.series.name), ['Saga'],
            reason: 'what came is in the Library');
      });
    }

    test('a slow one says it is downloading, and Stop drops it', () async {
      final files = FakeComicFiles([
        writeZip(tmp, 'Saga 001.cbz', {'1.png': png}),
        writeZip(tmp, 'Saga 002.cbz', {'1.png': png}),
      ])
        ..gate = Completer<void>();
      final c = await container(files: files);
      final import = c.read(localImportProvider.notifier);
      expect(import.canStop, false);
      final slow = Completer<void>();
      c.listen(comicFetchingProvider, (_, on) {
        if (on) slow.complete();
      });
      final running = import.pickAndImport();
      await slow.future;
      expect(import.canStop, true);
      expect(await import.pickAndImport(), isNull, reason: 'one at a time');

      await import.stop();
      final report = (await running)!;

      expect((report.imported, report.ended, report.notTried),
          (0, FetchProblem.stopped, 2));
      expect(c.read(comicFetchingProvider), false);
      expect(import.canStop, false);
      expect(files.closed, 1);
      // And the next one starts afresh.
      files.gate = null;
      expect((await import.pickAndImport())!.imported, 2);
    });

    test('a comic that is here already is not fetched', () async {
      final files =
          FakeComicFiles([writeZip(tmp, 'Saga 001.cbz', {'1.png': png})]);
      final c = await container(files: files);
      final import = c.read(localImportProvider.notifier);
      await import.pickAndImport();
      final again = (await import.pickAndImport())!;
      expect(again.outcomes.single.problem, 'Already imported.');
      expect(files.fetched, ['Saga 001.cbz']);
    });
  });

  group('a folder', () {
    FakeComicFiles folderOf(List<String> names, {List<String> unread = const []}) {
      final root = p.join(tmp.path, 'Comics');
      final paths = [
        for (final name in names)
          writeZip(
              Directory(p.join(root, p.dirname(name)))
                ..createSync(recursive: true),
              p.basename(name),
              {'1.png': png})
      ];
      return FakeComicFiles(const [])
        ..pickNext = () async =>
            FakeComicFiles.pickOf(paths, root: root, unread: unread);
    }

    test('asks first, names comics by their folders, and next time gets only '
        'the new ones', () async {
      final files = folderOf(['Saga/001.cbz', 'Saga/002.cbz', 'Bone 001.cbz']);
      final c = await container(files: files);
      final import = c.read(localImportProvider.notifier);
      final asked = <FolderImport>[];
      Future<bool> yes(FolderImport f) async {
        asked.add(f);
        return true;
      }

      final first = (await import.pickAndImport(folder: true, confirm: yes))!;
      expect(files.pickedFolder, true);
      expect(first.outcomes.map((o) => o.fileName),
          ['Saga 001.cbz', 'Saga 002.cbz', 'Bone 001.cbz']);
      expect(first.imported, 3);
      expect(asked.single.comics, 3);
      expect(asked.single.bytes, greaterThan(0));
      final series = await c.read(mirrorDbProvider).watchLibrary().first;
      expect(series.map((s) => s.series.name).toSet(), {'Saga', 'Bone'});

      final more = folderOf(['Saga/001.cbz', 'Saga/002.cbz', 'Saga/003.cbz']);
      files.pickNext = more.pickNext;
      files.fetched.clear();
      final next = (await import.pickAndImport(folder: true, confirm: yes))!;
      expect((next.imported, next.alreadyHere), (1, 2));
      expect(files.fetched, ['Saga 003.cbz']);

      asked.clear();
      final none = (await import.pickAndImport(folder: true, confirm: yes))!;
      expect(none.outcomes, isEmpty);
      expect(none.alreadyHere, 3);
      expect(asked, isEmpty, reason: 'nothing to ask about');
    });

    test('no: nothing is fetched, and the app stays where it was', () async {
      final files = folderOf(['Saga 001.cbz']);
      final c = await container(
          files: files,
          start: const ServerSource(
              id: 'srv',
              name: 'Komga',
              type: SourceType.komga,
              baseUrl: 'https://k.example',
              authType: AuthType.none));
      c.read(navigationProvider.notifier).go(NavDestination.downloads);
      final report = await c.read(localImportProvider.notifier).pickAndImport(
          folder: true, intoLocal: true, confirm: (_) async => false);
      expect(report, isNull);
      expect(files.fetched, isEmpty);
      expect(files.closed, 1);
      expect(c.read(localImportProvider), isNull);
      expect(c.read(activeSourceProvider).id, 'srv');
      expect(c.read(navigationProvider), NavDestination.downloads);
    });

    testWidgets('from the button: count and size, Import, and folders that '
        "didn't open", (t) async {
      final files = folderOf(['Saga/001.cbz'], unread: ['Comics/Locked']);
      final c = await container(files: files);
      await t.runAsync(() => c.read(docsDirProvider.future));
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: Scaffold(body: LocalImportButton()))));
      await t.tap(find.text('Import comics'));
      await choose(t, 'Import a whole folder',
          until: shows(find.text('Import 1 comic?')));
      expect(find.textContaining("Couldn't open the folder: Comics/Locked."),
          findsOneWidget);
      expect(find.text('Looking for comics'), findsOneWidget);
      await choose(t, 'Import', until: shows(find.text('Imported 1 of 1')));
      expect(find.text('Imported 1 of 1'), findsOneWidget);
    });
  });

  group('the words', () {
    Future<BuildContext> page(WidgetTester t) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      return t.element(find.byType(SizedBox));
    }

    testWidgets('a folder that does not fit is not imported', (t) async {
      final context = await page(t);
      final answer = confirmFolderImport(context, (
        comics: 40,
        alreadyHere: 0,
        bytes: 10 << 30,
        freeBytes: 4 << 30,
        unread: const [],
      ));
      await t.pumpAndSettle();
      expect(find.text('No room for 40 comics'), findsOneWidget);
      expect(find.textContaining('about 10.0 GB'), findsOneWidget);
      expect(find.text('Import'), findsNothing);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(await answer, false);
    });

    testWidgets('look D asks and tells in its own sheets', (t) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: const MaterialApp(home: Scaffold(body: SizedBox()))));
      final context = t.element(find.byType(SizedBox));
      final stop = confirmStopImport(context, look: true);
      await t.pumpAndSettle();
      expect(find.byType(LookSheet), findsOneWidget);
      expect(find.text('Keep going'), findsOneWidget);
      await t.tap(find.text('Stop'));
      await t.pumpAndSettle();
      expect(await stop, true);
      showImportReport(
          const ImportReport(
              outcomes: [(fileName: 'a.cbz', problem: 'No pages found in it.')]),
          ScaffoldMessenger.of(context),
          context,
          look: true);
      await t.pumpAndSettle();
      expect(find.byType(LookSheet), findsOneWidget);
      expect(find.text('a.cbz: No pages found in it.'), findsOneWidget);
    });

    for (final (report, text) in [
      (const ImportReport(), 'No comics in that folder'),
      (
        const ImportReport(alreadyHere: 37),
        'Nothing new: 37 comics already here'
      ),
      (
        const ImportReport(
            outcomes: [(fileName: 'a.cbz', problem: null)], alreadyHere: 2),
        'Imported 1 comic. 2 were already here'
      ),
      (
        const ImportReport(
            outcomes: [(fileName: 'a.cbz', problem: null)],
            ended: FetchProblem.stopped,
            notTried: 5),
        'Stopped. Imported 1 comic'
      ),
      (
        const ImportReport(
            outcomes: [(fileName: 'a.cbz', problem: null)],
            ended: FetchProblem.network,
            notTried: 3),
        'Lost the connection to your cloud. 3 comics are left. '
            'Import again to get the rest.'
      ),
    ]) {
      testWidgets(text, (t) async {
        final context = await page(t);
        showImportReport(report, ScaffoldMessenger.of(context), context);
        await t.pump();
        expect(find.text(text), findsOneWidget);
      });
    }

    for (final (size, look) in const [
      (Size(1024, 1366), false),
      (Size(390, 700), false),
      (Size(1024, 1366), true),
      (Size(390, 700), true),
    ]) {
      testWidgets('the sheet fits at $size (look D: $look) and says how to turn a cloud on',
          (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        await t.pumpWidget(ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
            child: const MaterialApp(home: Scaffold(body: SizedBox()))));
        final chosen = showImportSheet(t.element(find.byType(SizedBox)),
            look: look);
        await t.pumpAndSettle();
        for (final cloud in ['Dropbox', 'Google Drive', 'OneDrive']) {
          expect(find.textContaining(cloud), findsWidgets);
        }
        await t.ensureVisible(find.text("Don't see your cloud in Files?"));
        await t.tap(find.text("Don't see your cloud in Files?"));
        await t.pumpAndSettle();
        expect(find.textContaining('Turn your cloud on'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.text('Import a whole folder'));
        await t.tap(find.text('Import a whole folder'));
        await t.pumpAndSettle();
        expect(await chosen, ImportFrom.folder);
      });
    }
  });

  group('iCloud backup flags', () {
    const channel = MethodChannel('app.comic_reader/files');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const server = ServerSource(
        id: 'srv',
        name: 'Komga',
        type: SourceType.komga,
        baseUrl: 'https://k.example',
        authType: AuthType.none);

    testWidgets('servers are excluded, the local source is not, and the '
        'shared parent is cleared last', (t) async {
      final calls = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'excludeFromBackup');
        calls.add(call.arguments);
        return null;
      });
      final root = p.join(tmp.path, 'downloads');
      await t.runAsync(() => applyBackupFlags(tmp.path, const [server, local]));
      expect(calls, [
        {'path': p.join(root, 'srv'), 'exclude': true},
        {'path': p.join(root, 'loc'), 'exclude': false},
        {'path': root, 'exclude': false},
      ]);
      // The flag lives on the directory, so each one exists.
      expect(Directory(p.join(root, 'srv')).existsSync(), true);
      expect(Directory(p.join(root, 'loc')).existsSync(), true);
    });

    testWidgets('a server directory that cannot be flagged keeps the parent '
        'excluded', (t) async {
      final calls = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.arguments);
        throw PlatformException(code: 'io');
      });
      await t.runAsync(() => applyBackupFlags(tmp.path, const [server, local]));
      expect(calls.length, 1);
    });
  });

  test('a local series\' cover goes with its last issue', () {
    final cover = File(p.join(tmp.path, 'covers', 'loc', 's1.jpg'))
      ..createSync(recursive: true);
    DownloadItem item(String series) => DownloadItem(
        comicId: 'c',
        sourceId: 'loc',
        seriesId: series,
        seriesName: '',
        comicName: '',
        totalBytes: 0,
        downloadedBytes: 0,
        status: DownloadStatus.completed,
        addedAt: DateTime(2026));
    removeOrphanLocalCover(tmp.path, 'loc', 's1', [item('s1')]);
    expect(cover.existsSync(), true);
    removeOrphanLocalCover(tmp.path, 'loc', '', const []);
    expect(cover.existsSync(), true);
    removeOrphanLocalCover(tmp.path, 'loc', 's1', [item('s2')]);
    expect(cover.existsSync(), false);
    // Already gone: no throw.
    removeOrphanLocalCover(tmp.path, 'loc', 's1', const []);
  });

  testWidgets('real connectivity: the local source never shows the Offline '
      'strip', (t) async {
    final c = await container(realConnectivity: true);
    await t.runAsync(() => c.read(docsDirProvider.future));
    await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
            home: ConnectivityOverlay(child: SizedBox.expand()))));
    await settle(t);
    // A health check, a sync, and a call the local client has no answer for.
    await t.runAsync(() async {
      await c.read(connectivityProvider.notifier).check();
      await c.read(syncEngineProvider)!.sync(force: true);
      await c.read(apiClientProvider).fetchCreators().catchError((_) => <CreatorSummary>[]);
    });
    await settle(t);

    expect(c.read(connectivityProvider), true);
    expect(t.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
        const Offset(0, -1));
    expect(await t.runAsync(() => c.read(mirrorDbProvider).getSyncState('last_server_time')),
        isNotNull);
    // The real notifier's timers end with the container.
    await t.pumpWidget(const SizedBox());
    c.dispose();
  });

  group('download controls', () {
    const issue = SeriesIssue(
        id: 'c1', name: 'Saga 001.cbz', number: '1', coverUrl: '', status: 'unread');

    Future<ProviderContainer> pumpRow(WidgetTester t, {required bool isLocal}) async {
      final c = await container();
      await t.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: ProviderScope(
            overrides: [
              isLocalSourceProvider.overrideWithValue(isLocal),
              issueCoverPathsProvider.overrideWith((_) => Stream.value(const {})),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: IssueListRow(
                  issue: issue,
                  serverUrl: '',
                  seriesId: 's1',
                  seriesName: 'Saga',
                  accent: Colors.blue,
                  onTap: () {},
                  onLongPress: () {},
                ),
              ),
            ),
          )));
      await t.pump();
      return c;
    }

    testWidgets('a server issue keeps its download button', (t) async {
      await pumpRow(t, isLocal: false);
      expect(find.byType(DownloadButton), findsOneWidget);
      expect(find.byTooltip('Delete'), findsNothing);
    });

    testWidgets('an imported issue has Delete instead, and it deletes the files',
        (t) async {
      final dir = Directory(p.join(tmp.path, 'downloads', 'loc', 'c1', 'pages'))
        ..createSync(recursive: true);
      File(p.join(dir.parent.path, 'metadata.json')).writeAsStringSync('{}');
      final c = await pumpRow(t, isLocal: true);
      await t.runAsync(() => c.read(downloadManagerProvider)!.adopt('c1', 'loc'));
      expect(find.byType(DownloadButton), findsNothing);

      await t.tap(find.byTooltip('Delete'));
      await t.pump();
      expect(find.text('Delete Saga 001?'), findsOneWidget);
      await t.tap(find.widgetWithText(TextButton, 'Delete'));
      await settle(t,
          until: () =>
              !dir.parent.existsSync() &&
              c.read(downloadManagerProvider)!.currentState.completed.isEmpty);
      expect(dir.parent.existsSync(), false);
      expect(c.read(downloadManagerProvider)!.currentState.completed, isEmpty);
      // The cover's cache tidies up 10 s after its first use.
      await t.pump(const Duration(seconds: 11));
    });

    testWidgets('the series header can leave out the Download action',
        (t) async {
      final c = await container();
      Widget header(bool showDownload) => UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: SeriesDetailHeader(
                  detail: const SeriesDetail(
                      id: 's1',
                      name: 'Saga',
                      folderPath: '',
                      issueCount: 1,
                      readCount: 0,
                      coverUrl: '',
                      issues: []),
                  coverImageUrl: null,
                  isPanel: true,
                  accent: Colors.blue,
                  seriesId: 's1',
                  resumeButtonContent: const Text('Read'),
                  progress: 0,
                  showDownload: showDownload,
                ),
              ),
            ),
          ));
      await t.pumpWidget(header(false));
      await t.pump();
      expect(find.text('Download'), findsNothing);
      expect(find.text('Mark Read'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(header(true));
      await t.pump();
      expect(find.text('Download'), findsOneWidget);
    });
  });
}
