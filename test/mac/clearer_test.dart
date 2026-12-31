import 'dart:io';
import 'dart:ui' as ui;

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/config/shop_colors.dart';
import 'package:comic_reader_app/config/shop_theme.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scheme_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/mac_first_run_screen.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/cover_syncer.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/drawn_steps.dart';
import 'package:comic_reader_app/widgets/mac_filter_panel.dart';
import 'package:comic_reader_app/widgets/mac_licenses.dart';
import 'package:comic_reader_app/widgets/look_theme.dart' show noteBar;
import 'package:comic_reader_app/widgets/reduce_motion.dart';
import 'package:comic_reader_app/widgets/series_grid_tile.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_comicvine.dart';
import '../screens/mac_first_run_fakes.dart';

/// LCS is easy to see: words and outlines, short messages, the licenses, first
/// run, and Increase Contrast. `PICTURES=<folder>` saves what each looks like.
final _pictures = Platform.environment['PICTURES'];

void main() {
  setUpAll(() async {
    if (_pictures == null) return;
    final sdk = File(Platform.resolvedExecutable).parent.path.split('/cache/').first;
    Future<ByteData> read(String path) async =>
        ByteData.sublistView(await File(path).readAsBytes());
    final fonts = '$sdk/cache/artifacts/material_fonts';
    for (final (family, files) in [
      ('Roboto', ['Roboto-Regular', 'Roboto-Medium', 'Roboto-Bold']),
      ('MaterialIcons', ['MaterialIcons-Regular']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        final path = '$fonts/$f';
        loader.addFont(
            read(File('$path.ttf').existsSync() ? '$path.ttf' : '$path.otf'));
      }
      await loader.load();
    }
    await (FontLoader('Sora')..addFont(read('assets/fonts/Sora-SemiBold.ttf')))
        .load();
  });
  setUp(() => isMac = true);
  tearDown(() {
    isMac = false;
    macIncreaseContrast.value = false;
  });

  /// [home] in the app's own themes, as app.dart puts them on the Mac.
  Future<ProviderContainer> pump(WidgetTester t, Widget home,
      {String theme = 'sepiaPaper',
      List<Object> extra = const [],
      Map<String, Object> saved = const {}}) async {
    SharedPreferences.setMockInitialValues({'theme_scheme': theme, ...saved});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(1280, 800) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: <Object>[
        sharedPrefsProvider.overrideWithValue(prefs),
        ...extra,
      ].cast(),
      child: Consumer(builder: (_, ref, _) {
        final s = ref.watch(appSchemesProvider);
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.themeData(s.light),
          darkTheme: AppTheme.themeData(s.dark),
          themeMode: s.mode,
          builder: (context, child) => Theme(
              data: lcsTheme(Theme.of(context), ShopColors.watch(ref, context)),
              child: child!),
          home: home,
        );
      }),
    ));
    await t.pump();
    await t.pump();
    return ProviderScope.containerOf(t.element(find.byType(MaterialApp)));
  }

  Future<void> picture(WidgetTester t, String name) async {
    if (_pictures == null) return;
    // Tests draw shadows as black boxes.
    void shadows(bool on) {
      debugDisableShadows = !on;
      void paint(RenderObject o) {
        o.markNeedsPaint();
        o.visitChildren(paint);
      }

      paint(t.binding.renderViews.first);
    }

    shadows(true);
    await t.pump();
    addTearDown(() => debugDisableShadows = true);
    final view = t.binding.renderViews.first;
    await t.runAsync(() async {
      final layer = view.debugLayer! as OffsetLayer;
      final image = await layer.toImage(Offset.zero & view.size * 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_pictures/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    shadows(false);
    await t.pump();
  }

  /// Every word on screen against what is painted behind it: at least 4.5 to 1.
  /// Flutter's own check takes a small button's outline for its words.
  Future<void> everyWordReads(WidgetTester t) async {
    final view = t.binding.renderViews.first;
    final size = view.size; // drawn at 2x
    late ByteData px;
    late int w;
    await t.runAsync(() async {
      final image =
          await (view.debugLayer! as OffsetLayer).toImage(Offset.zero & size * 2);
      w = image.width;
      px = (await image.toByteData())!;
      image.dispose();
    });
    var checked = 0;
    for (final e in find.byType(RichText).hitTestable().evaluate()) {
      final words = (e.widget as RichText).text;
      if (words.toPlainText().trim().isEmpty) continue;
      final box = e.renderObject! as RenderBox;
      final at = (box.localToGlobal(Offset.zero) & box.size)
          .intersect(Offset.zero & size);
      if (at.width < 2 || at.height < 2) continue;
      final seen = <int, int>{};
      // Right around the words: the tests' own font is solid blocks.
      final near = (Offset.zero & size).intersect(at.inflate(2));
      for (var y = (near.top * 2).ceil(); y < (near.bottom * 2).floor(); y++) {
        for (var x = (near.left * 2).ceil(); x < (near.right * 2).floor(); x++) {
          if (at.contains(Offset(x / 2, y / 2))) continue;
          final c = px.getUint32((y * w + x) * 4);
          seen[c] = (seen[c] ?? 0) + 1;
        }
      }
      final back = seen.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      final on = Color((back >> 8) | 0xFF000000);
      words.visitChildren((span) {
        final color = span.style?.color ?? words.style?.color;
        if (color == null) return true;
        final ratio = Scheme.contrast(Color.alphaBlend(color, on), on);
        expect(ratio, greaterThanOrEqualTo(4.5),
            reason: '"${words.toPlainText()}": $color on $on');
        checked++;
        return true;
      });
    }
    expect(checked, greaterThan(3));
  }

  const themes = {'sepiaPaper': 'light', 'oledBlack': 'dark'};

  group('words and outlines', () {
    for (final base in [Scheme.macPaper, Scheme.macInk]) {
      for (final firm in [false, true]) {
        final s = firm ? base.firmed : base;
        final name = '${s.dark ? 'ink' : 'paper'}${firm ? ', firm' : ''}';
        test('$name: every word reads, on every surface', () {
          for (final words in [s.tx, s.t2, s.t3]) {
            for (final on in [s.bg, s.bgRaised, s.s1, s.s2]) {
              expect(Scheme.contrast(words, on),
                  greaterThanOrEqualTo(firm ? 7 : 4.5),
                  reason: '$words on $on');
            }
          }
        });

        for (final accent in AppTheme.accentPresets.entries) {
          test('$name, ${accent.key}: whatever can be used has an outline', () {
            final c = ShopColors.of(s, accent.value);
            final least = firm ? 4.5 : 3.0;
            for (final on in [c.bg, c.card, c.field, c.button, s.s1, s.s2]) {
              expect(Scheme.contrast(c.buttonBorder, on),
                  greaterThanOrEqualTo(least),
                  reason: '$on');
            }
            // Outlines of what is in use or wrong.
            for (final on in [c.bg, c.card, c.field]) {
              expect(Scheme.contrast(c.accent, on), greaterThanOrEqualTo(3));
              expect(Scheme.contrast(shopError(c), on),
                  greaterThanOrEqualTo(4.5));
            }
            // A button that can't be used now.
            expect(Scheme.contrast(c.t2, c.well), greaterThanOrEqualTo(4.5));
            if (firm) {
              for (final (words, on) in [
                (c.tx, c.card), (c.t2, c.card), (c.t2, c.well), //
                (c.onAccent, c.accent), (ShopColors.onSign, c.sign),
              ]) {
                expect(Scheme.contrast(words, on), greaterThanOrEqualTo(7));
              }
            }
            final theme = lcsTheme(AppTheme.themeData(s), c);
            final note = theme.snackBarTheme;
            for (final words in [
              note.contentTextStyle!.color!,
              note.actionTextColor!,
            ]) {
              expect(Scheme.contrast(words, note.backgroundColor!),
                  greaterThanOrEqualTo(4.5));
            }
            Color side(Object? b) => (b! as OutlineInputBorder).borderSide.color;
            expect(side(theme.inputDecorationTheme.enabledBorder), c.buttonBorder);
            expect(
                WidgetStateProperty.resolveAs<BorderSide?>(
                        theme.checkboxTheme.side, {})!
                    .color,
                c.buttonBorder);
            expect(theme.radioTheme.fillColor!.resolve({}), c.buttonBorder);
            expect(theme.outlinedButtonTheme.style!.side!.resolve({})!.color,
                c.buttonBorder);
          });
        }
      }
    }

    test("the iPad's own themes are as they were", () {
      isMac = false;
      expect(SchemeId.sepiaPaper.scheme, same(Scheme.sepiaPaper));
      expect(SchemeId.oledBlack.scheme, same(Scheme.oledBlack));
      expect(Scheme.sepiaPaper.t3, const Color(0x802A2116));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      macIncreaseContrast.value = true;
      expect(c.read(macIncreaseContrastProvider), isFalse);
    });

    for (final MapEntry(key: theme, value: name) in themes.entries) {
      testWidgets('$name: text boxes, check boxes and buttons', (t) async {
        await pump(
          t,
          theme: theme,
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 420,
                child: ShopCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const TextField(
                          decoration: InputDecoration(labelText: 'Address')),
                      const SizedBox(height: 12),
                      const TextField(
                          decoration: InputDecoration(
                              labelText: 'Password',
                              errorText: 'Type a password.')),
                      const SizedBox(height: 12),
                      ShopField(
                          controller: TextEditingController(),
                          hint: 'Search',
                          icon: Icons.search),
                      const SizedBox(height: 12),
                      Row(children: [
                        Checkbox(value: false, onChanged: (_) {}),
                        Checkbox(value: true, onChanged: (_) {}),
                        RadioGroup<int>(
                          groupValue: 1,
                          onChanged: (_) {},
                          child: const Row(children: [
                            Radio(value: 1),
                            Radio(value: 2),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        ShopButton('Cancel', onPressed: () {}),
                        const SizedBox(width: 8),
                        OutlinedButton(
                            onPressed: () {}, child: const Text('Add Folder…')),
                        const SizedBox(width: 8),
                        ShopButton('Save', primary: true, onPressed: () {}),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        await picture(t, 'controls-$name');
      });
    }
  });

  group('Increase Contrast', () {
    testWidgets('both themes change at once, and back', (t) async {
      final messenger = t.binding.defaultBinaryMessenger;
      const channel = MethodChannel('app.spinrack/window');
      var on = false;
      messenger.setMockMethodCallHandler(
          channel, (c) async => c.method == 'increaseContrast' ? on : false);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await followMacDisplay();
      for (final (theme, plain) in [
        ('sepiaPaper', Scheme.macPaper),
        ('oledBlack', Scheme.macInk),
        ('automatic', Scheme.macPaper),
      ]) {
        late Scheme s;
        late ShopColors c;
        await pump(
            t,
            theme: theme,
            Consumer(key: UniqueKey(), builder: (context, ref, _) {
              s = context.scheme;
              c = ShopColors.watch(ref, context);
              return const SizedBox();
            }));
        await t.pumpAndSettle();
        expect(s, same(plain));
        final before = c;
        Future<void> turn(bool to) async {
          on = to;
          await messenger.handlePlatformMessage(
              channel.name,
              channel.codec.encodeMethodCall(MethodCall('increaseContrast', on)),
              (_) {});
          await t.pumpAndSettle();
        }

        await turn(true);
        expect(s.firm, isTrue);
        expect(s.bg, plain.bg);
        for (final (was, now) in [
          (before.t2, c.t2),
          (before.buttonBorder, c.buttonBorder),
          (before.hair, c.hair),
        ]) {
          expect(Scheme.contrast(now, c.card),
              greaterThan(Scheme.contrast(was, c.card)));
        }
        await turn(false);
        expect(s, same(plain));
      }
      on = true; // and one that was on at launch
      await followMacDisplay();
      expect(macIncreaseContrast.value, isTrue);
    });
  });

  group('short messages', () {
    for (final MapEntry(key: theme, value: name) in themes.entries) {
      testWidgets('$name: one small note, whoever says it', (t) async {
        await pump(
          t,
          theme: theme,
          // As in the window: the ink beside the page.
          Row(children: [
            const SizedBox(width: 196, child: ColoredBox(color: Colors.black)),
            Expanded(child: Scaffold(body: Container(key: const Key('page')))),
          ]),
        );
        final page = find.byKey(const Key('page'));
        final context = t.element(page);
        final c = ShopColors.of(context.scheme, AppTheme.accent);
        for (final bar in [
          const SnackBar(content: Text('Diagnostics copied.')),
          noteBar(context, 'Added to Favorites.', undo: () {}),
        ]) {
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(bar);
          await t.pumpAndSettle();
          final note = find.descendant(
              of: find.byType(SnackBar), matching: find.byType(Material)).first;
          expect(t.widget<Material>(note).color, c.closedSign);
          final at = t.getRect(note);
          expect(at.width, lessThanOrEqualTo(440));
          expect(at.left, greaterThan(196));
          expect(at.center.dx, closeTo(t.getRect(page).center.dx, 0.5));
        }
        await picture(t, 'message-$name');
        ScaffoldMessenger.of(context).clearSnackBars();
        await t.pumpAndSettle();
      });
    }
  });

  group('Licenses', () {
    for (final MapEntry(key: theme, value: name) in themes.entries) {
      testWidgets('$name: every one of them, also when a list is broken',
          (t) async {
        LicenseRegistry.reset();
        LicenseRegistry.addLicense(() => Stream.fromIterable([
              const LicenseEntryWithLineBreaks(
                  ['LCS server'], 'MIT License\n\nThe server, freely.'),
              const LicenseEntryWithLineBreaks(['b', 'a'], 'Shared words.'),
            ]));
        LicenseRegistry.addLicense(() => Stream.error('no file'));
        LicenseRegistry.addLicense(() => Stream.fromIterable([
              const LicenseEntryWithLineBreaks(['a'], 'More of a.'),
              for (var i = 0; i < 60; i++)
                LicenseEntryWithLineBreaks(['pkg $i'], 'License $i'),
            ]));
        addTearDown(LicenseRegistry.reset);
        await pump(
            t,
            theme: theme,
            Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showMacLicenses(context),
                        child: const Text('open')))));
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
        expect(find.textContaining('63 pieces'), findsOneWidget);
        expect(find.text('Shared words.'), findsOneWidget);
        expect(find.text('More of a.'), findsOneWidget);
        await t.tap(find.text('LCS server'));
        await t.pump();
        expect(find.text('The server, freely.'), findsOneWidget);
        await picture(t, 'licenses-$name');
        final rows = find.descendant(
            of: find.byType(ListView).first, matching: find.byType(Scrollable));
        await t.scrollUntilVisible(find.text('pkg 59'), 300, scrollable: rows);
        await t.tap(find.text('pkg 59'));
        await t.pump();
        expect(find.text('License 59'), findsOneWidget);
        await everyWordReads(t);
        await t.tap(find.text('Close'));
        await t.pumpAndSettle();
        expect(find.text('LCS server'), findsNothing);
      });
    }
  });

  group('first run', () {
    List<Object> overrides(FakeMacServer mac, FakeComicVine vine) => [
          macServerClientProvider.overrideWithValue(mac),
          vine.override,
          libraryProvider.overrideWith((ref) => Stream.value([
                for (final (i, n) in [
                  'Blue Beetle', 'Crime Does Not Pay', 'Fantastic Comics',
                  'Mystery Men', 'Planet Comics', 'Whiz Comics', 'Wonderworld',
                ].indexed)
                  Series.fromJson({
                    'id': '$i',
                    'name': n,
                    'cover_url': '',
                    'issue_count': 12 + i,
                    'created_at': '2026-01-0${i + 1}T00:00:00Z',
                  })
              ])),
          syncEngineProvider.overrideWithValue(null),
          allSeriesProvider.overrideWithValue(const []),
          coversDirProvider.overrideWithValue(null),
          issueCoverPathsProvider.overrideWith((ref) => Stream.value(const {})),
          activeSourceProvider.overrideWithValue(const ServerSource(
            id: 'mac',
            name: 'This Mac',
            type: SourceType.custom,
            baseUrl: 'http://127.0.0.1:18081',
            authType: AuthType.basic,
          )),
        ];

    for (final MapEntry(key: theme, value: name) in themes.entries) {
      for (final step in MacFirstRunStep.values) {
        testWidgets('$name, ${step.name}: LCS\'s own look, and it reads',
            (t) async {
          final mac = FakeMacServer(macStatus(
            state: 'running',
            urls: ['http://192.168.1.20:18081'],
            scanned: 7,
            total: 7,
            folders: const [
              MacFolder(path: '/Volumes/LongBox/Comics', online: true, hasComics: true),
              MacFolder(path: '/Users/me/Old Comics', online: true, hasComics: false),
              MacFolder(path: '/Volumes/Away', online: false),
            ],
          ));
          await pump(t, const MacFirstRunScreen(),
              theme: theme,
              extra: overrides(mac, FakeComicVine()),
              saved: {macFirstRunStepPref: step.name});
          await t.pump(const Duration(seconds: 1));
          expect(t.takeException(), isNull);
          expect(find.byType(SeriesGridTile), findsNothing);
          expect(find.byType(ShopHeading), findsWidgets);
          await everyWordReads(t);
          await picture(t, 'first-run-${step.index + 1}-$name');
          if (step == MacFirstRunStep.ipad) {
            // The scan code's page, at the window's smallest.
            t.view.physicalSize = const Size(960, 640) * 2;
            await t.tap(find.text('Yes, connect it'));
            await t.pump();
            await t.pump();
            await everyWordReads(t);
            await picture(t, 'first-run-code-$name');
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 12));
        });
      }
    }
  });

  for (final MapEntry(key: theme, value: name) in themes.entries) {
    testWidgets('$name: the drawn steps fit a narrow card', (t) async {
      final mac = FakeMacServer(macStatus());
      await pump(
          t,
          Scaffold(
              body: Center(
                  child: SizedBox(
                      width: 350,
                      child: Column(children: [
                        ShopCard(child: ScanSteps(onUpdate: () {})),
                        const SizedBox(height: 20),
                        const ShopCard(child: VineKeySteps(field: SizedBox())),
                      ])))),
          theme: theme,
          extra: [macServerClientProvider.overrideWithValue(mac)]);
      expect(t.takeException(), isNull);
      // Their colors are checked in setup: here the pictures are made smaller,
      // which that check can't measure.
      await picture(t, 'steps-narrow-$name');
    });
  }

  group('Filter panel', () {
    for (final MapEntry(key: theme, value: name) in themes.entries) {
      testWidgets('$name: every word reads', (t) async {
        final library = [
          for (final (i, (who, by)) in [
            ('Saga', 'Image'), ('Batman', 'DC'), ('Planet Comics', 'Fiction House'),
          ].indexed)
            Series.fromJson({
              'id': '$i',
              'name': who,
              'cover_url': '',
              'publisher': by,
              'writer': 'Writer $i',
              'year': 1940 + i * 30,
              'issue_count': 3,
              'read_count': i,
            }),
        ];
        await pump(
            t,
            theme: theme,
            extra: [
              allSeriesProvider.overrideWithValue(library),
              mirrorLibraryProvider.overrideWith((ref) => Stream.value(
                  [for (final s in library) MirrorSeries(series: s)])),
              macServerClientProvider
                  .overrideWithValue(FakeMacServer(macStatus(state: 'running'))),
            ],
            Scaffold(
                body: Consumer(
                    builder: (context, ref, _) => TextButton(
                        onPressed: () => showMacFilter(context),
                        child: const Text('open')))));
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
        await t.tap(find.text('Publisher'));
        await t.pumpAndSettle();
        await t.tap(find.text('DC'));
        await t.pumpAndSettle();
        await picture(t, 'filters-$name');
        await everyWordReads(t);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 12));
      });
    }
  });

  group('covers in memory', () {
    test('are as sharp as the screen, and no larger', () {
      expect(coverPixels(160, 2), 320);
      expect(coverPixels(67, 1.5), 101);
      expect(coverPixels(900, 2), coverDecodeWidth);
    });

    testWidgets('100 on a shelf, and a new one replaces what is shown',
        (t) async {
      final cache = PaintingBinding.instance.imageCache;
      final max = cache.maximumSizeBytes, size = cache.maximumSize;
      cache
        ..maximumSizeBytes = 2 << 30
        ..clear();
      addTearDown(() => cache
        ..clear()
        ..maximumSizeBytes = max
        ..maximumSize = size);
      final dir = Directory.systemTemp.createTempSync('covers');
      addTearDown(() => dir.deleteSync(recursive: true));
      final png = await t.runAsync(() async {
        final rec = ui.PictureRecorder();
        Canvas(rec).drawColor(const Color(0xFF2277AA), BlendMode.src);
        final image = await rec.endRecording().toImage(700, 1077);
        return (await image.toByteData(format: ui.ImageByteFormat.png))!
            .buffer
            .asUint8List();
      });
      final files = [
        for (var i = 0; i < 100; i++) File('${dir.path}/$i.jpg')..writeAsBytesSync(png!)
      ];
      await pump(
          t,
          Scaffold(
              body: Wrap(children: [
            for (final f in files)
              SizedBox(
                  width: 118,
                  height: 182,
                  child: ShelfCover(file: FileImage(f), url: '')),
          ])));
      for (var i = 0; i < 400 && cache.currentSize < 100; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await t.pump();
      }
      expect(cache.currentSize, 100);
      final mb = cache.currentSizeBytes / (1 << 20);
      debugPrint('100 covers: ${mb.toStringAsFixed(0)} MB, '
          '${(100 * 700 * 1077 * 4 / (1 << 20)).round()} MB at 700 pixels wide');
      expect(mb, lessThan(70));
      evictCover(files.first.path);
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(cache.currentSize, 99);
    });

    testWidgets('closing the window lets go of what is not on screen',
        (t) async {
      final cache = PaintingBinding.instance.imageCache..clear();
      addTearDown(cache.clear);
      await pump(t, const SizedBox());
      final image = await t.runAsync(() async {
        final rec = ui.PictureRecorder();
        Canvas(rec).drawColor(const Color(0xFF2277AA), BlendMode.src);
        return rec.endRecording().toImage(100, 100);
      });
      const channel = MethodChannel('app.spinrack/window');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      onMacWindowClosed = cache.clear;
      addTearDown(() => onMacWindowClosed = null);
      await followMacDisplay();
      final shown = OneFrameImageStreamCompleter(
          Future.value(ImageInfo(image: image!)));
      cache.putIfAbsent('shown', () => shown);
      final listener = ImageStreamListener((_, _) {});
      shown.addListener(listener);
      cache.putIfAbsent(
          'gone',
          () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image.clone()))));
      await t.pump();
      expect(cache.currentSizeBytes, 2 * 40000);
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('windowClosed')),
          (_) {});
      await t.pump();
      expect(cache.currentSizeBytes, 0);
      expect(cache.statusForKey('shown').live, isTrue); // no blank on opening
      shown.removeListener(listener);
    });
  });

}
