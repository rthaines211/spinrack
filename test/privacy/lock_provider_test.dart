import 'dart:async';

import 'package:clock/clock.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/lock_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/locked_series_screen.dart';
import 'package:comic_reader_app/services/device_lock.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'privacy_fakes.dart';

const image = LockRule(LockBy.publisher, 'Image');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MirrorDatabase db;
  setUp(() async {
    db = MirrorDatabase(NativeDatabase.memory());
    await seedLibrary(db);
  });
  tearDown(() => db.close());

  Future<ProviderContainer> open(
      {FakeLock? lock,
      FakeServer? server,
      List<ServerSource> sources = const [lcs],
      Map<String, Object>? prefs}) async {
    final c = await lockContainer(
        db: db, lock: lock, server: server, sources: sources, prefs: prefs);
    addTearDown(c.dispose);
    c.listen(hiddenSeriesProvider, (_, _) {});
    c.listen(lockedCountProvider, (_, _) {});
    c.listen(wholeLibraryProvider, (_, _) {});
    c.listen(mirrorLibraryProvider, (_, _) {});
    await c.read(wholeLibraryProvider.future);
    return c;
  }

  Future<List<String>> names(ProviderContainer c) async =>
      [for (final m in await c.read(mirrorLibraryProvider.future)) m.series.id]
        ..sort();

  Future<void> lockSaga(ProviderContainer c) async {
    final saga = (await c.read(wholeLibraryProvider.future))
        .firstWhere((m) => m.series.id == 'saga')
        .series;
    c.read(seriesLocksProvider.notifier).setLocked(saga, true);
  }

  test('a locked series is gone until Face ID, and again after', () async {
    final lock = FakeLock();
    final c = await open(lock: lock);
    await lockSaga(c);
    expect(await names(c), ['akira', 'bone', 'monstress']);
    expect(c.read(lockedCountProvider), 1);

    expect(await c.read(locksOpenProvider.notifier).open('x'), UnlockResult.ok);
    expect(await names(c), ['akira', 'bone', 'monstress', 'saga']);
    // Open already: nobody is asked twice.
    await c.read(locksOpenProvider.notifier).open('x');
    expect(lock.asked, hasLength(1));

    c.read(locksOpenProvider.notifier).close();
    expect(await names(c), ['akira', 'bone', 'monstress']);
  });

  test('Face ID that fails or is cancelled shows nothing', () async {
    final c = await open(lock: FakeLock(UnlockResult.no));
    await lockSaga(c);
    expect(await c.read(locksOpenProvider.notifier).open('x'), UnlockResult.no);
    expect(c.read(locksOpenProvider), isFalse);
    expect(await names(c), isNot(contains('saga')));
  });

  test('with the passcode taken off the device, the owner still gets in',
      () async {
    final c = await open(lock: FakeLock(UnlockResult.noPasscode));
    await lockSaga(c);
    expect(await c.read(locksOpenProvider.notifier).open('x'),
        UnlockResult.noPasscode);
    expect(await names(c), contains('saga'));
  });

  test('two taps ask once', () async {
    final lock = _SlowLock();
    final c = await open(lock: lock);
    final first = c.read(locksOpenProvider.notifier).open('x');
    expect(await c.read(locksOpenProvider.notifier).open('x'), UnlockResult.no);
    lock.answered.complete(UnlockResult.ok);
    expect(await first, UnlockResult.ok);
    expect(lock.asked, hasLength(1));
  });

  test('a launch starts closed, and hides what the rules matched before the '
      'library is read', () async {
    final c = await open();
    c.read(seriesLocksProvider.notifier).addRule(image);
    await c.read(locksOpenProvider.notifier).open('x');
    final saved =
        c.read(sharedPrefsProvider).getString(seriesLocksKey('g'))!;

    // Start again, with a library that never answers.
    final again = await lockContainer(db: db, prefs: {
      seriesLocksKey('g'): saved,
    }, overrides: [
      wholeLibraryProvider.overrideWith(
          (_) => StreamController<List<MirrorSeries>>().stream),
    ]);
    addTearDown(again.dispose);
    expect(again.read(locksOpenProvider), isFalse);
    expect(again.read(hiddenSeriesProvider).ids, {'saga', 'monstress'});
    expect(again.read(lockedCountProvider), 2);
  });

  test('a rule locks a series that comes in later', () async {
    final c = await open();
    c.read(seriesLocksProvider.notifier).addRule(image);
    expect(await names(c), ['akira', 'bone']);
    await seedLibrary(db, akiraBy: 'Image');
    await eventually(() => c.read(hiddenSeriesProvider).ids,
        (ids) => ids.contains('akira'));
    expect(await names(c), ['bone']);
    // And the next launch knows.
    expect(c.read(seriesLocksProvider).matched, contains('akira'));
  });

  test('a collection rule keeps its members while the server is away, and '
      'takes new ones when it is back', () async {
    final server = FakeServer()
      ..collections = [
        collection(4, 'Night', ['bone'])
      ];
    final c = await open(server: server);
    c.read(seriesLocksProvider.notifier).addRule(const LockRule(
        LockBy.collection, 'Night',
        collectionId: 4, members: {'bone'}));
    await c.read(collectionsProvider.future);
    expect(await names(c), isNot(contains('bone')));

    server.collections = null;
    c.invalidate(collectionsProvider);
    await eventually(
        () => c.read(collectionsProvider).hasError, (failed) => failed);
    expect(await names(c), isNot(contains('bone')));

    server.collections = [
      collection(4, 'Night', ['bone', 'akira'])
    ];
    c.invalidate(collectionsProvider);
    await eventually(() => c.read(hiddenSeriesProvider).ids,
        (ids) => ids.length == 2);
    expect(await names(c), ['monstress', 'saga']);
  });

  test('collections: the locked one is gone, the others lose the locked '
      'series', () async {
    final server = FakeServer()
      ..collections = [
        collection(4, 'Night', ['bone']),
        collection(5, 'Best', ['bone', 'akira']),
      ];
    final c = await open(server: server);
    c.listen(shownCollectionsProvider, (_, _) {});
    await c.read(collectionsProvider.future);
    c.read(seriesLocksProvider.notifier).addRule(const LockRule(
        LockBy.collection, 'Night',
        collectionId: 4, members: {'bone'}));
    final shown = c.read(shownCollectionsProvider).value!;
    expect(shown.map((x) => x.name), ['Best']);
    expect(shown.single.seriesIds, ['akira']);
  });

  group('leaving the app', () {
    Future<void> away(ProviderContainer c, Duration gone) async {
      final start = DateTime(2026, 12, 29, 12);
      withClock(Clock.fixed(start), c.read(locksOpenProvider.notifier).left);
      withClock(Clock.fixed(start.add(gone)),
          c.read(locksOpenProvider.notifier).returned);
    }

    test('closes at once by default', () async {
      final c = await open();
      await c.read(locksOpenProvider.notifier).open('x');
      c.read(locksOpenProvider.notifier).left();
      expect(c.read(locksOpenProvider), isFalse);
    });

    test('with 5 minutes, closes after 5 minutes and not before', () async {
      final c = await open();
      c.read(lockDelayProvider.notifier).select(5);
      await c.read(locksOpenProvider.notifier).open('x');
      await away(c, const Duration(minutes: 4));
      expect(c.read(locksOpenProvider), isTrue);
      await away(c, const Duration(minutes: 5));
      expect(c.read(locksOpenProvider), isFalse);
    });

    test('setting the clock back does not keep them open', () async {
      final c = await open();
      c.read(lockDelayProvider.notifier).select(15);
      await c.read(locksOpenProvider.notifier).open('x');
      await away(c, const Duration(hours: -1));
      expect(c.read(locksOpenProvider), isFalse);
    });
  });

  test('each server has its own locks, and switching closes them', () async {
    final c = await open(sources: [lcs, komga]);
    await lockSaga(c);
    await c.read(locksOpenProvider.notifier).open('x');
    c.read(activeSourceIdProvider.notifier).select('k');
    expect(c.read(locksOpenProvider), isFalse);
    expect(c.read(seriesLocksProvider).isEmpty, isTrue);
    c.read(activeSourceIdProvider.notifier).select('g');
    expect(c.read(seriesLocksProvider).ids, {'saga'});
  });

  test('no locks where the device has no way to ask', () async {
    for (final set in [(bool on) => isMac = on, (bool on) => isAndroid = on]) {
      set(true);
      addTearDown(() => set(false));
      final c = await open(prefs: {
        seriesLocksKey('g'):
            const SeriesLocks(ids: {'saga'}).encode(),
      });
      expect(c.read(hiddenSeriesProvider).isEmpty, isTrue);
      set(false);
    }
  });

  test('says which rules a server cannot give', () {
    ServerSource of(SourceType t) => ServerSource(
        id: 'x', name: 'x', type: t, baseUrl: 'http://x', authType: AuthType.none);
    Set<LockBy> works(SourceType t) => {
          for (final by in LockBy.values)
            if (lockRuleProblem(by, of(t)) == null) by,
        };
    expect(works(SourceType.custom), LockBy.values.toSet());
    for (final t in [SourceType.komga, SourceType.kavita, SourceType.local]) {
      expect(works(t), {LockBy.publisher, LockBy.genre}, reason: '$t');
    }
    expect(works(SourceType.opds), isEmpty);
    for (final t in SourceType.values.where((t) => t.isCloud)) {
      expect(works(t), isEmpty, reason: '$t');
    }
    expect(lockRuleProblem(LockBy.collection, of(SourceType.komga)),
        contains('Komga'));
  });
}

class _SlowLock extends FakeLock {
  final answered = Completer<UnlockResult>();
  @override
  Future<UnlockResult> unlock(String reason) {
    asked.add(reason);
    return answered.future;
  }
}
