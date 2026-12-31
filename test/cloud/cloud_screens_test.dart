import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/cloud_keys.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cloud_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/remote_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/cloud_screens.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/screens/onboarding_screen.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/screens/servers_screen.dart';
import 'package:comic_reader_app/services/cloud/cloud_client.dart';
import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/source_auth_client.dart';
import 'package:comic_reader_app/widgets/look_series.dart';
import 'package:comic_reader_app/widgets/look_theme.dart';
import 'package:comic_reader_app/widgets/page_reader.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../reader/harness.dart'
    show
        disposeReader,
        initReaderTestEnv,
        pageReady,
        resetImageCaches,
        settleUntil;
import 'cloud_env.dart';
import 'fake_dropbox.dart';
import 'fake_google.dart';
import 'fake_onedrive.dart';

const _komga = ServerSource(
  id: 'k',
  name: 'Komga',
  type: SourceType.komga,
  baseUrl: 'http://127.0.0.1:9',
  authType: AuthType.none,
  isDefault: true,
);

/// A window that isn't there: what the person does on Dropbox's page.
class _Person {
  _Person(this.box);
  final FakeCloud box;
  bool closes = false, denies = false;
  int asked = 0;
  Future<Uri?> call(Uri page, String scheme) async {
    asked++;
    return closes ? null : box.approve(page, deny: denies);
  }
}

late FakeCloud box;
var _caches = 0;
late _Person _person;

Future<CloudEnv> _env(
  WidgetTester t, {
  String? folder = '/Comics',
  bool online = true,
  bool pro = true,
  List<ServerSource> others = const [],
}) async => (await t.runAsync(
  () => cloudEnv(
    box,
    folder: folder,
    online: online,
    pro: pro,
    others: others,
    overrides: [
      cloudWebSessionProvider.overrideWithValue(_person.call),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
      remoteCommandsProvider.overrideWithValue(
        () => const Stream<Map<String, dynamic>>.empty(),
      ),
    ],
  ),
))!;

Future<void> _pump(
  WidgetTester t,
  CloudEnv e,
  Widget home, {
  Size size = const Size(600, 1000),
}) async {
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (_) async => e.docs.path,
  );
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  e.container.read(sourceAuthSyncProvider);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: e.container,
      child: MaterialApp(
        theme: AppTheme.themeData(Scheme.whitePaper),
        builder: (context, child) => newLook
            ? Theme(
                data: lookTheme(Theme.of(context), AppTheme.shopYellow),
                child: child!,
              )
            : child!,
        home: home,
      ),
    ),
  );
  await _settle(t);
}

/// Files and the stand-in answer in real time.
Future<void> _settle(WidgetTester t, [int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await t.pump(const Duration(milliseconds: 120));
  }
}

/// The picture cache tidies up ten seconds later.
Future<void> _finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await _settle(t, 3);
  await t.pump(const Duration(seconds: 11));
}

Future<void> _tap(WidgetTester t, String text) async {
  final f = find.text(text);
  await t.ensureVisible(f.last);
  await t.tap(f.last);
  await _settle(t);
}

