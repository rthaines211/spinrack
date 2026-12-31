import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/config/shop_colors.dart';
import 'package:comic_reader_app/config/shop_theme.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scheme_provider.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/mac_memory.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/widgets/lcs_mark.dart';
import 'package:comic_reader_app/widgets/lcs_splash.dart';
import 'package:comic_reader_app/widgets/mac_title_bar.dart';
import 'package:comic_reader_app/widgets/reduce_motion.dart';
import 'package:comic_reader_app/widgets/shop_dialog.dart';
import 'package:comic_reader_app/widgets/spinrack_mark.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoFirstRun extends MacFirstRunNotifier {
  @override
  bool? build() => false;
}

/// LCS behaves like the Mac it's on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<SharedPreferences> prefs([Map<String, Object> saved = const {}]) {
    SharedPreferences.setMockInitialValues(saved);
    return SharedPreferences.getInstance();
  }

  group('theme', () {
    testWidgets('Automatic turns the page and the title bar with the Mac',
        (t) async {
      final p = await prefs({'theme_scheme': 'automatic'});
      final sent = <Map>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          MacTitleBar.channel, (c) async {
        sent.add(c.arguments as Map);
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MacTitleBar.channel, null));
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      late Color page;
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(p),
          macFirstRunProvider.overrideWith(_NoFirstRun.new),
        ],
        child: Consumer(builder: (context, ref, _) {
          final s = ref.watch(appSchemesProvider);
          return MaterialApp(
            theme: AppTheme.themeData(s.light),
            darkTheme: AppTheme.themeData(s.dark),
            themeMode: s.mode,
            builder: (_, child) => MacTitleBar(child: child!),
            home: Builder(builder: (context) {
              page = context.scheme.bg;
              return const SizedBox();
            }),
          );
        }),
      ));
      await t.pumpAndSettle();
      expect(page, Scheme.sepiaPaper.bg);
      expect((sent.last['right'], sent.last['dark']),
          (Scheme.sepiaPaper.bg.toARGB32(), false));

      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await t.pumpAndSettle();
      expect(page, Scheme.macInk.bg);
      expect((sent.last['right'], sent.last['dark']),
          (Scheme.macInk.bg.toARGB32(), true));

      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await t.pumpAndSettle();
      expect(page, Scheme.sepiaPaper.bg);
      expect(sent.last['dark'], false);
    });

    test('a picked one stays, and without a choice it is still paper', () async {
      for (final (saved, mode, light) in [
        ('oledBlack', ThemeMode.light, Scheme.macInk),
        ('sepiaPaper', ThemeMode.light, Scheme.sepiaPaper),
        (null, ThemeMode.light, Scheme.sepiaPaper),
      ]) {
        final p = await prefs({'theme_scheme': ?saved});
        final c = ProviderContainer(
            overrides: [sharedPrefsProvider.overrideWithValue(p)]);
        addTearDown(c.dispose);
        final s = c.read(appSchemesProvider);
        expect((s.mode, s.light), (mode, light), reason: '$saved');
      }
    });

    test("the iPad's old look has no Automatic", () {
      isMac = false;
      expect(SchemeId.choices(newLook: false),
          [SchemeId.sepiaPaper, SchemeId.oledBlack]);
      expect(SchemeId.automatic.scheme, Scheme.whitePaper);
    });
  });

  group('Reduce Motion', () {
    tearDown(() => macReduceMotion.value = false);

    testWidgets('is read at launch and followed while LCS is open', (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      const channel = MethodChannel('app.spinrack/window');
      messenger.setMockMethodCallHandler(channel,
          (c) async => c.method == 'reduceMotion' ? true : null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await followMacReduceMotion();
      expect(macReduceMotion.value, true);
      late bool still;
      await t.pumpWidget(MaterialApp(
        builder: (_, child) => ReduceMotion(child: child!),
        home: Builder(builder: (context) {
          still = MediaQuery.disableAnimationsOf(context);
          return const SizedBox();
        }),
      ));
      expect(still, true);
      Future<void> mac(bool on) async {
        await messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall('reduceMotion', on)),
            (_) {});
        await t.pump();
      }

      await mac(false);
      expect(still, false);
      await mac(true);
      expect(still, true);
    });

    test('an LCS that is not asked goes on moving', () async {
      await followMacReduceMotion();
      expect(macReduceMotion.value, false);
    });
  });

  group('opening picture', () {
    Future<void> open(WidgetTester t, {bool still = false}) async {
      final p = await prefs();
      await t.pumpWidget(ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(p)],
        child: MaterialApp(
          theme: AppTheme.themeData(Scheme.sepiaPaper),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: LcsSplash(child: child!)),
          home: const Text('home'),
        ),
      ));
    }

    testWidgets("is LCS's house, for less than a second", (t) async {
      await open(t);
      expect(find.byType(LcsMark), findsOneWidget);
      expect(find.byType(SpinRackMark), findsNothing);
      expect(find.text('home'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      expect(find.byType(LcsMark), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('is left out with Reduce Motion', (t) async {
      await open(t, still: true);
      expect(find.byType(LcsMark), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });
  });

  group('page memory', () {
    test("goes by the Mac's own", () {
      const gb = 1024 * 1024 * 1024;
      expect(macPageCacheBytes(null), 640 * 1024 * 1024);
      expect(macPageCacheBytes(4 * gb), 640 * 1024 * 1024);
      expect(macPageCacheBytes(8 * gb), 8 * gb ~/ 10);
      expect(macPageCacheBytes(64 * gb), 1536 * 1024 * 1024);
    });

    testWidgets('five pages of 3200 by 4920 stay', (t) async {
      final cache = PaintingBinding.instance.imageCache;
      final before = cache.maximumSizeBytes;
      addTearDown(() {
        cache.clear();
        cache.maximumSizeBytes = before;
      });
      Future<int> kept(int bytes) async {
        cache.clear();
        cache.maximumSizeBytes = bytes;
        for (var i = 0; i < 5; i++) {
          final rec = ui.PictureRecorder();
          Canvas(rec).drawColor(const Color(0xFF0000FF), BlendMode.src);
          final image = await t.runAsync(
              () => rec.endRecording().toImage(3200, 4920));
          cache.putIfAbsent(
              i,
              () => OneFrameImageStreamCompleter(
                  SynchronousFuture(ImageInfo(image: image!))));
          await t.pump();
        }
        return cache.currentSize;
      }

      expect(await kept(256 * 1024 * 1024), lessThan(5)); // as it was
      expect(await kept(macPageCacheBytes(null)), 5);
    });
  });

  group('boxes', () {
    for (final scheme in [Scheme.sepiaPaper, Scheme.macInk]) {
      for (final accent in AppTheme.accentPresets.entries) {
        test('${scheme.dark ? 'ink' : 'paper'}, ${accent.key}: buttons read', () {
          final c = ShopColors.of(scheme, accent.value);
          final theme = shopTheme(AppTheme.themeData(scheme), c);
          for (final style in [
            theme.filledButtonTheme.style!,
            theme.textButtonTheme.style!,
          ]) {
            for (final on in [<WidgetState>{}, {WidgetState.hovered}]) {
              expect(
                  Scheme.contrast(style.foregroundColor!.resolve(on)!,
                      style.backgroundColor!.resolve(on)!),
                  greaterThanOrEqualTo(4.5));
            }
          }
        });
      }
    }

    testWidgets("a question has LCS's own buttons", (t) async {
      final p = await prefs({'accent_preset': 'amber'});
      await t.pumpWidget(ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(p)],
        child: MaterialApp(
            theme: AppTheme.themeData(Scheme.sepiaPaper),
            home: const Scaffold(body: SizedBox())),
      ));
      final context = t.element(find.byType(Scaffold));
      confirmShop(context, title: 'Remove?', body: 'It goes.', action: 'Remove');
      await t.pumpAndSettle();
      final c = ShopColors.of(Scheme.sepiaPaper, AppTheme.accentPresets['amber']!);
      Material button(String label) => t.widget(find
          .ancestor(of: find.text(label), matching: find.byType(Material))
          .first);
      Color ink(String label) =>
          DefaultTextStyle.of(t.element(find.text(label))).style.color!;
      expect((button('Remove').color, ink('Remove')), (c.accent, c.onAccent));
      expect((button('Cancel').color, ink('Cancel')), (c.button, c.tx));
      for (final label in ['Remove', 'Cancel']) {
        expect(
            t
                .getSize(find
                    .ancestor(
                        of: find.text(label), matching: find.byType(Material))
                    .first)
                .height,
            28);
      }
    });
  });

  group('a damaged copy of the library', () {
    late Directory dir;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() async {
      await AppLogger.init(logDirFactory: () async => null);
      dir = Directory.systemTemp.createTempSync('mirror_rescue_');
      messenger.setMockMethodCallHandler(paths, (_) async => dir.path);
    });
    tearDown(() {
      AppLogger.resetForTest();
      messenger.setMockMethodCallHandler(paths, null);
      dir.deleteSync(recursive: true);
    });

    SyncResponse library() => SyncResponse.fromJson(jsonDecode(jsonEncode({
          'server_time': 5000,
          'series': [
            for (var i = 0; i < 60; i++)
              {
                'id': 's$i',
                'name': 'Series $i',
                'cover_url': '',
                'description': 'words ' * 200,
                'issues': [
                  {'id': 'c$i', 'name': 'Series $i 001.cbz', 'number': '1', 'cover_url': '', 'status': 'unread'}
                ],
              }
          ],
          'progress': [],
          'series_ids': [for (var i = 0; i < 60; i++) 's$i'],
          'progress_ids': [],
        })) as Map<String, dynamic>);

    File file() => File('${dir.path}/mirror_a.sqlite');

    Future<void> fill() async {
      final db = MirrorDatabase.open('a');
      await db.applySync(library());
      await db.customInsert('INSERT INTO bookmark_rows '
          "(comic_id, page_num, note, created_at) VALUES ('c3', 7, 'here', "
          "'2026-01-01T00:00:00Z')");
      await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      await db.close();
    }

    Future<(List<String>, List<Object?>)> read() async {
      final db = MirrorDatabase.open('a');
      final empty = await db.customSelect('SELECT id FROM series_rows').get();
      // What a sync does: nothing is known, so the server sends everything.
      if (empty.isEmpty) {
        expect(await db.getSyncState('last_server_time'), isNull);
        await db.applySync(library());
      }
      final names = await db.customSelect('SELECT id FROM series_rows').get();
      final marks =
          await db.customSelect('SELECT comic_id, page_num, note FROM bookmark_rows').get();
      await db.close();
      return (
        [for (final r in names) r.read<String>('id')],
        [for (final r in marks) r.data.values.toList()]
      );
    }

    test('is made again, with every series and the bookmarks', () async {
      await fill();
      // Rubbish over a part of the series' own pages.
      final bytes = file().readAsBytesSync();
      final at = bytes.length ~/ 2;
      bytes.fillRange(at, at + 12288, 0x5A);
      file().writeAsBytesSync(bytes);
      final (series, marks) = await read();
      expect(series, hasLength(60));
      expect(marks, [
        ['c3', 7, 'here']
      ]);
      expect(File('${file().path}.damaged').existsSync(), true);
    });

    test('not a database at all: made again', () async {
      file().writeAsBytesSync(Uint8List(9000)..fillRange(0, 9000, 0x41));
      expect((await read()).$1, hasLength(60));
      expect(File('${file().path}.damaged').existsSync(), true);
    });

    test('a healthy one is left alone', () async {
      await fill();
      final (series, marks) = await read();
      expect((series.length, marks.length), (60, 1));
      expect(File('${file().path}.damaged').existsSync(), false);
    });

    test("SpinRack's is never moved", () async {
      isMac = false;
      file().writeAsBytesSync(Uint8List(9000)..fillRange(0, 9000, 0x41));
      final db = MirrorDatabase.open('a');
      await expectLater(db.customSelect('SELECT 1').get(), throwsA(anything));
      await db.close();
      expect(File('${file().path}.damaged').existsSync(), false);
    });
  });
}
