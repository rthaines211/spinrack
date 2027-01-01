import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/arc.dart';
import 'package:comic_reader_app/models/comic_info.dart';
import 'package:comic_reader_app/models/reading_progress.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/arc_provider.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/new_look_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/read_tab_provider.dart';
import 'package:comic_reader_app/providers/scan_status_provider.dart';
import 'package:comic_reader_app/screens/read_screen.dart';
import 'package:comic_reader_app/screens/splash_read_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/widgets/cover_flight_route.dart';
import 'package:comic_reader_app/widgets/look_parts.dart';
import 'package:comic_reader_app/widgets/resume_hero_card.dart';
import 'package:comic_reader_app/widgets/splash_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Net extends ConnectivityNotifier {
  _Net(this.online);
  final bool online;
  @override
  bool build() => online;
}

class _Scan extends ScanStatusNotifier {
  _Scan(this.fixed);
  final ScanStatusState fixed;
  @override
  ScanStatusState build() => fixed;
}

const _blue = CoverColor(
    light: 0xFF2E63AB, onLight: 0xFFFFFFFF, dark: 0xFF3A6FB8, onDark: 0xFFFFFFFF);

ReadingProgress _p(String id, {int page = 2, int total = 28}) =>
    ReadingProgress(
        comicId: id, currentPage: page, totalPages: total, issueName: '$id.cbz');

Series _s(String name, {int read = 0}) => Series.fromJson({
      'id': name,
      'name': name,
      'cover_url': '',
      'issue_count': 3,
      'read_count': read,
      'added_at': DateTime.now().toIso8601String(),
    });

SeriesIssue _i(String id, String n, String status) => SeriesIssue(
    id: id, name: 'f$n.cbz', number: n, coverUrl: '', status: status,
    seriesId: 's', seriesName: 'Ultimates');

const _phone = Size(390, 844), _small = Size(320, 568);
const _landscape = Size(1118, 834), _upright = Size(758, 1194);

late ProviderContainer _container;
final _routes = <String?>[];

class _Routes extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.add(route.settings.name);
}

Future<void> _pump(
  WidgetTester t, {
  Size size = _phone,
  double text = 1,
  Scheme scheme = Scheme.whitePaper,
  List<ReadingProgress>? reading,
  List<Series> series = const [],
  String title = 'Saga',
  List<ComicInfoChapter> chapters = const [],
  bool online = true,
  Set<String> onDevice = const {},
  ScanStatusState scan = const ScanStatusState(),
  Map<String, ImageProvider> covers = const {},
  bool orders = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  _routes.clear();
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(() => _Net(online)),
      isCustomSourceProvider.overrideWithValue(true),
      onDeviceProvider.overrideWithValue(
          (comicIds: onDevice, perSeries: <String, int>{})),
      scanStatusProvider.overrideWith(() => _Scan(scan)),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(
          {for (final id in ['a', 'b', 'c', 'd', 'e']) id: 'http://s/cover/$id'})),
      coverImageProvider.overrideWith(
          (ref, url) => covers[url] ?? MemoryImage(Uint8List(3))),
      coverColorProvider.overrideWith((ref, id) => _blue),
      heroComicInfoProvider.overrideWith((ref, id) async => id == 'a'
          ? ComicInfo(
              title: '', series: title, number: '54', pageCount: 28,
              chapters: chapters)
          : null),
      arcsProvider.overrideWith((ref) => Stream.value([
            if (orders)
              const Arc(
                  id: 'mine', name: 'Ultimate Endgame', imageUrl: '',
                  selfContained: null, total: 0, present: 3, source: 'user',
                  publisher: '', startYear: 0, endYear: 0, read: 0,
                  coverUrl: '', lastReadAt: null),
          ])),
      arcIssuesProvider.overrideWith((ref, id) => Stream.value([
            _i('c', '19', 'completed'), _i('d', '20', 'unread'),
            _i('e', '21', 'unread'),
          ])),
      readTabProvider.overrideWith((ref) => Stream.value(ReadTabData(
          continueReading: reading ?? [_p('a'), _p('b')],
          recentSeries: series))),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(scheme),
      navigatorObservers: [_Routes()],
      builder: (context, child) {
        _container = ProviderScope.containerOf(context);
        return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: child!);
      },
      home: const ReadScreen(),
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<ImageProvider> _image(WidgetTester t, int w, int h) async =>
    (await t.runAsync(() async {
      final rec = ui.PictureRecorder();
      Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w * 1.0, h * 1.0),
          Paint()..color = const Color(0xFF2E63AB));
      final image = await rec.endRecording().toImage(w, h);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      return MemoryImage(png!.buffer.asUint8List());
    }))!;

