import 'package:clock/clock.dart';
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
