import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/collection.dart';
import '../models/creator_profile.dart';
import '../models/series.dart';
import '../services/device_lock.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import '../services/series_locks.dart';
import 'collection_provider.dart';
import 'mirror_provider.dart';
import 'providers.dart';
import 'source_provider.dart';

/// A source's locks (JSON). Goes when the source is forgotten.
String seriesLocksKey(String sourceId) => 'series_locks_$sourceId';

/// The active source's locks.
class SeriesLocksNotifier extends Notifier<SeriesLocks> {
  late SharedPreferences _prefs;
  late String _key;

  @override
  SeriesLocks build() {
    _prefs = ref.watch(sharedPrefsProvider);
    _key = seriesLocksKey(ref.watch(activeSourceProvider.select((s) => s.id)));
    if (!canLockSeries) return const SeriesLocks();
    final locks = SeriesLocks.decode(_prefs.getString(_key));
    if (locks.rules.isNotEmpty) _follow();
    return locks;
  }

  bool _following = false;

  /// Keeps what a launch needs up to date: a collection's members, and the
  /// series the rules cover.
  void _follow() {
    if (_following) return;
    _following = true;
    ref.onDispose(() => _following = false);
    ref.listen(collectionsProvider, (_, next) {
      // An error or a load in progress keeps the members it had.
      final now = next.value;
      if (now == null || next.hasError) return;
      final byId = {for (final c in now) c.id: c.seriesIds.toSet()};
      var changed = false;
      final rules = [
        for (final r in state.rules)
          if (byId[r.collectionId] case final members?
              when r.by == LockBy.collection &&
                  !setEquals(members, r.members))
            () {
              changed = true;
              return r.withMembers(members);
            }()
          else
            r,
      ];
      if (changed) _save(state.copyWith(rules: rules));
    });
    ref.listen(wholeLibraryProvider, (_, next) {
      if (!setEquals(_matched(state, next.value), state.matched)) _save(state);
    });
  }

  /// The series [locks]' rules cover. An empty mirror is one not synced yet,
  /// not a library with no match: it changes nothing.
  Set<String> _matched(SeriesLocks locks, List<MirrorSeries>? library) =>
      library == null || library.isEmpty
          ? locks.matched
          : {
              for (final m in library)
                if (locks.ruleFor(m.series) != null) m.series.id,
            };

  void _save(SeriesLocks to) {
    final locks = to.copyWith(
        matched: to.rules.isEmpty
            ? const {}
            : _matched(to, ref.read(wholeLibraryProvider).value));
    state = locks;
    if (locks.isEmpty && locks.except.isEmpty) {
      _prefs.remove(_key);
    } else {
      _prefs.setString(_key, locks.encode());
    }
    if (locks.rules.isNotEmpty) _follow();
  }

  void setLocked(Series s, bool locked) =>
      _save(state.withSeries(s, locked: locked));

  /// Series were renamed on the server. Before the mirror shows the new ones.
  void follow(Map<String, String> moved) {
    if (!state.isEmpty || state.except.isNotEmpty) _save(state.moved(moved));
  }

  void addRule(LockRule rule) => _save(state.withRule(rule));
  void removeRule(LockRule rule) => _save(state.withoutRule(rule));
}

final seriesLocksProvider =
    NotifierProvider<SeriesLocksNotifier, SeriesLocks>(SeriesLocksNotifier.new);

/// The mirror's library with nothing left out. Only for what decides which
/// series are locked: every screen reads [mirrorLibraryProvider].
final wholeLibraryProvider = StreamProvider<List<MirrorSeries>>(
    (ref) => ref.watch(mirrorDbProvider).watchLibrary());

/// How long locked series stay open once the app is left, in minutes.
const lockDelays = [0, 5, 15];
const _delayKey = 'lock_delay_minutes';

final lockDelayProvider =
    NotifierProvider<LockDelayNotifier, int>(LockDelayNotifier.new);