Future<void> _decode(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => newLook = true);
  tearDown(() => newLook = false);

  testWidgets('the comic you are in, one button, and what is up next',
      (t) async {
    final handle = t.ensureSemantics();
    await _pump(t);
    expect(find.byType(SplashReadScreen), findsOneWidget);
    expect(find.byType(ResumeHeroCard), findsNothing);
    expect(find.text('Saga #54'), findsOneWidget);
    expect(find.text('Page 3 of 28, 13 min left'), findsOneWidget);
    expect(find.text('Turn the page'), findsOneWidget);
    expect(find.text('Up next'), findsOneWidget);
    expect(find.bySemanticsLabel('Read b, page 3 of 28'), findsOneWidget);
    expect(t.widget<LookButton>(find.byType(LookButton)).colors,
        const StripeColors(Color(0xFF2E63AB), Colors.white));

    await t.tap(find.bySemanticsLabel('Resume Saga #54, page 3 of 28'));
    await t.pump();
    expect(_routes.last, '/reader');
    handle.dispose();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('not started: Start reading', (t) async {
    await _pump(t, reading: [_p('a', page: 0)]);
    expect(find.text('Start reading'), findsOneWidget);
    expect(find.text('Up next'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a collection names the issue you are in', (t) async {
    await _pump(t, chapters: const [
      ComicInfoChapter(page: 0, title: '"One" Ultimates #1 (2024)'),
      ComicInfoChapter(page: 20, title: '"Two" Ultimates #2 (2024)'),
    ]);
    expect(find.textContaining('Now in Ultimates #1'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the whole first page fits above the tab bar on an iPhone',
      (t) async {
    await _pump(t);
    final button = t.getRect(find.byType(LookButton));
    expect(button.bottom, lessThan(_phone.height - 86));
    expect(t.getRect(find.byType(SplashCover)).top, 0);
    expect(t.getRect(find.byType(SplashCover)).width, 390);
    final scroll = t.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.maxScrollExtent, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('landscape puts the cover beside the words, with Just added',
      (t) async {
    await _pump(t, size: _landscape, series: [_s('Newest')]);
    final cover = t.getRect(find.byType(SplashCover));
    expect(cover.height, _landscape.height);
    expect(t.getRect(find.byType(LookButton)).left, greaterThan(cover.right));
    expect(find.text('Just added'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('upright iPad is the iPhone page, larger; scroll for Just added',
      (t) async {
    await _pump(t, size: _upright, series: [_s('Newest')]);
    expect(t.getRect(find.byType(SplashCover)).width, _upright.width);
    // The title and the top of the covers peek in, so it reads as scrollable.
    final title = find.text('Just added');
    final cover = find.bySemanticsLabel('Open Newest');
    expect(t.getRect(title).bottom, lessThan(_upright.height));
    expect(t.getRect(cover).top, lessThan(_upright.height - 20));
    expect(t.getRect(cover).bottom, greaterThan(_upright.height));
    await t.drag(find.byType(SplashCover), const Offset(0, -400));
    await t.pump();
    expect(t.getRect(cover).bottom, lessThan(_upright.height));
    await t.tap(cover);
    expect(_routes.last, '/series-detail');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('every row has its title above its covers', (t) async {
    for (final size in [_phone, _upright, _landscape]) {
      await _pump(t, size: size, series: [_s('Newest')], orders: true);
      for (final (title, cover) in [
        ('Up next', RegExp('^Read b')),
        ('Ultimate Endgame', RegExp('^Read .*20')),
        if (size != _phone) ('Just added', RegExp('^Open Newest')),
      ]) {
        final words = t.getRect(find.text(title));
        final row = t.getRect(find.bySemanticsLabel(cover).first);
        expect(words.bottom, lessThan(row.top), reason: '$title at $size');
        expect(words.left, row.left, reason: '$title at $size');
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('upright iPad with nothing new fits without scrolling',
      (t) async {
    await _pump(t, size: _upright);
    expect(find.text('Just added'), findsNothing);
    final scroll = t.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.maxScrollExtent, 0);
    await t.pumpWidget(const SizedBox());
  });

  group('everything fits', () {
    const long = 'The Amazing Adventures of the Uncanny Midnight Society: '
        'Deluxe Edition';
    for (final (name, size) in [
      ('iPhone', _phone), ('small iPhone', _small),
      ('iPhone on its side', Size(768, 390)),
      ('iPad landscape', _landscape), ('iPad upright', _upright),
    ]) {
      for (final text in [1.0, 3.2]) {
        testWidgets('$name, long title, text ×$text', (t) async {
          await _pump(t,
              size: size, text: text, title: long, orders: true,
              series: [_s('Newest')]);
          expect(t.takeException(), isNull);
          // Scrolled to the end, the last row clears the bottom.
          final page = find.byType(Scrollable).first;
          final position = t.state<ScrollableState>(page).position;
          position.jumpTo(position.maxScrollExtent);
          await t.pump();
          expect(t.takeException(), isNull);
          expect(find.text('Ultimate Endgame'), findsOneWidget);
          await t.pumpWidget(const SizedBox());
        });
      }
    }
  });

  testWidgets('reading orders start at the next unread issue', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, size: _upright, orders: true);
    expect(find.text('1 of 3 read'), findsOneWidget);
    expect(find.bySemanticsLabel('Read Ultimates #19'), findsNothing);
    expect(find.bySemanticsLabel('Read Ultimates #20'), findsOneWidget);
    handle.dispose();
    await t.pumpWidget(const SizedBox());
  });

  group('the cover', () {
    testWidgets('shows its top, and tells the flight its real shape',
        (t) async {
      final page = await _image(t, 200, 300);
      await _pump(t, covers: {
        for (final url in ['/comics/a/pages/0', 'http://s/cover/a']) url: page
      });
      await _decode(t);
      final anchor = t.widget<CoverAnchor>(find.descendant(
          of: find.byType(SplashCover), matching: find.byType(CoverAnchor)));
      expect(anchor.aspectRatio, closeTo(2 / 3, .01));
      expect(anchor.alignment, Alignment.topCenter);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a landscape one shows its right half, the front', (t) async {
      final page = await _image(t, 300, 200);
      await _pump(t, covers: {'http://s/cover/a': page});
      await _decode(t);
      final raw = t.widget<RawImage>(find.descendant(
          of: find.byType(SplashCover), matching: find.byType(RawImage)));
      expect(raw.alignment, Alignment.topRight);
      expect(raw.fit, BoxFit.cover);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('one that will not load leaves a plain page, still tappable',
        (t) async {
      await _pump(t);
      await _decode(t);
      expect(
          find.descendant(
              of: find.byType(SplashCover),
              matching: find.byIcon(Icons.menu_book_rounded)),
          findsOneWidget);
      await t.tapAt(const Offset(195, 200));
      await t.pump();
      expect(_routes.last, '/reader');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  });

  group('nothing in progress', () {
    testWidgets('new library: pick your first comic, from Library', (t) async {
      await _pump(t, reading: [], series: [_s('Akira'), _s('Saga')]);
      expect(find.text('Pick your first comic'), findsOneWidget);
      await t.tap(find.text('Open Library'));
      expect(_container.read(navigationProvider), NavDestination.library);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('someone who has read before: pick your next', (t) async {
      await _pump(t, reading: [], series: [_s('Akira', read: 3)]);
      expect(find.text('Pick your next comic'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('fits at the largest text, both ways up', (t) async {
      for (final size in [_small, _phone, _landscape]) {
        await _pump(t,
            size: size, text: 3.2, reading: [], series: [_s('A'), _s('B')]);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets('offline with nothing on the device says so', (t) async {
      await _pump(t, online: false, series: [_s('Akira')]);
      expect(find.text('Nothing to read offline'), findsOneWidget);
      expect(find.text('Saga #54'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('the server\'s first scan shows its progress', (t) async {
      await _pump(t,
          reading: [],
          scan: const ScanStatusState(
              phase: ScanPhase.scanning,
              status: ScanStatus(isScanning: true, scanned: 3, total: 10)));
      expect(find.text('Scanning your library…'), findsOneWidget);
      expect(find.text('3 of 10 series'), findsOneWidget);
      expect(find.textContaining('Pick your'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('offline, only what is on the device', (t) async {
    await _pump(t, online: false, onDevice: {'a'});
    expect(find.text('Saga #54'), findsOneWidget);
    expect(find.text('Up next'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('"Old look" brings the old page back at once', (t) async {
    await _pump(t);
    _container.read(newLookProvider.notifier).useOldLook(true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(SplashReadScreen), findsNothing);
    expect(find.byType(ResumeHeroCard), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
