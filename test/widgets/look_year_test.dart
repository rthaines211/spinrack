import 'dart:ui' show PictureRecorder;

import 'package:clock/clock.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/services/film_writer.dart';
import 'package:flutter/services.dart';
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/providers/comic_year_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/comic_year.dart';
import 'package:comic_reader_app/widgets/look_shelf.dart';
import 'package:comic_reader_app/widgets/look_stats.dart';
import 'package:comic_reader_app/widgets/splash_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;

NameCount _n(String name, int count) => NameCount(name: name, count: count);

/// With [taste], the comics say who made them and what they are.
ComicYear _year(int year,
        {int finished = 41, int streak = 12, bool taste = false}) =>
    ComicYear(
      genres: [if (taste) ...[_n('Horror', 900), _n('Science Fiction', 500), _n('Crime', 200), _n('War', 1)]],
      publishers: [if (taste) _n('Lantern House Publishing', 900)],
      writers: [if (taste) ...[_n('Wilhelmina Featherstonehaugh', 900), _n('Bo Ray', 30)]],
      artists: [if (taste) _n('Cy Dow', 900)],
      year: year,
      pages: 4321,
      seconds: 72 * 3600 + 300,
      finished: finished,
      streak: streak,
      months: const [120, 310, 90, 402, 515, 280, 610, 700, 333, 822, 91, 48],
      topSeries: const [
        SeriesPages(
            seriesId: 'a', name: 'Moth Season', pages: 900, timeReadS: 1, coverUrl: '/a'),
        SeriesPages(
            seriesId: 'b', name: 'Night Ferry', pages: 700, timeReadS: 1, coverUrl: '/b'),
      ],
    );

Future<void> _pump(WidgetTester t, List<ComicYear>? years,
    {Size size = const Size(600, 1100), double text = 1}) async {
  newLook = true;
  addTearDown(() => newLook = false);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      proStoreProvider.overrideWithValue(FakeProStore()),
      comicYearsProvider
          .overrideWith((ref) async => years ?? (throw StateError('down'))),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: const LookYearPage(),
    ),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

List<String> _cardWords(WidgetTester t) => [
      for (final w in t.widgetList<Text>(find.descendant(
          of: find.byType(YearShareCard), matching: find.byType(Text))))
        w.data ?? w.textSpan!.toPlainText(),
    ];

Future<void> _picture(WidgetTester t) async {
  await t.tap(find.text('Picture'));
  await t.pump();
}

/// Takes the pictures the app would hand to Apple's encoder.
class FakeFilmWriter extends FilmWriter {
  FakeFilmWriter({this.failAt});
  final int? failAt;
  final log = <String>[];
  int frames = 0;

  @override
  Future<void> start(String path,
      {required int width, required int height, required int fps}) async {
    log.add('start $width x $height at $fps');
  }

  @override
  Future<void> add(Uint8List rgba) async {
    if (frames == failAt) throw PlatformException(code: 'film');
    frames++;
  }

  @override
  Future<void> finish() async => log.add('finish');

  @override
  Future<void> cancel() async => log.add('cancel');
}

