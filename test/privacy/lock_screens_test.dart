// The lock as it shows: its page, the Library's button and section, the menus and the cover.

import 'dart:async';

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/private_reading_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/screens/locked_series_screen.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/screens/series_detail_screen.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/device_lock.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:comic_reader_app/widgets/issue_list_view.dart';
import 'package:comic_reader_app/widgets/look_series.dart';
import 'package:comic_reader_app/widgets/look_settings.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:comic_reader_app/widgets/series_lock.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../reader/harness.dart' show initReaderTestEnv;
import 'privacy_fakes.dart';

class _NoPro extends ProNotifier {
  @override
  bool build() => false;

  /// Bought on the page that is up.
  void unlock() => state = true;
}

/// Takes the downloads it is given, and starts none.
class _Downloads implements DownloadManager {
  final asked = <String>[];
  @override
  void enqueue(
          {required String comicId,
          required String sourceId,
          required String seriesId,
          required String seriesName,
          required String comicName,
          required String comicUrl,
          required Map<String, String> headers}) =>
      asked.add(comicId);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _saga = {'saga'};

void main() {
  late MirrorDatabase db;
  late FakeLock lock;
  late ProviderContainer c;
  final navigator = GlobalKey<NavigatorState>();
  setUpAll(initReaderTestEnv);
  setUp(() {
    lock = FakeLock();
    newLook = true;
  });
  tearDown(() => newLook = false);

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pump(WidgetTester t, Widget home,
      {SeriesLocks locks = const SeriesLocks(),
      ServerSource source = lcs,
      FakeServer? server,
      bool pro = true,
      DownloadManager? downloads,
      Map<String, Object> prefs = const {},
      Size size = const Size(834, 1194),
      double text = 1}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      db = MirrorDatabase(NativeDatabase.memory());
      await seedLibrary(db);
      await db.setSyncState('last_server_time', '5');
      c = await lockContainer(
          db: db,
          lock: lock,
          server: server,
          sources: [source],
          prefs: {
            if (!locks.isEmpty) seriesLocksKey(source.id): locks.encode(),
            ...prefs,
          },
          overrides: [
            if (!pro) proProvider.overrideWith(_NoPro.new),
            if (downloads != null)
              downloadManagerProvider.overrideWithValue(downloads),
            coverColorProvider.overrideWith((ref, id) => CoverColor.none),
            onDeviceProvider.overrideWithValue(
                (comicIds: <String>{}, perSeries: <String, int>{})),
            downloadStateProvider.overrideWith(
                (_) => Stream.value(const DownloadManagerState())),
            syncEngineProvider.overrideWithValue(null),
          ]);
    });
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        navigatorKey: navigator,
        theme: AppTheme.themeData(Scheme.whitePaper),
        builder: (context, child) => LockKeeper(
            navigator: navigator,
            child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(text)),
                child: child!)),
        home: home,
      ),
    ));
    await settle(t);
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    // drift lets go of its streams on a timer of the test's own clock.
    c.dispose();
    await t.pump(const Duration(seconds: 1));
    unawaited(t.runAsync(db.close));
    // The first cover asked for in a run has the image cache clean up 10
    // seconds later.
    await t.pump(const Duration(seconds: 11));
  }

  /// Pro is bought on the Pro page that is up, which closes it.
  Future<void> buy(WidgetTester t) async {
    expect(find.byType(ProSheet), findsOneWidget);
    (c.read(proProvider.notifier) as _NoPro).unlock();
    await settle(t);
    expect(find.byType(ProSheet), findsNothing);
  }

  void life(WidgetTester t, List<AppLifecycleState> states) {
    for (final s in states) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
  }

  const leave = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused
  ];
  const back = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed
  ];

  Future<void> tap(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label).first);
    await t.pump();
    await t.tap(find.text(label).first);
    await settle(t);
  }

  group('Settings > Locked series', () {
    testWidgets('names nothing until Face ID', (t) async {
      lock.answer = UnlockResult.no;
      await pump(t, const LockedSeriesScreen(),
          locks: const SeriesLocks(ids: _saga));
      expect(find.text('Saga'), findsNothing);
      await tap(t, 'Show with Face ID');
      expect(find.text('Saga'), findsNothing);
      lock.answer = UnlockResult.ok;
      await tap(t, 'Show with Face ID');
      expect(find.text('Saga'), findsOneWidget);
      expect(find.text('By hand'), findsOneWidget);
      await done(t);
    });

    testWidgets('the first rule asks Face ID once, then locks what matches',
        (t) async {
      await pump(t, const LockedSeriesScreen());
      expect(find.textContaining('Nothing is locked'), findsOneWidget);
      await tap(t, 'Lock a publisher');
      expect(lock.asked, ['Lock series in SpinRack']);
      await tap(t, 'Image');
      expect(c.read(seriesLocksProvider).rules.single.name, 'Image');
      expect(c.read(hiddenSeriesProvider).ids, {'saga', 'monstress'});
      // Hidden again behind Face ID, this page too.
      expect(find.text('Monstress'), findsNothing);
      await tap(t, 'Show with Face ID');
      expect(find.text('Publisher, 2 series'), findsOneWidget);
      expect(find.text('By your rule for Image'), findsNWidgets(2));
      await done(t);
    });

    testWidgets('taking one out of a rule, and the rule itself', (t) async {
      final semantics = t.ensureSemantics();
      await pump(t, const LockedSeriesScreen(),
          locks: const SeriesLocks(rules: [LockRule(LockBy.genre, 'Fantasy')]));
      await tap(t, 'Show with Face ID');
      await t.tap(find.bySemanticsLabel('Unlock Saga'));
      await settle(t);
      expect(find.text('Saga'), findsNothing);
      expect(find.text('Bone'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Remove the rule for Fantasy'));
      await settle(t);
      expect(c.read(seriesLocksProvider).isEmpty, isTrue);
      expect(c.read(lockedCountProvider), 0);
      semantics.dispose();
      await done(t);
    });

    testWidgets('a collection can be locked on LCS', (t) async {
      await pump(t, const LockedSeriesScreen(),
          server: FakeServer()
            ..collections = [
              collection(4, 'Night', ['bone'])
            ]);
      await tap(t, 'Lock a collection');
      await tap(t, 'Night');
      expect(c.read(hiddenSeriesProvider).ids, {'bone'});
      await done(t);
    });

    testWidgets('says which rules this server cannot give', (t) async {
      await pump(t, const LockedSeriesScreen(), source: komga);
      expect(find.text('Lock a publisher'), findsOneWidget);
      expect(find.text('Lock a collection'), findsNothing);
      expect(find.text("SpinRack can't see Komga's collections. "
          'Collections work with LCS.'), findsOneWidget);
      await t.tap(find.text('Lock by collection'));
      await settle(t);
      expect(lock.asked, isEmpty);
      await done(t);
    });

    testWidgets('without a passcode nothing can be locked', (t) async {
      lock.answer = UnlockResult.noPasscode;
      await pump(t, Scaffold(body: Builder(builder: (_) => const LockedSeriesScreen())));
      await tap(t, 'Lock a genre');
      expect(find.textContaining('Set a passcode'), findsOneWidget);
      expect(c.read(seriesLocksProvider).isEmpty, isTrue);
      await done(t);
    });

    testWidgets('is Pro: a rule opens the Pro sheet instead', (t) async {
      await pump(t, const LockedSeriesScreen(), pro: false);
      await t.ensureVisible(find.text('Lock a publisher'));
      await t.tap(find.text('Lock a publisher'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(ProSheet), findsOneWidget);
      expect(find.text(locksArePro('Face ID')), findsWidgets);
      expect(lock.asked, isEmpty);
      await buy(t);
      expect(lock.asked, hasLength(1));
      await tap(t, 'Image');
      expect(c.read(seriesLocksProvider).rules, hasLength(1));
      await done(t);
    });

    testWidgets('with Face ID off, speaks of the passcode once', (t) async {
      lock.unlocksWith = yourPasscode;
      await pump(t, const LockedSeriesScreen());
      expect(
          find.text('A locked series is hidden everywhere in SpinRack until '
              'you unlock it with your passcode.'),
          findsOneWidget);
      await done(t);
    });

    testWidgets('fits a phone with the largest text', (t) async {
      await pump(t, const LockedSeriesScreen(),
          size: const Size(375, 667),
          text: 2.5,
          locks: const SeriesLocks(
              ids: _saga, rules: [LockRule(LockBy.genre, 'Horror')]));
      await tap(t, 'Show with Face ID');
      await t.drag(find.byType(ListView).first, const Offset(0, -3000));
      await settle(t);
      expect(t.takeException(), isNull);
      await done(t);
    });
  });

  group('a series menu', () {
    Widget menu(String id) => Scaffold(
          body: Consumer(
              builder: (context, ref, _) => SeriesLockRow(
                  seriesId: id,
                  then: (act) => act(),
                  page: context,
                  pageRef: ref)),
        );

    testWidgets('locks, says where to find it, and lets out again', (t) async {
      await pump(t, menu('saga'));
      await tap(t, 'Lock with Face ID');
      expect(c.read(seriesLocksProvider).ids, _saga);
      expect(find.textContaining('Saga is locked. Find it under Locked'),
          findsOneWidget);
      await tap(t, 'Take the lock off');
      expect(c.read(seriesLocksProvider).isEmpty, isTrue);
      await done(t);
    });

    testWidgets('says which rule locks it', (t) async {
      await pump(t, menu('saga'),
          locks: const SeriesLocks(rules: [LockRule(LockBy.genre, 'Mature')]));
      expect(find.text('Locked by your rule for Mature'), findsOneWidget);
      await done(t);
    });

    testWidgets('Face ID cancelled on the first lock locks nothing', (t) async {
      lock.answer = UnlockResult.no;
      await pump(t, menu('saga'));
      await tap(t, 'Lock with Face ID');
      expect(c.read(seriesLocksProvider).isEmpty, isTrue);
      await done(t);
    });

    testWidgets('is Pro', (t) async {
      await pump(t, menu('saga'), pro: false);
      await t.tap(find.text('Lock with Face ID'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(ProSheet), findsOneWidget);
      expect(c.read(seriesLocksProvider).isEmpty, isTrue);
      await done(t);
    });

    testWidgets('bought there, locks what was tapped', (t) async {
      await pump(t, menu('saga'), pro: false);
      await tap(t, 'Lock with Face ID');
      await buy(t);
      expect(lock.asked, hasLength(1));
      expect(c.read(seriesLocksProvider).ids, _saga);
      await done(t);
    });

    testWidgets('Face ID waits while something of Apple\'s is over the app',
        (t) async {
      await pump(t, menu('saga'), pro: false);
      await tap(t, 'Lock with Face ID');
      life(t, [AppLifecycleState.inactive]);
      await buy(t);
      expect(lock.asked, isEmpty);
      life(t, [AppLifecycleState.resumed]);
      await settle(t);
      expect(lock.asked, hasLength(1));
      expect(c.read(seriesLocksProvider).ids, _saga);
      await done(t);
    });

    testWidgets('closed without buying, a later unlock does nothing',
        (t) async {
      await pump(t, menu('saga'), pro: false);
      await tap(t, 'Lock with Face ID');
      navigator.currentState!.pop();
      await settle(t);
      (c.read(proProvider.notifier) as _NoPro).unlock();
      await settle(t);
      expect(lock.asked, isEmpty);
      expect(c.read(seriesLocksProvider).isEmpty, isTrue);
      await done(t);
    });
  });

  group('the Library itself', () {
    for (final look in [true, false]) {
      testWidgets('hold, lock, gone, Face ID, back (new look: $look)',
          (t) async {
        newLook = look;
        // Tall enough for all of it: tiles off the screen aren't built.
        await pump(t, const LibraryScreen(), size: const Size(700, 2600));
        expect(find.text('Saga'), findsOneWidget);
        await t.longPress(find.text('Saga'));
        await settle(t);
        await tap(t, 'Lock with Face ID');
        expect(find.text('Saga'), findsNothing);
        expect(find.text('Bone'), findsOneWidget);
        expect(find.byType(LockedButton), findsOneWidget);

        // A search doesn't give it away.
        c.read(libraryFilterProvider.notifier).setQuery('saga');
        await settle(t);
        expect(find.text('Saga'), findsNothing);
        c.read(libraryFilterProvider.notifier).setQuery('');
        await settle(t);

        await t.tap(find.byType(LockedButton));
        await settle(t);
        expect(find.text('Saga'), findsOneWidget);
        life(t, leave);
        await t.pump();
        life(t, back);
        await settle(t);
        expect(find.text('Saga'), findsNothing);
        await done(t);
      });

      testWidgets('Read Privately on an issue opens it that way '
          '(new look: $look)', (t) async {
        newLook = look;
        await pump(t, const SeriesDetailScreen(seriesId: 'saga'),
            size: const Size(700, 1400));
        final issue = find.byType(look ? LookIssueTile : IssueListRow).first;
        await t.ensureVisible(issue);
        await t.longPress(issue);
        await settle(t);
        await t.tap(find.text(look ? 'Read privately' : 'Read Privately'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).private,
            isTrue);
        await done(t);
        await t.pump(const Duration(minutes: 2)); // the reader's own timers
      });
    }

    testWidgets('with everything locked, says where they are', (t) async {
      await pump(t, const LibraryScreen(),
          size: const Size(700, 1100),
          locks: const SeriesLocks(ids: {'saga', 'bone', 'monstress', 'akira'}));
      expect(find.text('All locked'), findsOneWidget);
      await tap(t, 'Locked');
      expect(find.text('Saga'), findsOneWidget);
      expect(find.text('All locked'), findsNothing);
      expect(find.text('Everything else'), findsNothing);
      await done(t);
    });
  });

  group("the Library's Locked button", () {
    double top(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

    testWidgets('is not there with nothing locked', (t) async {
      await pump(t, const LibraryScreen(), size: const Size(700, 1100));
      expect(find.textContaining('ocked'), findsNothing);
      await done(t);
    });

    for (final look in [true, false]) {
      testWidgets('shows them on top and hides them (new look: $look)',
          (t) async {
        newLook = look;
        final semantics = t.ensureSemantics();
        await pump(t, const LibraryScreen(),
            size: const Size(700, 2600),
            locks:
                const SeriesLocks(rules: [LockRule(LockBy.publisher, 'Image')]));
        await t.tap(find.bySemanticsLabel('Show locked series'));
        await settle(t);
        expect(lock.asked, ['Show your locked series']);
        expect(find.text('These hide when you leave SpinRack.'), findsOneWidget);
        // Before Akira, though their names come after; and only there.
        for (final name in ['Monstress', 'Saga']) {
          expect(find.text(name), findsOneWidget);
          expect(top(t, name), lessThan(top(t, 'Akira')));
        }
        expect(top(t, 'Bone'), greaterThan(top(t, 'Akira')));

        await t.tap(find.bySemanticsLabel('Hide locked series'));
        await settle(t);
        expect(c.read(locksOpenProvider), isFalse);
        expect(find.text('Saga'), findsNothing);
        expect(find.textContaining('These hide'), findsNothing);
        // Hidden is locked: showing them again asks again.
        await t.tap(find.bySemanticsLabel('Show locked series'));
        await settle(t);
        expect(lock.asked, hasLength(2));
        semantics.dispose();
        await done(t);
      });
    }

    testWidgets('Face ID cancelled shows nothing', (t) async {
      lock.answer = UnlockResult.no;
      await pump(t, const LibraryScreen(),
          size: const Size(700, 2600), locks: const SeriesLocks(ids: _saga));
      await tap(t, 'Locked');
      expect(find.text('Saga'), findsNothing);
      expect(find.textContaining('These hide'), findsNothing);
      await done(t);
    });

    testWidgets('with no passcode any more, opens and says so', (t) async {
      lock.answer = UnlockResult.noPasscode;
      await pump(t, const LibraryScreen(),
          size: const Size(700, 2600), locks: const SeriesLocks(ids: _saga));
      await tap(t, 'Locked');
      expect(find.textContaining('has no passcode'), findsOneWidget);
      expect(find.text('Saga'), findsOneWidget);
      await done(t);
    });

    testWidgets('works from the end of a long Library, and keeps the place '
        'when they hide', (t) async {
      await pump(t, const LibraryScreen(),
          size: const Size(600, 700), locks: const SeriesLocks(ids: _saga));
      await t.runAsync(() => addSeries(db, 60));
      await settle(t);
      final list = t
          .state<ScrollableState>(find
              .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      list.jumpTo(list.maxScrollExtent);
      await settle(t);
      expect(find.byType(LockedButton).hitTestable(), findsOneWidget);
      await t.tap(find.byType(LockedButton));
      await settle(t);
      expect(find.text('Saga').hitTestable(), findsOneWidget);

      // Down among the others again, hiding them moves nothing on screen.
      list.jumpTo(3000);
      await settle(t);
      final name = find.textContaining('Series ').hitTestable().first;
      final text = t.widget<Text>(name).data!;
      final was = top(t, text);
      c.read(locksOpenProvider.notifier).close();
      await settle(t);
      expect(top(t, text), moreOrLessEquals(was, epsilon: 1));
      await done(t);
    });

    testWidgets('with a search on, says when none of them fits', (t) async {
      await pump(t, const LibraryScreen(),
          size: const Size(700, 2600), locks: const SeriesLocks(ids: _saga));
      await tap(t, 'Locked');
      c.read(libraryFilterProvider.notifier).setQuery('bone');
      await settle(t);
      expect(find.text('None of your locked series are in this view.'),
          findsOneWidget);
      expect(find.text('Bone'), findsOneWidget);
      c.read(libraryFilterProvider.notifier).setQuery('saga');
      await settle(t);
      expect(find.text('Saga'), findsOneWidget);
      expect(find.text('Nothing matches'), findsNothing);
      await done(t);
    });

    testWidgets('a plain grid heads the rest too', (t) async {
      await pump(t, const LibraryScreen(),
          size: const Size(700, 2600), locks: const SeriesLocks(ids: _saga));
      c.read(libraryFilterProvider.notifier).setSort('recent');
      await tap(t, 'Locked');
      expect(top(t, 'Saga'), lessThan(top(t, 'Everything else')));
      expect(top(t, 'Bone'), greaterThan(top(t, 'Everything else')));
      await done(t);
    });

    testWidgets('a smart filter keeps them on top as well', (t) async {
      await pump(t, const LibraryScreen(),
          size: const Size(700, 2600), locks: const SeriesLocks(ids: _saga));
      c.read(librarySmartFilterProvider.notifier).select(1);
      await settle(t);
      expect(find.text('saga'), findsNothing);
      await tap(t, 'Locked');
      expect(top(t, 'saga'), lessThan(top(t, 'bone')));
      await done(t);
    });

    for (final (look, size, text) in [
      // 600, not a phone's width: the test font is twice as wide.
      (true, const Size(600, 900), 1.6),
      (false, const Size(600, 900), 1.0),
    ]) {
      testWidgets('fits ${size.width.round()} wide at text size $text '
          '(new look: $look)', (t) async {
        newLook = look;
        await pump(t, const LibraryScreen(),
            size: size, text: text, locks: const SeriesLocks(ids: _saga));
        expect(find.byType(LockedButton).hitTestable(), findsOneWidget);
        await t.tap(find.byType(LockedButton));
        await settle(t);
        expect(find.byType(LockedButton).hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        await done(t);
      });
    }
  });

  group('leaving the app', () {
    Future<void> openSaga(WidgetTester t) async {
      await pump(t, const Text('Library'),
          locks: const SeriesLocks(ids: _saga));
      await t.runAsync(() => c.read(locksOpenProvider.notifier).open('x'));
      navigator.currentState!
          .push(MaterialPageRoute<void>(builder: (_) => const _Page('saga')));
      await settle(t);
      expect(find.text('Page of saga'), findsOneWidget);
    }

    testWidgets('with a locked series open: covered, then Face ID by itself',
        (t) async {
      final semantics = t.ensureSemantics();
      await openSaga(t);
      expect(lock.covers, isTrue);
      lock.answer = UnlockResult.no;
      life(t, leave);
      await t.pump();
      life(t, back);
      await settle(t);
      expect(find.byType(LockCover), findsOneWidget);
      expect(lock.uncovered, 1);
      expect(lock.asked, hasLength(2));
      // VoiceOver can't read under it either.
      expect(find.semantics.byLabel('Page of saga'), findsNothing);

      // Face ID's prompt going away is a resume too: it must not ask again.
      life(t, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await settle(t);
      expect(lock.asked, hasLength(2));

      lock.answer = UnlockResult.ok;
      await tap(t, 'Open with Face ID');
      expect(find.byType(LockCover), findsNothing);
      expect(find.text('Page of saga'), findsOneWidget);
      semantics.dispose();
      await done(t);
    });

    // In the app the Library under the page has read what is hidden while the
    // locks were open. The cover must not go by that old answer.
    testWidgets('covered too when the Library is under it', (t) async {
      await pump(
          t,
          Consumer(
              builder: (_, ref, _) => Text(
                  'Hidden: ${ref.watch(hiddenSeriesProvider).ids.length}')),
          locks: const SeriesLocks(ids: _saga));
      await t.runAsync(() => c.read(locksOpenProvider.notifier).open('x'));
      await settle(t);
      expect(find.text('Hidden: 0'), findsOneWidget);
      navigator.currentState!
          .push(MaterialPageRoute<void>(builder: (_) => const _Page('saga')));
      await settle(t);
      lock.answer = UnlockResult.no;
      life(t, leave);
      await t.pump();
      life(t, back);
      await settle(t);
      expect(find.byType(LockCover), findsOneWidget);
      expect(lock.asked, hasLength(2));
      await done(t);
    });

    testWidgets('a rule nothing has looked at yet still covers its series',
        (t) async {
      lock.answer = UnlockResult.ok;
      await pump(t, const Text('Library'),
          locks: const SeriesLocks(rules: [LockRule(LockBy.genre, 'Mature')]));
      await t.runAsync(() => c.read(locksOpenProvider.notifier).open('x'));
      navigator.currentState!
          .push(MaterialPageRoute<void>(builder: (_) => const _Page('saga')));
      await settle(t);
      c.read(locksOpenProvider.notifier).close();
      await t.pump();
      expect(find.byType(LockCover), findsOneWidget);
      await done(t);
    });

    testWidgets('or go to the Library, still locked', (t) async {
      await openSaga(t);
      lock.answer = UnlockResult.no;
      life(t, leave);
      await t.pump();
      life(t, back);
      await settle(t);
      await tap(t, 'Go to the Library');
      expect(find.byType(LockCover), findsNothing);
      expect(find.text('Page of saga'), findsNothing);
      expect(find.text('Library'), findsOneWidget);
      expect(c.read(locksOpenProvider), isFalse);
      expect(lock.covers, isFalse);
      await done(t);
    });

    testWidgets('Control Center or Split View does not lock', (t) async {
      await openSaga(t);
      life(t, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await settle(t);
      expect(c.read(locksOpenProvider), isTrue);
      expect(find.byType(LockCover), findsNothing);
      await done(t);
    });

    testWidgets('another series open is not covered', (t) async {
      await pump(t, const Text('Library'),
          locks: const SeriesLocks(ids: _saga));
      await t.runAsync(() => c.read(locksOpenProvider.notifier).open('x'));
      navigator.currentState!
          .push(MaterialPageRoute<void>(builder: (_) => const _Page('bone')));
      await settle(t);
      life(t, leave);
      await t.pump();
      life(t, back);
      await settle(t);
      expect(find.byType(LockCover), findsNothing);
      expect(find.text('Page of bone'), findsOneWidget);
      expect(lock.asked, hasLength(1));
      await done(t);
    });

    testWidgets('closes a menu about a locked series, and a filter that '
        'names a locked genre', (t) async {
      await pump(t, const Scaffold(body: Text('Library')),
          locks: const SeriesLocks(rules: [LockRule(LockBy.genre, 'Mature')]));
      await t.runAsync(() => c.read(locksOpenProvider.notifier).open('x'));
      c.read(libraryFilterProvider.notifier).setGenre('Mature');
      showModalBottomSheet<void>(
          context: navigator.currentContext!,
          builder: (_) => const Text('Saga menu'));
      await settle(t);
      expect(find.text('Saga menu'), findsOneWidget);
      life(t, leave);
      await t.pump();
      life(t, back);
      await settle(t);
      expect(find.text('Saga menu'), findsNothing);
      expect(c.read(libraryFilterProvider).genre, isNull);
      await done(t);
    });

    testWidgets("the app switcher's picture is covered only when it must be",
        (t) async {
      await pump(t, const Text('Library'),
          locks: const SeriesLocks(ids: _saga));
      expect(lock.covers, isFalse);
      c.read(privateComicsProvider).onScreen.value++;
      expect(lock.covers, isTrue);
      c.read(privateComicsProvider).onScreen.value--;
      expect(lock.covers, isFalse);
      await done(t);
    });
  });

  group('bought on the Pro page, the tap goes on:', () {
    for (final look in [true, false]) {
      testWidgets('Read Privately (new look: $look)', (t) async {
        newLook = look;
        await pump(t, const SeriesDetailScreen(seriesId: 'saga'),
            pro: false, size: const Size(700, 1400));
        final issue = find.byType(look ? LookIssueTile : IssueListRow).first;
        await t.ensureVisible(issue);
        await t.longPress(issue);
        await settle(t);
        await t.tap(find.text(look ? 'Read privately' : 'Read Privately'));
        await settle(t);
        expect(find.byType(ReaderScreen), findsNothing);
        await buy(t);
        expect(t.widget<ReaderScreen>(find.byType(ReaderScreen)).private,
            isTrue);
        await done(t);
        await t.pump(const Duration(minutes: 2)); // the reader's own timers
      });
    }

    testWidgets('one download', (t) async {
      final downloads = _Downloads();
      await pump(t, const SeriesDetailScreen(seriesId: 'saga'),
          pro: false,
          downloads: downloads,
          prefs: {
            freeDownloadsKey: ['a', 'b', 'c']
          },
          size: const Size(700, 1400));
      final issue = find.byType(LookIssueTile).first;
      await t.ensureVisible(issue);
      await t.longPress(issue);
      await settle(t);
      await t.tap(find.text('Download').last);
      await settle(t);
      expect(downloads.asked, isEmpty);
      await buy(t);
      expect(downloads.asked, hasLength(1));
      await done(t);
    });

    testWidgets("a series' downloads: on to the choice of comics", (t) async {
      final downloads = _Downloads();
      await pump(t, const SeriesDetailScreen(seriesId: 'saga'),
          pro: false,
          downloads: downloads,
          prefs: {
            freeDownloadsKey: ['a', 'b', 'c']
          },
          size: const Size(700, 1400));
      await tap(t, 'Download');
      expect(find.textContaining('2 comics'), findsNothing);
      await buy(t);
      expect(find.byType(LookSheet), findsOneWidget);
      await done(t);
    });

    testWidgets('more picked than are free: exactly those start', (t) async {
      final downloads = _Downloads();
      await pump(t, const SeriesDetailScreen(seriesId: 'saga'),
          pro: false,
          downloads: downloads,
          prefs: {
            freeDownloadsKey: ['a', 'b']
          },
          size: const Size(700, 1400));
      await tap(t, 'Download');
      await tap(t, 'Every issue');
      expect(find.byType(ProSheet), findsOneWidget);
      expect(downloads.asked, isEmpty);
      await buy(t);
      expect(downloads.asked, ['saga-1', 'saga-2']);
      expect(c.read(sharedPrefsProvider).getStringList(freeDownloadsKey),
          ['a', 'b'], reason: 'uses no free ones');
      await done(t);
    });

    testWidgets('widgets: on to how to add one', (t) async {
      await pump(t, LookSettingsPage(onApiKey: () {}, onRefresh: () async {}), pro: false);
      await tap(t, 'Home and Lock Screen widgets');
      await buy(t);
      expect(find.text('Add a widget'), findsOneWidget);
      await done(t);
    });

    testWidgets('read everything privately', (t) async {
      await pump(t,
          const Scaffold(body: SingleChildScrollView(child: PrivacyRows())),
          pro: false);
      await tap(t, 'Read everything privately');
      await buy(t);
      expect(c.read(privateReadingProvider).always, isTrue);
      await done(t);
    });
  });

  group('Settings > Privacy', () {
    testWidgets('read everything privately, and forget the places', (t) async {
      await pump(t,
          const Scaffold(body: SingleChildScrollView(child: PrivacyRows())));
      expect(find.text('Forget private places'), findsNothing);
      await tap(t, 'Read everything privately');
      expect(c.read(privateReadingProvider).always, isTrue);
      c.read(privateReadingProvider.notifier).savePlace('saga-1', 4, 20);
      await settle(t);
      expect(find.text('1 comic left part way'), findsOneWidget);
      await tap(t, 'Forget private places');
      await t.tap(find.text('Forget private places').last);
      await settle(t);
      expect(c.read(privateReadingProvider).places, isEmpty);
      await done(t);
    });

    testWidgets('is Pro, but turning it off is not', (t) async {
      await pump(t,
          const Scaffold(body: SingleChildScrollView(child: PrivacyRows())),
          pro: false);
      await t.tap(find.text('Read everything privately'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(ProSheet), findsOneWidget);
      expect(c.read(privateReadingProvider).always, isFalse);
      navigator.currentState!.pop();
      await settle(t);
      c.read(privateReadingProvider.notifier).setAlways(true);
      await settle(t);
      await tap(t, 'Read everything privately');
      expect(c.read(privateReadingProvider).always, isFalse);
      await done(t);
    });
  });
}

/// A page that says it is about [id], as the reader and a series' page do.
class _Page extends ConsumerStatefulWidget {
  final String id;
  const _Page(this.id);
  @override
  ConsumerState<_Page> createState() => _PageState();
}

class _PageState extends ConsumerState<_Page> {
  late final LockedPlaces _places = ref.read(lockedPlacesProvider);
  @override
  void initState() {
    super.initState();
    _places.enter(this, () => widget.id);
  }

  @override
  void dispose() {
    _places.leave(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Material(child: Text('Page of ${widget.id}'));
}
