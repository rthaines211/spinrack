import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/models/reading_progress.dart';
import 'package:comic_reader_app/models/reading_session.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/stats_summary.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/read_tab_provider.dart';
import 'package:comic_reader_app/providers/stats_provider.dart';
import 'package:comic_reader_app/screens/stats_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/look_stats.dart';
import 'package:comic_reader_app/widgets/splash_cover.dart';
import 'package:comic_reader_app/widgets/stats_share_card.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider_test.dart' show FakeProStore;

final _pixel = MemoryImage(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));

/// Covers that don't go through [coverImageProvider] fail at once. Otherwise
/// the real cache looks for a directory (path_provider has no plugin here), and
/// on a busy computer that error lands in whichever test is running.
class _NoImages extends Fake implements BaseCacheManager {
  @override
  Stream<FileResponse> getFileStream(String url,
          {String? key,
          Map<String, String>? headers,
          bool withProgress = false}) =>
      Stream.error(Exception('no images in tests'));
}

ReadingSession _session(int daysAgo, int pages, {int id = 0}) {
  final now = DateTime.now();
  return ReadingSession(
      id: id,
      comicId: 'c$daysAgo',
      seriesId: 's$daysAgo',
      seriesName: 'Series $daysAgo',
      comicName: 'Series $daysAgo 01.cbz',
      coverUrl: '',
      startedAt: DateTime(now.year, now.month, now.day - daysAgo, 0, 1),
      pagesRead: pages,
      durationS: pages * 30);
}

StatsSummary _summary({int pages = 1148, int current = 6}) => StatsSummary(
      allTime: PeriodStats(
          pagesRead: pages,
          issuesFinished: 41,
          seriesCompleted: 7,
          timeReadS: 34440),
      thisWeek: const PeriodStats(
          pagesRead: 0, issuesFinished: 0, seriesCompleted: 0, timeReadS: 0),
      thisMonth: const PeriodStats(
          pagesRead: 0, issuesFinished: 0, seriesCompleted: 0, timeReadS: 0),
      pagesPerDay: const [],
      topGenres: const [NameCount(name: 'Horror', count: 412)],
      topPublishers: const [NameCount(name: 'Harvey', count: 366)],
      topWriters: const [],
      topSeries: const [
        SeriesPages(
            seriesId: 's0',
            name: 'Series 0',
            pages: 366,
            timeReadS: 1,
            coverUrl: '/x'),
      ],
      avgSessionS: 1260,
      completionRate:
          const CompletionRate(started: 9, completed: 7, ratePercent: 77),
      streak: StreakStats(current: current, longest: 19),
      hourHistogram: [
        for (var h = 0; h < 24; h++) HourPages(hour: h, pages: h == 21 ? 9 : 1)
      ],
    );

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class _History extends StatsHistoryNotifier {
  final StatsHistoryState start;
  int more = 0;
  _History(this.start);
  @override
  StatsHistoryState build() => start;
  @override
  Future<void> loadMore() async => more++;
}

class _Mirror extends Fake implements MirrorDatabase {
  final ReadingProgress? progress;
  _Mirror(this.progress);
  @override
  Stream<ReadingProgress?> watchComicProgress(String id) =>
      Stream.value(progress);
}