Future<void> _sync(WidgetTester t, CloudEnv e) =>
    t.runAsync(() => e.container.read(syncEngineProvider)!.sync(force: true));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initReaderTestEnv);
  for (final (cloud, make) in <(String, FakeCloud Function())>[
    ('Dropbox', FakeDropbox.new),
    ('OneDrive', FakeOneDrive.new),
  ]) {
    group(cloud, () {
      setUp(() {
        newLook = true;
        box = make()
          ..add('/Comics/Saga/Saga 001.cbz', comic(3), id: 'id:s1')
          ..add('/Comics/Saga/Saga 002.cbz', comic(2, shade: 60), id: 'id:s2')
          ..add(
            '/Comics/Mixed/Moth 1.cbr',
            cbr({'1.png': pagePng(20), '2.png': pagePng(120)}),
            id: 'id:m1',
          )
          ..add('/Comics/Mixed/Owl 1.cbz', comic(1), id: 'id:o1')
          ..add('/Taxes/2025.pdf', utf8.encode('%PDF-1.4'), id: 'id:tax');
        _person = _Person(box);
        resetImageCaches();
        CachedNetworkImageProvider.defaultCacheManager = CacheManager(
          Config(
            'cloud${_caches++}',
            fileService: HttpFileService(httpClient: SourceAuthClient(box)),
          ),
        );
      });
      tearDown(() {
        newLook = false;
        isStore = false;
      });

      for (final look in [true, false]) {
        testWidgets(
          'first launch: sign in, pick a folder, and it is the library '
          '(${look ? 'new' : 'old'} look)',
          (t) async {
            newLook = look;
            final e = await _env(t, folder: null);
            await _pump(
              t,
              e,
              Consumer(
                builder: (context, ref, _) =>
                    ref.watch(activeSourceProvider).baseUrl.isEmpty
                    ? const OnboardingScreen()
                    : const Text('the app'),
              ),
            );
            final id = e.source.id;
            await _tap(t, 'Open $cloud');
            expect(find.text('Pick a folder'), findsOneWidget);
            expect(find.text('Taxes'), findsOneWidget);
            await _tap(t, 'Comics');
            expect(find.text('Saga'), findsOneWidget);
            // Nothing is kept until the choice is made.
            expect(e.tokens.kept, isEmpty);
            await _tap(t, 'Use this folder');
            expect(find.text('the app'), findsOneWidget);
            expect(find.byType(CloudFolderPage), findsNothing);
            expect(
              (
                e.source.type,
                e.source.id,
                e.source.username,
                e.source.isDefault,
              ),
              (box.type, id, 'reader@example.com', true),
            );
            expect(CloudFolder.decode(e.source.catalogPath)!.path, '/Comics');
            expect(e.tokens.kept, {id: box.refresh});
            expect(
              e.container.read(navigationProvider),
              NavDestination.library,
            );
            await _sync(t, e);
            expect(
              await t.runAsync(() => e.db.watchLibrary().first),
              hasLength(3),
            );
          },
        );
      }

      testWidgets('Back goes up a folder, and out without a trace', (t) async {
        final e = await _env(t, folder: null);
        await _pump(t, e, const OnboardingScreen());
        await _tap(t, 'Open $cloud');
        await _tap(t, 'Comics');
        await _tap(t, 'Saga');
        expect(find.text('2 comics right here.'), findsOneWidget);
        for (var i = 0; i < 3; i++) {
          await t.tap(find.bySemanticsLabel('Back').last);
          await _settle(t);
        }
        expect(find.byType(CloudFolderPage), findsNothing);
        expect(e.source.baseUrl, '');
        expect(e.tokens.kept, isEmpty);
      });

      testWidgets('closing the sign-in, saying no, and no network', (t) async {
        final e = await _env(t, folder: null);
        await _pump(t, e, const OnboardingScreen());
        _person.closes = true;
        await _tap(t, 'Open $cloud');
        _person
          ..closes = false
          ..denies = true;
        await _tap(t, 'Open $cloud');
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(CloudFolderPage), findsNothing);
        _person.denies = false;
        box.offline = true;
        await _tap(t, 'Open $cloud');
        expect(
          find.text("Couldn't reach $cloud. Check your connection."),
          findsOneWidget,
        );
        expect(e.source.baseUrl, '');
      });

      testWidgets('a folder that does not answer can be tried again', (
        t,
      ) async {
        final e = await _env(t, folder: null);
        await _pump(t, e, const OnboardingScreen());
        await _tap(t, 'Open $cloud');
        box.offline = true;
        await _tap(t, 'Comics');
        expect(
          find.text("Couldn't reach $cloud. Check your connection."),
          findsOneWidget,
        );
        box.offline = false;
        await _tap(t, 'Try again');
        expect(find.text('Saga'), findsOneWidget);
      });

      testWidgets('no key in the build: nothing about clouds', (t) async {
        final e = await _env(t, folder: null);
        cloudKeys = {box.type: ''};
        await _pump(t, e, const OnboardingScreen());
        expect(find.textContaining(cloud), findsNothing);
        expect(find.textContaining('cloud'), findsNothing);
        await _tap(t, 'Connect a server');
        expect(find.textContaining('cloud'), findsNothing);
      });

      testWidgets('with more than one cloud, it asks which', (t) async {
        final e = await _env(t, folder: null);
        cloudKeys = {
          for (final c in [FakeDropbox(), FakeOneDrive(), FakeGoogle()])
            c.type: c.key,
        };
        await _pump(t, e, const OnboardingScreen());
        await _tap(t, 'Open a cloud drive');
        for (final c in ['Dropbox', 'OneDrive', 'Google Drive']) {
          expect(find.text(c), findsOneWidget);
        }
        await _tap(t, cloud);
        await _tap(t, 'Comics');
        await _tap(t, 'Use this folder');
        expect(e.source.type, box.type);
        expect(e.tokens.kept, {e.source.id: box.refresh});
      });

      testWidgets('beside a server it is Pro; the first is free', (t) async {
        isStore = true;
        final e = await _env(t, folder: null, pro: false, others: [_komga]);
        await _pump(t, e, const ServersScreen());
        await _tap(t, 'Open $cloud');
        expect(find.byType(ProSheet), findsOneWidget);
        expect(_person.asked, 0);
      });

      testWidgets('beside a server: added, and in use', (t) async {
        final e = await _env(t, folder: null, others: [_komga]);
        await _pump(t, e, const ServersScreen());
        await _tap(t, 'Open $cloud');
        await _tap(t, 'Comics');
        await _tap(t, 'Use this folder');
        expect(e.container.read(sourceListProvider).map((s) => s.type), [
          SourceType.komga,
          box.type,
        ]);
        expect(e.source.type, box.type);
        expect(e.container.read(isCustomSourceProvider), isFalse);
      });

      group('the folders', () {
        testWidgets('open from the Library, with covers and how far you are', (
          t,
        ) async {
          final e = await _env(t);
          await _sync(t, e);
          final s1 = await t.runAsync(
            () async => cloudComicId(
              (await (e.container.read(apiClientProvider) as CloudClient)
                      .files())
                  .firstWhere((f) => f.id == 'id:s1'),
            ),
          );
          await t.runAsync(
            () => e.db.saveProgressLocal(
              comicId: s1!,
              currentPage: 1,
              totalPages: 3,
            ),
          );
          await _pump(t, e, const LibraryScreen());
          await t.tap(find.bySemanticsLabel('Folders'));
          await _settle(t);
          expect(find.byType(CloudBrowsePage), findsOneWidget);
          expect(find.text('Comics'), findsOneWidget);
          expect(find.text('Mixed'), findsOneWidget);
          expect(find.text('2 comics'), findsNWidgets(2));
          await _tap(t, 'Saga');
          expect(find.text('#1'), findsOneWidget);
          expect(find.text('Page 2'), findsOneWidget);
          expect(find.text('Unread'), findsOneWidget);
          await t.tap(find.bySemanticsLabel('Back').last);
          await _settle(t);
          // Comics of more than one series say which.
          await _tap(t, 'Mixed');
          expect(find.text('Moth'), findsOneWidget);
          expect(find.text('Owl'), findsOneWidget);
          await t.longPress(find.text('Owl'));
          await _settle(t);
          expect(find.byType(LookIssueMenu), findsOneWidget);
          expect(find.text('Owl #1'), findsOneWidget);
          await _tap(t, 'Mark as read');
          expect(find.text('Read'), findsOneWidget);
          await _finish(t);
        });

        testWidgets('pulling down finds a new comic', (t) async {
          final e = await _env(t);
          await _sync(t, e);
          await _pump(t, e, const CloudBrowsePage(path: 'Saga'));
          expect(find.byType(LookIssueTile), findsNWidgets(2));
          box.add('/Comics/Saga/Saga 003.cbz', comic(1), id: 'id:s3');
          await t.fling(find.text('Saga'), const Offset(0, 500), 1500);
          await _settle(t, 30);
          expect(find.byType(LookIssueTile), findsNWidgets(3));
          await _finish(t);
        });

        testWidgets('leave out a locked series, and the folder of only that',
            (t) async {
          final e = await _env(t);
          await _sync(t, e);
          final saga = e.container.listen(cloudFilesProvider, (_, _) {});
          final all = (await t.runAsync(() => e.container.read(cloudFilesProvider.future)))!;
          saga.close();
          final ids = {
            for (final f in all)
              if (f.seriesName == 'Saga' || f.seriesName == 'Owl') f.seriesId,
          };
          expect(ids, hasLength(2));
          e.container
              .read(sharedPrefsProvider)
              .setString(seriesLocksKey(e.source.id), SeriesLocks(ids: ids).encode());
          e.container.invalidate(seriesLocksProvider);
          await _pump(t, e, const CloudBrowsePage());
          expect(find.text('Saga'), findsNothing);
          expect(find.text('Mixed'), findsOneWidget);
          expect(find.text('1 comic'), findsOneWidget);
          await _finish(t);
        });

        testWidgets("a folder open when its series is locked loses its name",
            (t) async {
          final e = await _env(t);
          await _sync(t, e);
          await _pump(t, e, const CloudBrowsePage(path: 'Saga'));
          expect(find.text('Saga'), findsOneWidget);
          final id = e.container.read(cloudFilesProvider).value!
              .firstWhere((f) => f.seriesName == 'Saga')
              .seriesId;
          e.container
              .read(sharedPrefsProvider)
              .setString(seriesLocksKey(e.source.id), SeriesLocks(ids: {id}).encode());
          e.container.invalidate(seriesLocksProvider);
          await _settle(t);
          expect(find.text('Saga'), findsNothing);
          expect(find.byType(LookIssueTile), findsNothing);
          await _finish(t);
        });

        testWidgets('read a comic privately', (t) async {
          final e = await _env(t);
          await _sync(t, e);
          await _pump(t, e, const CloudBrowsePage(path: 'Saga'));
          await t.longPress(find.text('#1'));
          await _settle(t);
          await t.tap(find.text('Read privately'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 100));
          expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).private, isTrue);
          await disposeReader(t);
          await t.pump(const Duration(minutes: 1)); // the opening's time limit
        });

        testWidgets('are there offline', (t) async {
          final e = await _env(t);
          await _sync(t, e);
          box.offline = true;
          await _pump(t, e, const CloudBrowsePage());
          expect(find.text('Saga'), findsOneWidget);
        });
      });

      group('Servers', () {
        Future<void> menu(WidgetTester t) async {
          await t.tap(find.bySemanticsLabel('More about $cloud'));
          await _settle(t);
        }

        testWidgets('says whose it is, and picks another folder without losing '
            'anything', (t) async {
          final e = await _env(t);
          await _sync(t, e);
          await _pump(t, e, const ServersScreen());
          expect(find.text('Comics, 3 series. In use now.'), findsOneWidget);
          await menu(t);
          expect(find.text('reader@example.com'), findsOneWidget);
          expect(find.text('Edit address or login'), findsNothing);
          await _tap(t, 'Choose another folder');
          await _tap(t, 'Comics');
          await _tap(t, 'Saga');
          await _tap(t, 'Use this folder');
          await _settle(t, 20);
          expect(e.source.id, 'cloud1');
          final left = await t.runAsync(() => e.db.watchLibrary().first);
          expect(left!.map((s) => s.series.name), ['Saga']);
        });

        testWidgets('signing in again, as the same person or not', (t) async {
          final e = await _env(t);
          box
            ..refresh = null
            ..expire();
          await _pump(t, e, const ServersScreen());
          await menu(t);
          await _tap(t, 'Sign in again');
          expect(find.text('Signed in to $cloud.'), findsOneWidget);
          expect(e.tokens.kept['cloud1'], box.refresh);
          expect(
            await t.runAsync(
              () => e.container.read(apiClientProvider).probeStatus(),
            ),
            200,
          );
          await _settle(t, 100);
          final kept = {...e.tokens.kept};
          box.email = 'someone.else@example.com';
          await menu(t);
          await _tap(t, 'Sign in again');
          expect(
            find.textContaining('That is another $cloud account.'),
            findsOneWidget,
          );
          expect(e.tokens.kept, kept);
        });

        testWidgets(
          'signing out takes the permission back and forgets it all',
          (t) async {
            final e = await _env(t);
            await _sync(t, e);
            await _pump(t, e, const ServersScreen());
            await menu(t);
            await _tap(t, 'Sign out');
            await _tap(t, 'Sign out');
            await _settle(t, 20);
            // Microsoft has no way to take it back from here.
            if (box is! FakeOneDrive) expect(box.refresh, isNull);
            expect(e.source.baseUrl, '');
            expect(
              Directory('${e.docs.path}/cache/cloud1').existsSync(),
              isFalse,
            );
          },
        );

        testWidgets('signing out works with no connection', (t) async {
          final e = await _env(t);
          await _pump(t, e, const ServersScreen());
          box.offline = true;
          await menu(t);
          await _tap(t, 'Sign out');
          await _tap(t, 'Sign out');
          await _settle(t, 20);
          expect(e.source.baseUrl, '');
        });
      });

      group('reading', () {
        Future<void> open(
          WidgetTester t,
          CloudEnv e,
          String folder,
          String text,
        ) async {
          await _pump(
            t,
            e,
            CloudBrowsePage(path: folder),
            size: const Size(500, 900),
          );
          await t.tap(find.text(text).first);
          await t.pump();
        }

        testWidgets('a CBZ opens page by page, without being downloaded', (
          t,
        ) async {
          final e = await _env(t);
          await _sync(t, e);
          await open(t, e, 'Saga', '#1');
          await settleUntil(
            t,
            () => find.byType(PageReader).evaluate().isNotEmpty && pageReady(t),
          );
          expect(find.byType(PageReader), findsOneWidget);
          expect(
            Directory('${e.docs.path}/downloads/cloud1').existsSync() &&
                Directory(
                  '${e.docs.path}/downloads/cloud1',
                ).listSync().isNotEmpty,
            isFalse,
          );
          await disposeReader(t);
        });

        testWidgets(
          'a CBR is fetched, read, and gone again, and keeps its cover',
          (t) async {
            final e = await _env(t);
            await _sync(t, e);
            await open(t, e, 'Mixed', 'Moth');
            await settleUntil(
              t,
              () =>
                  find.byType(PageReader).evaluate().isNotEmpty && pageReady(t),
            );
            expect(find.byType(PageReader), findsOneWidget);
            await _settle(t);
            final dir = Directory('${e.docs.path}/downloads/cloud1');
            expect(dir.listSync(), hasLength(1));
            expect(
              Directory('${e.docs.path}/cache/cloud1/covers').listSync(),
              isNotEmpty,
            );
            await disposeReader(t);
            await _settle(t);
            expect(dir.listSync(), isEmpty);
          },
        );

        testWidgets('a RAR that calls itself CBZ still opens', (t) async {
          box.add(
            '/Comics/Saga/Saga 001.cbz',
            box.files['/Comics/Mixed/Moth 1.cbr']!.bytes,
            id: 'id:s1',
          );
          final e = await _env(t);
          await _sync(t, e);
          await open(t, e, 'Saga', '#1');
          await settleUntil(
            t,
            () => find.byType(PageReader).evaluate().isNotEmpty && pageReady(t),
          );
          expect(find.byType(PageReader), findsOneWidget);
          await disposeReader(t);
        });

        testWidgets('says what is wrong when Dropbox can not be asked', (
          t,
        ) async {
          final e = await _env(t);
          await _sync(t, e);
          box
            ..refresh = null
            ..expire();
          await open(t, e, 'Saga', '#1');
          await settleUntil(
            t,
            () => find
                .textContaining('needs you to sign in again')
                .evaluate()
                .isNotEmpty,
          );
          expect(
            find.textContaining('needs you to sign in again'),
            findsOneWidget,
          );
          expect(find.byType(ReaderScreen), findsOneWidget);
          await disposeReader(t);
        });
      });
    });
  }
  group('Google Drive, where comics are picked', () {
    late FakeGoogle google;
    setUp(() {
      newLook = true;
      box = google = FakeGoogle()
        ..add('/Comics/Saga 001.cbz', comic(3), id: 's1')
        ..add('/Comics/Saga 002.cbz', comic(2, shade: 60), id: 's2')
        ..add('/Comics/Moth 1.cbr', cbr({'1.png': pagePng(20)}), id: 'm1')
        ..add('/Comics/Blankets.pdf', utf8.encode('%PDF-1.4'), id: 'b1')
        ..add('/Taxes/notes.txt', [1], id: 'tax');
      _person = _Person(box);
      resetImageCaches();
      CachedNetworkImageProvider.defaultCacheManager = CacheManager(
        Config(
          'cloud${_caches++}',
          fileService: HttpFileService(httpClient: SourceAuthClient(box)),
        ),
      );
    });
    tearDown(() => newLook = false);

    Future<List<String>> library(WidgetTester t, CloudEnv e) async => [
      for (final s in (await t.runAsync(() => e.db.watchLibrary().first))!)
        s.series.name,
    ]..sort();

    for (final look in [true, false]) {
      testWidgets(
        'first launch: pick comics, and they are the library, PDFs too '
        '(${look ? 'new' : 'old'} look)',
        (t) async {
          newLook = look;
          final e = await _env(t, folder: null);
          await _pump(
            t,
            e,
            Consumer(
              builder: (context, ref, _) =>
                  ref.watch(activeSourceProvider).baseUrl.isEmpty
                  ? const OnboardingScreen()
                  : const Text('the app'),
            ),
          );
          google.ticks = {'s1', 'b1'};
          await _tap(t, 'Open Google Drive');
          // Said first: Google's page doesn't.
          expect(find.text('Pick your comics'), findsOneWidget);
          expect(_person.asked, 0);
          await _tap(t, 'Go to Google Drive');
          expect(find.text('the app'), findsOneWidget);
          expect(find.byType(CloudFolderPage), findsNothing);
          expect(e.tokens.kept, {e.source.id: box.refresh});
          expect(e.container.read(navigationProvider), NavDestination.library);
          await _sync(t, e);
          expect(await library(t, e), ['Blankets', 'Saga']);
        },
      );
    }

    testWidgets('nothing is added without a comic', (t) async {
      final e = await _env(t, folder: null);
      await _pump(t, e, const OnboardingScreen());
      Future<void> go() async {
        await _tap(t, 'Open Google Drive');
        await _tap(t, 'Go to Google Drive');
      }

      _person.denies = true;
      await go();
      expect(find.byType(SnackBar), findsNothing);
      _person.denies = false;
      google.ticks = {'tax'};
      await go();
      expect(find.textContaining('No comics were picked.'), findsOneWidget);
      await _settle(t, 60);
      google.unticked = true;
      await go();
      expect(
        find.textContaining("didn't let SpinRack see your files"),
        findsOneWidget,
      );
      expect(e.source.baseUrl, '');
      expect(e.tokens.kept, isEmpty);
    });

    testWidgets('picking more adds to what is there', (t) async {
      final e = await _env(t);
      google
        ..pickedFolder = null
        ..picked.add('s1');
      await _sync(t, e);
      await _pump(t, e, const CloudBrowsePage());
      expect(find.byType(LookIssueTile), findsOneWidget);
      google.ticks = {'s2', 'm1'};
      await _tap(t, 'Pick more comics');
      expect(find.text('Added 2 comics.'), findsOneWidget);
      await _settle(t, 20);
      expect(find.byType(LookIssueTile), findsNWidgets(3));
      expect(await library(t, e), ['Moth', 'Saga']);
      expect(e.tokens.kept, {'cloud1': box.refresh});
      await _settle(t, 60);
      google.ticks = {};
      await _tap(t, 'Pick more comics');
      expect(find.textContaining('No new comics.'), findsOneWidget);
      await _finish(t);
    });

    testWidgets('Servers offers more comics, not another folder', (t) async {
      final e = await _env(t);
      await _sync(t, e);
      await _pump(t, e, const ServersScreen());
      expect(
        find.text('Comics you picked, 3 series. In use now.'),
        findsOneWidget,
      );
      Future<void> menu() async {
        await t.tap(find.bySemanticsLabel('More about Google Drive'));
        await _settle(t);
      }

      await menu();
      expect(find.text('Choose another folder'), findsNothing);
      expect(find.text('Browse comics'), findsOneWidget);
      box.email = 'someone.else@example.com';
      final kept = {...e.tokens.kept};
      await _tap(t, 'Pick more comics');
      expect(
        find.textContaining('That is another Google Drive account.'),
        findsOneWidget,
      );
      expect(e.tokens.kept, kept);
      await _settle(t, 60);
      box.email = 'reader@example.com';
      await menu();
      await _tap(t, 'Sign in again');
      expect(find.text('Signed in to Google Drive.'), findsOneWidget);
      expect(e.tokens.kept['cloud1'], box.refresh);
    });

    for (final (kind, only) in [('CBZ', 's1'), ('CBR', 'm1')]) {
      testWidgets('a picked $kind opens', (t) async {
        final e = await _env(t);
        google
          ..pickedFolder = null
          ..picked.add(only);
        await _sync(t, e);
        await _pump(
          t,
          e,
          const CloudBrowsePage(),
          size: const Size(500, 900),
        );
        await t.tap(find.text('#1').first);
        await t.pump();
        await settleUntil(
          t,
          () => find.byType(PageReader).evaluate().isNotEmpty && pageReady(t),
        );
        expect(find.byType(PageReader), findsOneWidget);
        await disposeReader(t);
      });
    }
  });
}