class LockDelayNotifier extends Notifier<int> {
  @override
  int build() => ref.watch(sharedPrefsProvider).getInt(_delayKey) ?? 0;

  void select(int minutes) {
    state = minutes;
    ref.read(sharedPrefsProvider).setInt(_delayKey, minutes);
  }
}

/// Whether locked series are shown now. Never saved: a launch starts closed.
class LocksOpenNotifier extends Notifier<bool> {
  DateTime? _left;
  bool _asking = false;

  @override
  bool build() {
    // Another server has its own locks.
    ref.watch(activeSourceProvider.select((s) => s.id));
    return false;
  }

  /// True once the person has shown who they are: already open, or Face ID
  /// (or the passcode) said yes just now.
  Future<UnlockResult> open(String reason) async {
    if (state) return UnlockResult.ok;
    final result = await ask(reason);
    // With no passcode there is nothing to ask. Taking a passcode off needs
    // the passcode, so this is still the owner's device: don't keep them out.
    if (result != UnlockResult.no && ref.mounted) state = true;
    return result;
  }

  /// Asks, open or not.
  Future<UnlockResult> ask(String reason) async {
    if (_asking) return UnlockResult.no;
    _asking = true;
    try {
      return await ref.read(deviceLockProvider).unlock(reason);
    } finally {
      _asking = false;
    }
  }

  void close() => state = false;

  /// The app went to the background.
  void left() {
    _left = clock.now();
    if (ref.read(lockDelayProvider) == 0) close();
  }

  /// The app is back.
  void returned() {
    final left = _left;
    _left = null;
    if (left == null || !state) return;
    final away = clock.now().difference(left);
    // A clock set back counts as time gone by.
    if (away.isNegative ||
        away >= Duration(minutes: ref.read(lockDelayProvider))) {
      close();
    }
  }
}

final locksOpenProvider =
    NotifierProvider<LocksOpenNotifier, bool>(LocksOpenNotifier.new);

/// The series to leave out everywhere right now. Nothing while they are open.
///
/// Every list of series, issues or readings goes through this one provider,
/// so to show locked series as covered tiles instead of leaving them out,
/// change what the lists do with it, not which series it holds.
@immutable
class HiddenSeries {
  final Set<String> ids;
  final SeriesLocks _locks;
  const HiddenSeries(this.ids, this._locks);
  static const none = HiddenSeries({}, SeriesLocks());

  bool get isEmpty => ids.isEmpty && _locks.isEmpty;

  /// Also true for a series that has just come in and matches a rule.
  bool covers(Series s) => ids.contains(s.id) || _locks.covers(s);

  bool locksCollection(int id) => _locks.rules
      .any((r) => r.by == LockBy.collection && r.collectionId == id);

  /// Whether a rule locks all of this publisher or genre.
  bool locksName(LockBy by, String? name) =>
      name != null && _locks.rules.any(LockRule(by, name).sameAs);

  /// [library] without them.
  List<MirrorSeries> leaveOut(List<MirrorSeries> library) => isEmpty
      ? library
      : [
          for (final m in library)
            if (!covers(m.series)) m,
        ];

  /// A creator without them; null when they are all there is.
  CreatorSummary? leaveOutOf(CreatorSummary c) {
    final left = [
      for (final id in c.seriesIds)
        if (!ids.contains(id)) id,
    ];
    if (left.length == c.seriesIds.length) return c;
    return left.isEmpty
        ? null
        : CreatorSummary(
            id: c.id, name: c.name, roles: c.roles, seriesIds: left);
  }

  @override
  bool operator ==(Object other) =>
      other is HiddenSeries &&
      identical(_locks, other._locks) &&
      setEquals(ids, other.ids);

  @override
  int get hashCode => Object.hash(_locks, ids.length);
}