Future<_History> _pump(WidgetTester t,
    {Widget home = const StatsScreen(),
    Size size = const Size(600, 900),
    double text = 1,
    List<ReadingSession>? sessions,
    StatsSummary? summary,
    Object? error,
    StatsHistoryState? history,
    ReadingProgress? progress,
    List<Series> recent = const [],
    bool pro = false}) async {
  newLook = true;
  addTearDown(() => newLook = false);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({if (pro) 'pro_unlocked': true});
  final prefs = await SharedPreferences.getInstance();
  final read = sessions ?? [_session(0, 14), _session(1, 65), _session(3, 20)];
  final notifier = _History(history ??
      StatsHistoryState(sessions: read, total: read.length));
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      proStoreProvider.overrideWithValue(FakeProStore()),
      if (pro) connectivityProvider.overrideWith(_Online.new),
      coverImageProvider.overrideWith((ref, url) => _pixel),
      coverColorProvider.overrideWith((ref, id) => CoverColor.none),
      issueCoverPathsProvider.overrideWith((_) => Stream.value(const {})),
      statsSummaryProvider.overrideWith((ref) async =>
          error == null ? summary ?? _summary() : throw error),
      recentSessionsProvider.overrideWith((ref) async => read),
      statsHistoryProvider.overrideWith(() => notifier),
      sessionIssuesProvider.overrideWith((ref, ids) async => {
            for (final id in ids.split('\n'))
              id: SeriesIssue(
                  id: id,
                  name: 'x.cbz',
                  number: '7',
                  coverUrl: '',
                  status: 'unread'),
          }),
      mirrorDbProvider.overrideWithValue(_Mirror(progress)),
      readTabProvider.overrideWith((ref) => Stream.value(ReadTabData(
          continueReading: const [], recentSeries: recent, stats: _summary()))),
    ],
    child: MaterialApp(
      theme: AppTheme.themeData(Scheme.whitePaper),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: home,
    ),
  ));
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  return notifier;
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() => CachedNetworkImageProvider.defaultCacheManager = _NoImages());

  testWidgets('hours follow the 24-hour setting', (t) async {
    addTearDown(t.platformDispatcher.clearAllTestValues);
    Future<void> open() async {
      await _pump(t, size: const Size(600, 2400));
      await t.tap(find.text('All time'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }

    await open();
    expect(find.textContaining('9 PM', findRichText: true), findsWidgets);
    await _close(t);
    t.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    await open();
    expect(find.textContaining('21:00', findRichText: true), findsWidgets);
    expect(find.textContaining(' PM', findRichText: true), findsNothing);
    await _close(t);
  });

  testWidgets('the week: a panel for each day read, then its numbers',
      (t) async {
    final handle = t.ensureSemantics();
    await _pump(t);
    expect(find.byType(PanelPage), findsOneWidget);
    expect(find.bySemanticsLabel('Today, 14 pages, Series 0 #7'), findsOne);
    expect(find.bySemanticsLabel('Yesterday, 65 pages, Series 1 #7'),
        findsNothing); // a day in the week goes by its name
    expect(find.text('99 pages'), findsOneWidget);
    expect(find.text('6 days'), findsOneWidget);
    expect(find.text('in a row, best is 19'), findsOneWidget);
    handle.dispose();
    await _close(t);
  });

  testWidgets('All time swaps the page for the totals', (t) async {
    await _pump(t);
    await t.tap(find.text('All time'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(PanelPage), findsNothing);
    expect(find.text('1,148'), findsOneWidget);
    expect(find.text('issues finished'), findsOneWidget);
    await _close(t);
  });

  testWidgets('What you read says when a list has nothing', (t) async {
    await _pump(t, size: const Size(1194, 834));
    expect(find.text('Horror'), findsOneWidget);
    await t.tap(find.text('Writers'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Your comics list no writers.'), findsOneWidget);
    await _close(t);
  });

  testWidgets('nothing read this week, but plenty before', (t) async {
    await _pump(t, sessions: const [], summary: _summary(current: 0));
    expect(find.text('Nothing read in the last 7 days.'), findsOneWidget);
    expect(find.text('your longest streak'), findsOneWidget);
    expect(find.byTooltip('Share your week'), findsNothing);
    await _close(t);
  });

  testWidgets('nothing read ever', (t) async {
    await _pump(t, sessions: const [], summary: _summary(pages: 0, current: 0));
    expect(find.text('Your page is blank'), findsOneWidget);
    expect(find.text('Pick a comic'), findsOneWidget);
    await _close(t);
  });

  testWidgets('a server that does not answer', (t) async {
    await _pump(t, error: StateError('down'));
    expect(find.text('Try again'), findsOneWidget);
    await _close(t);
  });

  testWidgets('without Pro: the week line, an example page and the offer',
      (t) async {
    isStore = true;
    addTearDown(() => isStore = false);
    await _pump(t, recent: [
      for (var i = 0; i < 4; i++)
        Series.fromJson(
            {'id': 's$i', 'name': 'S$i', 'cover_url': '/$i', 'issue_count': 1}),
    ]);
    expect(find.text('Draw your week'), findsOneWidget);
    expect(find.text('Example'), findsOneWidget);
    expect(find.textContaining('6 day streak.'), findsOneWidget);
    await t.tap(find.text('See SpinRack Pro'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Restore purchases'), findsOneWidget);
    await _close(t);
  });

  for (final (name, size) in const [
    ('small phone', Size(320, 568)),
    ('phone on its side', Size(700, 360)),
    ('iPad upright', Size(834, 1194)),
    ('iPad on its side', Size(1194, 834)),
  ]) {
    for (final text in [1.0, 2.6]) {
      testWidgets('fits a $name at text ×$text', (t) async {
        // One day is the biggest panel, seven the smallest.
        await _pump(t,
            size: size,
            text: text,
            sessions: [for (var d = 0; d < 7; d++) _session(d, 3 + d * 40)]);
        expect(t.takeException(), isNull);
        await t.drag(find.byType(Scrollable).last, const Offset(0, -500));
        await t.pump();
        expect(t.takeException(), isNull);
        await _close(t);
      });
    }
  }

  testWidgets('the shared picture has numbers and no names or covers',
      (t) async {
    await _pump(t);
    await t.tap(find.byTooltip('Share your week'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    final card = find.byType(LookShareCard);
    expect(card, findsOneWidget);
    expect(
        find.descendant(of: card, matching: find.byType(SplashCover)),
        findsNothing);
    final words = [
      for (final w in t.widgetList<Text>(
          find.descendant(of: card, matching: find.byType(Text))))
        w.data ?? w.textSpan!.toPlainText(),
    ];
    expect(words, contains('99 pages'));
    expect(words.join(' ').toLowerCase(), isNot(contains('series')));
    final widget = t.widget<LookShareCard>(card);
    Uint8List? png;
    unawaited(renderStatsCardPng(t.element(card), _summary(), Colors.amber,
            card: widget)
        .then((v) => png = v));
    for (var i = 0; i < 20 && png == null; i++) {
      await t.pump();
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(png!.length, greaterThan(1000));
    expect(t.takeException(), isNull);
    await _close(t);
  });

  group('reading history', () {
    testWidgets('by day, and the comic you are in opens where you left it',
        (t) async {
      await _pump(t,
          home: const LookHistoryScreen(),
          progress: ReadingProgress(
              comicId: 'c0', currentPage: 13, totalPages: 36));
      expect(find.text('Keep reading'), findsOneWidget);
      expect(find.text('Page 14 of 36'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('65 pages'), findsWidgets);
      await _close(t);
    });

    testWidgets('a finished comic offers its series', (t) async {
      await _pump(t, home: const LookHistoryScreen());
      expect(find.text('Open the series'), findsOneWidget);
      await _close(t);
    });

    testWidgets('the end of the list asks for more', (t) async {
      final h = await _pump(t,
          home: const LookHistoryScreen(),
          history: StatsHistoryState(
              sessions: [_session(0, 5)], total: 40));
      await t.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await t.pump();
      expect(h.more, greaterThan(0));
      await _close(t);
    });

    testWidgets('empty', (t) async {
      await _pump(t, home: const LookHistoryScreen(), sessions: const []);
      expect(find.text('No pages yet'), findsOneWidget);
      await _close(t);
    });
  });

  group('ratings', () {
    const reviews = MethodChannel('dev.britannio.in_app_review');
    const shares = MethodChannel('dev.fluttercommunity.plus/share');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    late int asks;
    late String shareResult;

    setUp(() {
      isStore = true;
      asks = 0;
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(reviews, (call) async {
        if (call.method == 'requestReview') asks++;
        return true;
      });
      m.setMockMethodCallHandler(shares, (_) async => shareResult);
      m.setMockMethodCallHandler(
          paths, (_) async => Directory.systemTemp.path);
    });
    tearDown(() {
      isStore = false;
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final c in [reviews, shares, paths]) {
        m.setMockMethodCallHandler(c, null);
      }
    });

    Future<void> week(WidgetTester t, int days, {Widget? home}) => _pump(t,
        home: home ?? const LookStatsPage(),
        pro: true,
        sessions: [for (var d = 0; d < days; d++) _session(d, 20)]);

    // The app's version comes from the platform.
    Future<void> answers(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }
    }

    testWidgets('a full week asks once it has been looked at', (t) async {
      await week(t, 7);
      expect(asks, 0);
      await t.pump(const Duration(seconds: 3));
      await answers(t);
      expect(asks, 1);
      await _close(t);
    });

    testWidgets('six days do not', (t) async {
      await week(t, 6);
      await t.pump(const Duration(seconds: 4));
      await answers(t);
      expect(asks, 0);
      await _close(t);
    });

    testWidgets('nor a page behind another tab, until it shows', (t) async {
      final tab = ValueNotifier(0);
      await week(t, 7,
          home: ValueListenableBuilder(
              valueListenable: tab,
              builder: (_, i, _) => IndexedStack(
                  index: i, children: const [Text('Read'), LookStatsPage()])));
      await t.pump(const Duration(seconds: 4));
      await answers(t);
      expect(asks, 0);
      tab.value = 1;
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      await answers(t);
      expect(asks, 1);
      await _close(t);
    });

    for (final (result, noted) in [('com.apple.Mail', true), ('', false)]) {
      testWidgets(noted ? 'sharing ends with a way to rate' : 'a cancelled share says nothing',
          (t) async {
        shareResult = result;
        await week(t, 3);
        await t.tap(find.byTooltip('Share your week'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        await t.tap(find.text('Share'));
        for (var i = 0; i < 12; i++) {
          await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)));
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Rate SpinRack'), noted ? findsOneWidget : findsNothing);
        expect(find.text('Share your week'), noted ? findsNothing : findsOneWidget);
        expect(asks, 0);
        await t.pump(const Duration(seconds: 6));
        await _close(t);
      });
    }
  });
}
