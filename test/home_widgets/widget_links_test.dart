// Where a tap on a widget goes, and where it must not.

import 'dart:async';

import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/app_breadcrumbs.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/widget_sync.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/screens/series_detail_screen.dart';
import 'package:comic_reader_app/screens/stats_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/device_lock.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/services/widgets/widget_links.dart';
import 'package:comic_reader_app/services/widgets/widget_snapshot.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:comic_reader_app/widgets/series_lock.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../privacy/privacy_fakes.dart';
import '../reader/harness.dart' show initReaderTestEnv;
import 'home_widgets_fakes.dart';

void main() {
  late MirrorDatabase db;
  late ProviderContainer c;
  late FakeBridge bridge;
  late FakeLock lock;
  setUpAll(initReaderTestEnv);
  setUp(() {
    newLook = true;
    lock = FakeLock();
    bridge = FakeBridge(null);
  });
  tearDown(() => newLook = false);

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pump(WidgetTester t,
      {bool pro = true,
      SeriesLocks locks = const SeriesLocks(),
      ServerSource source = lcs,
      String? waiting}) async {
    t.view.physicalSize = const Size(834, 1194);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    bridge.waiting = waiting;
    await t.runAsync(() async {
      db = MirrorDatabase(NativeDatabase.memory());
      await seedLibrary(db);
      c = await lockContainer(db: db, lock: lock, sources: [source], prefs: {
        if (!locks.isEmpty) seriesLocksKey(source.id): locks.encode(),
      }, overrides: [
        proProvider.overrideWith(() => TestPro(pro)),
        widgetBridgeProvider.overrideWithValue(bridge),
        coverColorProvider.overrideWith((ref, id) => CoverColor.none),
        onDeviceProvider.overrideWithValue(
            (comicIds: <String>{}, perSeries: <String, int>{})),
        downloadStateProvider
            .overrideWith((_) => Stream.value(const DownloadManagerState())),
        syncEngineProvider.overrideWithValue(null),
      ]);
    });
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        theme: AppTheme.themeData(Scheme.whitePaper),
        builder: (context, child) =>
            LockKeeper(navigator: navigatorKey, child: child!),
        home: const Text('Shell'),
      ),
    ));
    await settle(t);
    await t.runAsync(WidgetLinks(c).start);
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Uri url) async {
    bridge.tap!('$url');
    await settle(t);
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    c.dispose();
    await t.pump(const Duration(seconds: 1));
    unawaited(t.runAsync(db.close));
    // The pages opened ask a server that never answers, for ten seconds.
    await t.pump(const Duration(seconds: 11));
    // The first cover asked for has the image cache clean up ten seconds later,
    // and that waits up to ten more for its database.
    await t.pump(const Duration(seconds: 11));
  }

  Uri read(String id, {String source = 'g'}) =>
      widgetLink('read', id: id, source: source);
  ReaderScreen reader(WidgetTester t) =>
      t.widget<ReaderScreen>(find.byType(ReaderScreen, skipOffstage: false));
  final anyReader = find.byType(ReaderScreen, skipOffstage: false);

  testWidgets('Keep reading opens the comic at its page', (t) async {
    await pump(t);
    await tap(t, read('bone-1'));
    expect(reader(t).comicId, 'bone-1');
    expect(reader(t).initialPage, 5);
    expect(c.read(navigationProvider), NavDestination.read);
    await done(t);
  });

  testWidgets('the tap that started the app', (t) async {
    await pump(t, waiting: '${read('bone-1')}');
    expect(reader(t).comicId, 'bone-1');
    await done(t);
  });

  testWidgets('one tap handed over twice opens one reader', (t) async {
    await pump(t);
    bridge.tap!('${read('bone-1')}');
    await tap(t, read('bone-1'));
    expect(anyReader, findsOneWidget);
    await done(t);
  });

  testWidgets('a comic already open stays as it is', (t) async {
    await pump(t);
    c.read(appBreadcrumbsProvider.notifier)
        .readerOpened(comicId: 'bone-1', totalPages: 20, initialPage: 5);
    navigatorKey.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('Reading Bone')));
    await settle(t);
    await tap(t, read('bone-1'));
    expect(find.text('Reading Bone'), findsOneWidget);
    expect(anyReader, findsNothing);
    await done(t);
  });

  for (final (what, url) in [
    ('another server', read('bone-1', source: 'other')),
    ('a comic that is finished', read('bone-2')),
    ('no comic at all', widgetLink('read')),
    ('a place that does not exist', widgetLink('nowhere')),
  ]) {
    testWidgets('$what: Read, and no reader', (t) async {
      await pump(t);
      c.read(navigationProvider.notifier).go(NavDestination.library);
      await tap(t, url);
      expect(anyReader, findsNothing);
      expect(c.read(navigationProvider), NavDestination.read);
      await done(t);
    });
  }

  testWidgets('a locked comic does not open, or say why', (t) async {
    await pump(t, locks: const SeriesLocks(ids: {'saga'}));
    await tap(t, read('saga-1'));
    expect(anyReader, findsNothing);
    expect(find.text('Shell'), findsOneWidget);
    await tap(t, widgetLink('series', id: 'saga', source: 'g'));
    expect(find.byType(SeriesDetailScreen), findsNothing);
    expect(lock.asked, isEmpty);
    await done(t);
  });

  testWidgets('Just added opens the series', (t) async {
    await pump(t);
    await tap(t, widgetLink('series', id: 'bone', source: 'g'));
    expect(
        t.widget<SeriesDetailScreen>(find.byType(SeriesDetailScreen)).seriesId,
        'bone');
    expect(c.read(navigationProvider), NavDestination.library);
    await done(t);
  });

  testWidgets('Your week and Streak open Stats', (t) async {
    await pump(t);
    await tap(t, widgetLink('stats'));
    expect(find.byType(StatsScreen), findsOneWidget);
    await done(t);
  });

  testWidgets('without Pro every tap opens the Pro page', (t) async {
    await pump(t, pro: false);
    for (final url in [widgetLink('pro'), read('bone-1'), widgetLink('stats')]) {
      await tap(t, url);
      expect(find.byType(ProSheet), findsOneWidget, reason: '$url');
      expect(find.text(widgetsArePro), findsOneWidget);
      expect(anyReader, findsNothing);
    }
    await done(t);
  });

  testWidgets('See Pro with Pro: an old widget. It goes to Read', (t) async {
    await pump(t);
    await tap(t, widgetLink('pro'));
    expect(find.byType(ProSheet), findsNothing);
    expect(find.text('Shell'), findsOneWidget);
    await done(t);
  });

  group('Continue reading, from Siri or Shortcuts,', () {
    final go = widgetLink('continue');

    /// What Keep reading would show: the first that nothing hides.
    Future<List<String>> inOrder(WidgetTester t) async => (await t.runAsync(
            () => db.watchReadingList().first))!
        .map((p) => p.comicId)
        .toList();

    testWidgets('opens the comic read last', (t) async {
      await pump(t);
      final first = (await inOrder(t)).first;
      await tap(t, go);
      expect(reader(t).comicId, first);
      await done(t);
    });

    testWidgets('starts the app with it', (t) async {
      await pump(t, waiting: '$go');
      expect(reader(t).comicId, (await inOrder(t)).first);
      await done(t);
    });

    testWidgets('is free', (t) async {
      await pump(t, pro: false);
      await tap(t, go);
      expect(find.byType(ProSheet), findsNothing);
      expect(anyReader, findsOneWidget);
      await done(t);
    });

    for (final open in [false, true]) {
      testWidgets(
          'passes over a locked comic, its lock ${open ? 'open' : 'closed'}',
          (t) async {
        await pump(t);
        final order = await inOrder(t);
        final series = (await t.runAsync(() => db.watchLibrary().first))!
            .firstWhere((m) => m.series.id == order.first.split('-').first)
            .series;
        c.read(seriesLocksProvider.notifier).setLocked(series, true);
        if (open) {
          await t.runAsync(() => c.read(locksOpenProvider.notifier).open('x'));
        }
        await tap(t, go);
        expect(reader(t).comicId, order[1]);
        await done(t);
      });
    }

    testWidgets('passes over a comic read privately', (t) async {
      await pump(t);
      final order = await inOrder(t);
      c.read(privateReadingProvider.notifier).savePlace(order.first, 7, 20);
      await settle(t);
      await tap(t, go);
      expect(reader(t).comicId, order[1]);
      await done(t);
    });

    testWidgets('with every comic locked: Read, and nothing said', (t) async {
      await pump(t,
          locks: const SeriesLocks(ids: {'saga', 'bone', 'monstress', 'akira'}));
      c.read(navigationProvider.notifier).go(NavDestination.library);
      await tap(t, go);
      expect(anyReader, findsNothing);
      expect(lock.asked, isEmpty);
      expect(c.read(navigationProvider), NavDestination.read);
      await done(t);
    });

    testWidgets('leaves a comic that is open alone', (t) async {
      await pump(t);
      c.read(appBreadcrumbsProvider.notifier)
          .readerOpened(comicId: 'saga-1', totalPages: 20, initialPage: 5);
      navigatorKey.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const Text('Reading Saga')));
      await settle(t);
      await tap(t, go);
      expect(find.text('Reading Saga'), findsOneWidget);
      expect(anyReader, findsNothing);
      await done(t);
    });
  });

  testWidgets('other addresses do nothing', (t) async {
    await pump(t);
    c.read(navigationProvider.notifier).go(NavDestination.library);
    await tap(t, Uri.parse('https://example.com/read?id=bone-1&source=g'));
    expect(c.read(navigationProvider), NavDestination.library);
    await done(t);
  });

  testWidgets('a widget for another comic takes the cover off a locked one',
      (t) async {
    await pump(t, locks: const SeriesLocks(ids: {'saga'}));
    await t.runAsync(() => c.read(locksOpenProvider.notifier).open('x'));
    navigatorKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const SeriesDetailScreen(seriesId: 'saga')));
    await settle(t);
    lock.answer = UnlockResult.no;
    for (final s in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
      await t.pump();
    }
    await settle(t);
    expect(find.byType(LockCover), findsOneWidget);
    await tap(t, widgetLink('library'));
    await settle(t);
    expect(find.byType(LockCover), findsNothing);
    expect(find.text('Shell'), findsOneWidget);
    expect(c.read(locksOpenProvider), isFalse);
    await done(t);
  });
}