final hiddenSeriesProvider = Provider<HiddenSeries>((ref) {
  if (ref.watch(locksOpenProvider)) return HiddenSeries.none;
  final locks = ref.watch(seriesLocksProvider);
  if (locks.isEmpty) return HiddenSeries.none;
  return HiddenSeries(ref.watch(lockedSeriesIdsProvider), locks);
});

/// The comics of the hidden series. What was read or downloaded names the
/// series it was in then: an annual that now shows inside a locked series had
/// one of its own.
final hiddenComicsProvider = FutureProvider<Set<String>>((ref) async {
  final ids = ref.watch(hiddenSeriesProvider).ids;
  if (ids.isEmpty) return const {};
  return ref.watch(mirrorDbProvider).comicIdsIn(ids);
});

/// The collections to show: not one that is locked as a whole, and none of the
/// locked series in the others. [collectionsProvider] has them all.
final shownCollectionsProvider = Provider<AsyncValue<List<Collection>>>((ref) {
  final all = ref.watch(collectionsProvider);
  final hidden = ref.watch(hiddenSeriesProvider);
  if (hidden.isEmpty) return all;
  return all.whenData((collections) => [
        for (final c in collections)
          if (!hidden.locksCollection(c.id))
            c.copyWith(seriesIds: [
              for (final id in c.seriesIds)
                if (!hidden.ids.contains(id)) id,
            ]),
      ]);
});

/// The locked series' ids, open or not.
final lockedSeriesIdsProvider = Provider<Set<String>>((ref) {
  final locks = ref.watch(seriesLocksProvider);
  if (locks.rules.isEmpty) return locks.ids;
  final library = ref.watch(wholeLibraryProvider).value;
  return locks.lockedIn(library == null || library.isEmpty
      ? null
      : [for (final m in library) m.series]);
});

/// How many series of the library are locked. A lock can outlive its series.
final lockedCountProvider = Provider<int>((ref) {
  final locks = ref.watch(seriesLocksProvider);
  if (locks.isEmpty) return 0;
  final library = ref.watch(wholeLibraryProvider).value;
  return library == null || library.isEmpty
      ? locks.lockedIn(null).length
      : library.where((m) => locks.covers(m.series)).length;
});

/// The locked series, by name. For the page that manages them.
final lockedSeriesProvider = FutureProvider.autoDispose<List<Series>>((ref) async {
  final locks = ref.watch(seriesLocksProvider);
  final library = await ref.watch(wholeLibraryProvider.future);
  return [
    for (final m in library)
      if (locks.covers(m.series)) m.series,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});

/// The publishers and genres a rule can name: the whole library's, locked
/// series' too, since the page that asks is open only after Face ID.
final lockChoicesProvider =
    FutureProvider.autoDispose<({List<String> publishers, List<String> genres})>(
        (ref) async {
  final library = await ref.watch(wholeLibraryProvider.future);
  final publishers = <String, String>{}, genres = <String, String>{};
  void add(Map<String, String> to, String? name) {
    final n = name?.trim() ?? '';
    if (n.isNotEmpty) to.putIfAbsent(n.toLowerCase(), () => n);
  }

  for (final m in library) {
    add(publishers, m.series.publisher);
    for (final g in m.series.genres) {
      add(genres, g);
    }
  }
  List<String> sorted(Map<String, String> m) =>
      (m.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))
          .map((e) => e.value)
          .toList();
  return (publishers: sorted(publishers), genres: sorted(genres));
});

/// What is on screen above the tabs, as the series it belongs to: the reader
/// and a series' page. The lock covers the app when one of them is locked.
class LockedPlaces extends ChangeNotifier {
  final _open = <Object, String? Function()>{};
  void enter(Object owner, String? Function() seriesId) =>
      _open[owner] = seriesId;
  void leave(Object owner) {
    if (_open.remove(owner) != null) notifyListeners();
  }
  bool showsAny(Set<String> ids) =>
      _open.values.any((seriesId) => ids.contains(seriesId()));
}

final lockedPlacesProvider = Provider<LockedPlaces>((_) => LockedPlaces());