void main() {
  testWidgets('the year, read out as one', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, [_year(2026)]);
    expect(find.text('Your 2026 in comics'), findsOneWidget);
    expect(find.text('4,321'), findsOneWidget);
    expect(
        find.bySemanticsLabel('41 comics finished, 4,321 pages, '
            'best month October'),
        findsOneWidget);
    expect(find.text('Most in October, 72h in all, 12 days in a row at best'),
        findsOneWidget);
    expect(find.text('What you read'), findsNothing);
    expect(find.text('2025'), findsNothing);
    handle.dispose();
    await _close(t);
  });

  testWidgets('who and what come first when the comics say', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, [_year(2026, taste: true)], size: const Size(600, 1800));
    expect(
        find.bySemanticsLabel('top writer Wilhelmina Featherstonehaugh, '
            'top publisher Lantern House Publishing, '
            'top genres Horror, Science Fiction, Crime, '
            '41 comics finished, 4,321 pages'),
        findsOneWidget);
    expect(find.text('Time reading'), findsNothing);
    expect(find.text('Bo Ray'), findsOneWidget);
    await t.tap(find.text('Artists'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Cy Dow'), findsOneWidget);
    await t.tap(find.text('Share your 2026'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('It shows what you like. It names none of your comics.'),
        findsOneWidget);
    await _picture(t);
    expect(_cardWords(t), contains('Lantern House Publishing'));
    expect(_cardWords(t).join(' '), isNot(contains('Moth Season')));
    expect(t.takeException(), isNull);
    handle.dispose();
    await _close(t);
  });

  testWidgets('January opens on last year, and the other is a tap away',
      (t) async {
    await withClock(Clock.fixed(DateTime(2027, 1, 14)), () async {
      await _pump(t, [_year(2027), _year(2026)]);
      expect(find.text('Your 2026 in comics'), findsOneWidget);
      await t.tap(find.text('2027'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Your 2027 in comics'), findsOneWidget);
    });
    await _close(t);
  });

  testWidgets('the picture names series only when asked, and has no covers',
      (t) async {
    await _pump(t, [_year(2026)]);
    await t.tap(find.text('Share your 2026'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await _picture(t);
    expect(_cardWords(t), contains('My 2026 in comics'));
    expect(_cardWords(t).join(' '), isNot(contains('Moth Season')));
    await t.tap(find.text('Name my top series'));
    await t.pump();
    expect(_cardWords(t), contains('1. Moth Season'));
    expect(find.text('It names the series you read most.'), findsOneWidget);
    for (final picture in [SplashCover, LookPicture, Image]) {
      expect(
          find.descendant(
              of: find.byType(YearShareCard), matching: find.byType(picture)),
          findsNothing);
    }
    expect(t.takeException(), isNull);
    await _close(t);
  });

  test('the film says the same, and names series only when asked', () {
    final film = YearFilm(_year(2026, taste: true));
    expect(film.words, [
      'My 2026 in comics',
      'Top writer: Wilhelmina Featherstonehaugh, Bo Ray',
      'Top publisher: Lantern House Publishing',
      'Top genres: Horror, Science Fiction, Crime',
      'Top artist: Cy Dow',
      '41 comics finished, 4,321 pages',
      'SpinRack, comic reader for iPhone and iPad',
    ]);
    expect(YearFilm(_year(2026)).words.join(' '),
        allOf(contains('Best month: October'), contains('12 days in a row')));
    expect(YearFilm(_year(2026, taste: true), names: true).words,
        contains('Most read: Moth Season, Night Ferry'));
    // Instagram stories cut a video at a minute.
    expect(YearFilm(_year(2026, taste: true), names: true).length,
        lessThan(30));
  });

  testWidgets('every scene draws, whatever the names', (t) async {
    NameCount n(String s) => _n(s, 3);
    final odd = ComicYear(
        year: 2026, pages: 1, seconds: 1, finished: 1, streak: 1,
        months: const [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        topSeries: const [
          SeriesPages(seriesId: 'a', name: '宝石の国', pages: 0, timeReadS: 1, coverUrl: '/a'),
        ],
        genres: [n('X'), n('Bandes dessinées franco-belges'), n('SF'), n('Y')],
        publishers: [n('Pneumonoultramicroscopicsilicovolcanoconiosis Press')],
        writers: [n('市川春子')],
        artists: [n('A')]);
    for (final film in [
      YearFilm(odd, names: true),
      YearFilm(_year(2026)),
      YearFilm(_year(2026, finished: 0, streak: 1)),
      YearFilm(_year(2026, taste: true), names: true),
    ]) {
      for (var at = 0.0; at < film.length + 1; at += .13) {
        final r = PictureRecorder();
        film.paint(Canvas(r), const Size(360, 640), at);
        r.endRecording().dispose();
      }
      film.dispose();
    }
  });

  testWidgets('the video: every picture in order, stopped, and failed',
      (t) async {
    await t.runAsync(() async {
      final times = <double>[];
      Future<bool> make(FilmWriter w, {bool Function()? stop}) => makeFilm(w,
          path: 'x.mp4', length: 1, width: 9, height: 16, fps: 10, poster: .9,
          paint: (_, _, at) => times.add(at), stop: stop);
      final whole = FakeFilmWriter();
      expect(await make(whole), isTrue);
      expect(whole.log, ['start 9 x 16 at 10', 'finish']);
      expect(whole.frames, 10);
      // It opens on its title, not on an empty page.
      expect(times.take(3), [.9, .1, .2]);

      final stopped = FakeFilmWriter();
      expect(await make(stopped, stop: () => stopped.frames == 4), isFalse);
      expect(stopped.log.last, 'cancel');

      final failed = FakeFilmWriter(failAt: 2);
      await expectLater(make(failed), throwsA(isA<PlatformException>()));
      expect(failed.log.last, 'cancel');
    });
  });

  testWidgets('the poster plays it, a tap goes on, a hold waits', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, [_year(2026, taste: true)]);
    await t.tap(find.bySemanticsLabel('Play your 2026'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(LookYearFilmPage), findsOneWidget);
    expect(find.bySemanticsLabel('My 2026 in comics'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    final writer = find.bySemanticsLabel(RegExp('Top writer'));
    expect(writer, findsOneWidget);
    final hold = await t.startGesture(t.getCenter(writer));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(seconds: 9));
    expect(writer, findsOneWidget);
    await hold.up();
    await t.pump();
    await t.tap(writer);
    await t.pump();
    final publisher = find.bySemanticsLabel(RegExp('Top publisher'));
    expect(publisher, findsOneWidget);
    await t.tapAt(t.getTopLeft(publisher) + const Offset(20, 200));
    await t.pump();
    expect(writer, findsOneWidget);
    await t.pump(const Duration(seconds: 30));
    expect(find.bySemanticsLabel(RegExp('SpinRack, comic')), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Close'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(LookYearFilmPage), findsNothing);
    expect(t.takeException(), isNull);
    handle.dispose();
    await _close(t);
  });

  testWidgets('the Mac and Android have no video to share', (t) async {
    isAndroid = true;
    addTearDown(() => isAndroid = false);
    await _pump(t, [_year(2026)]);
    await t.tap(find.text('Share your 2026'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Video'), findsNothing);
    expect(find.byType(YearShareCard), findsOneWidget);
    await _close(t);
  });

  testWidgets('nothing read, and a server that does not answer', (t) async {
    await _pump(t, const []);
    expect(find.text('Your year is blank'), findsOneWidget);
    await _close(t);
    await _pump(t, null);
    expect(find.text('Try again'), findsOneWidget);
    await _close(t);
  });

  for (final (name, size) in const [
    ('small phone', Size(320, 568)),
    ('phone on its side', Size(700, 360)),
    ('iPad on its side', Size(1194, 834)),
  ]) {
    for (final text in [1.0, 2.6]) {
      testWidgets('fits a $name at text ×$text', (t) async {
        for (final y in [
          _year(2026),
          _year(2026, taste: true),
          _year(2026, finished: 0, streak: 1),
          _year(2026, finished: 0, taste: true),
        ]) {
          await _pump(t, [y, _year(2025)], size: size, text: text);
          expect(t.takeException(), isNull);
          await t.drag(find.byType(Scrollable).last, const Offset(0, -500));
          await t.pump();
          expect(t.takeException(), isNull);
          await _close(t);
        }
      });
    }
  }
}
