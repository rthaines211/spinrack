// The Library's search on a real mirror: series, the comics under them, near
// misses, and what a tap opens.
import 'dart:async';
import 'dart:io';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/look_library.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../privacy/privacy_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    newLook = true;
    // For the cover cache.
    final tmp = Directory.systemTemp.createTempSync('library_search');
    addTearDown(() => tmp.deleteSync(recursive: true));
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => tmp.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
  });
  tearDown(() => newLook = false);

  for (final size in const [Size(600, 1000), Size(1180, 820)]) {
    testWidgets('search finds series, comics and near misses at $size',
        (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final db = MirrorDatabase(NativeDatabase.memory());
      late ProviderContainer c;
      await t.runAsync(() async {
        await seedLibrary(db);
        await db.updateIssuePayloadLocal('bone-2', {'title': 'Ghost Circles'});
        c = await lockContainer(db: db, server: FakeServer(), overrides: [
          coverColorProvider.overrideWith((ref, id) => CoverColor.none),
          issueCoverPathsProvider
              .overrideWith((ref) => Stream.value(const {})),
        ]);
      });
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            theme: AppTheme.themeData(Scheme.whitePaper),
            home: const LibraryScreen()),
      ));
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await t.pump(const Duration(milliseconds: 120));
        }
      }

      Future<void> search(String q) async {
        c.read(libraryFilterProvider.notifier).setQuery(q);
        await settle();
      }

      await settle();
      expect(find.byType(LookSeriesTile), findsWidgets);
      expect(find.text('Issues'), findsNothing);

      await search('bone');
      expect(find.byType(LookSeriesTile), findsOneWidget);
      expect(find.text('Bone #2'), findsNothing);

      await search('boen');
      expect(find.textContaining('These are close'), findsOneWidget);
      expect(find.byType(LookSeriesTile), findsOneWidget);

      await search('zzzz');
      expect(find.text('Nothing matches'), findsOneWidget);

      await search('ghost');
      expect(find.text('Nothing matches'), findsNothing);
      expect(find.byType(LookSeriesTile), findsNothing);
      expect(find.text('Ghost Circles'), findsOneWidget);
      expect(t.takeException(), isNull);

      await t.tap(find.text('Bone #2'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      final reader = t.widget<ReaderScreen>(find.byType(ReaderScreen));
      expect((reader.comicId, reader.currentIssueIndex, reader.seriesId),
          ('bone-2', 1, 'bone'));

      await t.pumpWidget(const SizedBox());
      // As in lock_screens_test.dart: drift's streams and the image cache
      // finish on timers of the test's own clock.
      c.dispose();
      await t.pump(const Duration(seconds: 1));
      unawaited(t.runAsync(db.close));
      await t.pump(const Duration(seconds: 11));
    });
  }
}
