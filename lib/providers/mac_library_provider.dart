import 'package:flutter/widgets.dart' show Navigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/sort_title.dart';
import '../models/library_filter.dart';
import '../models/scan_status.dart';
import '../models/series.dart';
import '../services/mirror/mirror_database.dart' show NewIssue;
import '../widgets/series_over_reader.dart';
import 'collection_provider.dart';
import 'connected_devices_provider.dart';
import 'library_provider.dart';
import 'mac_first_run_provider.dart';
import 'mac_server_provider.dart';
import 'mirror_provider.dart';
import 'navigation_provider.dart';
import 'providers.dart';
import 'scan_status_provider.dart';

/// The series open over the Mac's Series shelves; null shows the shelves.
class DesktopSeriesNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(macNoFoldersProvider); // closes with the last folder
    return null;
  }

  void open(String seriesId) => state = seriesId;
  void close() => state = null;
}

final desktopSeriesProvider =
    NotifierProvider<DesktopSeriesNotifier, String?>(DesktopSeriesNotifier.new);

const _filesKey = 'mac_series_files';

/// Whether a series page lists its issues as covers or as files.
class SeriesFilesNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_filesKey) ?? false;

  void show(bool files) {
    state = files;
    ref.read(sharedPrefsProvider).setBool(_filesKey, files);
  }
}

final seriesFilesProvider =
    NotifierProvider<SeriesFilesNotifier, bool>(SeriesFilesNotifier.new);

const _iPadLineKey = 'mac_ipad_line';

/// Whether a series page has its line about reading on an iPad; gone for good
/// once it's hidden.
class IPadLineNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_iPadLineKey) ?? true;

  void hide() {
    state = false;
    ref.read(sharedPrefsProvider).setBool(_iPadLineKey, false);
  }
}

final iPadLineProvider =
    NotifierProvider<IPadLineNotifier, bool>(IPadLineNotifier.new);

const _keyCardKey = 'mac_key_card';

/// Whether Series has its card about the free ComicVine key; gone for good
/// once it's closed.
class KeyCardNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_keyCardKey) ?? true;

  void close() {
    state = false;
    ref.read(sharedPrefsProvider).setBool(_keyCardKey, false);
  }
}

final keyCardProvider =
    NotifierProvider<KeyCardNotifier, bool>(KeyCardNotifier.new);

const _readyKey = 'mac_ready_card';

/// Whether Series says that the comics are ready for the iPad: once, after the
/// scan that first filled the library. Never for a library that was here before.
class ReadyCardNotifier extends Notifier<bool> {
  String? get _said => ref.read(sharedPrefsProvider).getString(_readyKey);

  /// Setup begins: the library it fills is a new one.
  static void expect(SharedPreferences prefs) {
    if (!prefs.containsKey(_readyKey)) prefs.setString(_readyKey, 'waiting');
  }

  void _say(String word) =>
      ref.read(sharedPrefsProvider).setString(_readyKey, word);

  @override
  bool build() {
    if (_said == 'done') return false;
    ref
      ..listen(mirrorLibraryProvider, (_, _) => _look())
      ..listen(scanStatusProvider.select((s) => s.phase), (_, _) => _look())
      ..listen(macFirstRunProvider, (_, _) => _look());
    Future.microtask(() {
      if (ref.mounted) _look();
    });
    return false;
  }

  void _look() {
    final all = ref.read(mirrorLibraryProvider).value;
    if (state || _said == 'done' || all == null) return;
    if (all.isEmpty) return expect(ref.read(sharedPrefsProvider));
    if (_said == null ||
        ref.read(connectFoldedProvider) ||
        (ref.read(connectedDevicesProvider) ?? const []).isNotEmpty) {
      return _say('done');
    }
    state = ref.read(scanStatusProvider).phase != ScanPhase.scanning &&
        ref.read(macFirstRunProvider) == false;
  }

  /// It is on screen: not again after this.
  void seen() => _say('done');

  void close() {
    _say('done');
    state = false;
  }
}

final readyCardProvider =
    NotifierProvider<ReadyCardNotifier, bool>(ReadyCardNotifier.new);

const _sameNumberKey = 'mac_same_number_ok';

/// The comics with the same number whose line on their series' page was
/// closed: two covers of one issue can be meant that way. Another file with
/// that number brings the line back.
class SameNumberOkNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() =>
      {...?ref.watch(sharedPrefsProvider).getStringList(_sameNumberKey)};

  void add(String key) {
    state = {...state, key};
    ref.read(sharedPrefsProvider).setStringList(_sameNumberKey, [...state]);
  }
}

final sameNumberOkProvider =
    NotifierProvider<SameNumberOkNotifier, Set<String>>(
        SameNumberOkNotifier.new);

/// Every series in the library, whatever Series is filtered to.
final allSeriesProvider = Provider<List<Series>>((ref) => [
      for (final m in ref.watch(mirrorLibraryProvider).value ?? const [])
        m.series,
    ]);

/// The comic read last and not finished, on any device; null without one.
typedef Continue = ({SeriesDetail series, SeriesIssue issue});

final continueProvider = StreamProvider.autoDispose<Continue?>((ref) {
  if (ref.watch(macNoFoldersProvider)) return Stream.value(null);
  final db = ref.watch(mirrorDbProvider);
  return db
      .watchReadingList(listedOnly: true)
      // Opened and closed at the cover isn't reading yet.
      .map((all) => all
          .where((p) => p.currentPage > 0 && p.seriesId != null)
          .firstOrNull)
      .switchMap<Continue?>((p) => p == null
          ? Stream.value(null)
          : db.watchSeriesDetail(p.seriesId!).map((series) {
              final issue = series?.inReadingOrder
                  .where((i) => i.id == p.comicId)
                  .firstOrNull;
              return issue == null ? null : (series: series!, issue: issue);
            }));
});

/// A series that came in, or got new issues: [news] says which, "#12" or
/// "3 new". Null when the series itself is the news.
typedef JustIn = ({Series series, String? news});

final newIssuesProvider = StreamProvider<Map<String, List<NewIssue>>>(
    (ref) => ref.watch(mirrorDbProvider).watchNewIssues());

/// Newest first, without what was already there when the server started
/// recording when a series was added (1970).
final justInProvider = Provider<List<JustIn>>((ref) => justIn(
    ref.watch(allSeriesProvider),
    ref.watch(newIssuesProvider).value ?? const {}));

List<JustIn> justIn(
    List<Series> all, Map<String, List<NewIssue>> newIssues) {
  final out = <({DateTime at, JustIn it})>[];
  for (final s in all) {
    var at = s.createdAt;
    // The issues a series came with are no news of their own.
    final later = [
      for (final i in newIssues[s.id] ?? const <NewIssue>[])
        if (i.at.isAfter(s.createdAt)) i,
    ];
    String? news;
    if (later.isNotEmpty) {
      at = later.map((i) => i.at).reduce((a, b) => a.isAfter(b) ? a : b);
      // What comes in over a few days is one lot.
      final lot = [
        for (final i in later)
          if (at.difference(i.at) < const Duration(days: 7)) i,
      ];
      news = lot.length == 1 ? lot.single.name ?? '1 new' : '${lot.length} new';
    }
    if (at.year > 2000) out.add((at: at, it: (series: s, news: news)));
  }
  out.sort((a, b) {
    final c = b.at.compareTo(a.at);
    return c != 0 ? c : compareTitles(a.it.series.name, b.it.series.name);
  });
  return [for (final o in out) o.it];
}

/// How long an unread comic counts as new.
const _newFor = Duration(days: 90);

/// The series someone is reading that got a comic they haven't opened: one that
/// came after they began, or after the rest of the series.
final newIssueSeriesProvider = StreamProvider<Set<String>>((ref) {
  final since = DateTime.now().subtract(_newFor);
  final fresh = <String, List<NewIssue>>{};
  for (final MapEntry(key: id, value: issues)
      in (ref.watch(newIssuesProvider).value ?? const {}).entries) {
    if (issues.any((i) => i.at.isAfter(since))) fresh[id] = issues;
  }
  if (fresh.isEmpty) return Stream.value(const {});
  return ref.watch(mirrorDbProvider).watchReadIn(fresh.keys).map((known) {
    return {
      for (final MapEntry(key: id, value: issues) in fresh.entries)
        if (known[id] case final k?)
          if (_hasNews(issues, k.issues, k.read, since)) id,
    };
  });
});

bool _hasNews(List<NewIssue> dated, int issues, Map<String, DateTime> read,
    DateTime since) {
  if (read.isEmpty) return false;
  DateTime first(Iterable<DateTime> all) =>
      all.reduce((a, b) => a.isBefore(b) ? a : b);
  final began = first(read.values);
  // What the first scan found has no day: it was there before all others.
  final came = issues > dated.length ? null : first(dated.map((i) => i.at));
  return dated.any((i) =>
      !read.containsKey(i.id) &&
      i.at.isAfter(since) &&
      (i.at.isAfter(began) ||
          came == null ||
          i.at.difference(came) > const Duration(days: 1)));
}

/// Opens Series on one of its views, closing an open series: all of it, a
/// reading [status], a [collection] or a [smartList]. Each opens whole: a search
/// or filters left from before would make comics look gone.
void showSeries(WidgetRef ref,
    {String status = 'all', int? collection, int? smartList}) {
  ref.read(navigationProvider.notifier).go(NavDestination.library);
  ref.read(desktopSeriesProvider.notifier).close();
  ref.read(libraryFilterProvider.notifier)
    ..setStatus(status)
    ..clearSearchAndFilters();
  ref.read(activeCollectionProvider.notifier).select(collection);
  final smart = ref.read(librarySmartFilterProvider.notifier);
  smartList == null ? smart.clear() : smart.select(smartList);
  // From a series page over a comic: both close, to show the shelves.
  if (SeriesOverReader.of(ref.context) != null) {
    Navigator.of(ref.context).popUntil((route) => route.isFirst);
  }
}

/// Opens Series on every series by a [publisher], [writer] or [penciller], or
/// of a [genre].
void showSeriesBy(WidgetRef ref,
    {String? publisher, String? writer, String? penciller, String? genre}) {
  showSeries(ref);
  final sorted = ref.read(libraryFilterProvider);
  ref.read(libraryFilterProvider.notifier).show(LibraryFilter(
      sort: sorted.sort,
      order: sorted.order,
      publishers: [?publisher],
      genres: [?genre],
      writers: [?writer],
      pencillers: [?penciller]));
}

/// The last scan the server told of, in ms: it forgets when it restarts.
const _lastScanKey = 'mac_last_scan';

/// What the server says of its scans; null while it isn't running or can't say.
final macScanProvider = FutureProvider.autoDispose<ScanStatus?>((ref) async {
  final running =
      ref.watch(macServerProvider.select((s) => s?.state == 'running'));
  // Again once a scan started from here is done.
  ref.watch(scanStatusProvider.select((s) => s.phase));
  // Or one the server started by itself.
  ref.watch(macServerProvider.select((s) => s?.lastScan));
  // And each time the page is opened: the server goes on reading comics after
  // a scan, and finds more that can't be read.
  ref.watch(
      navigationProvider.select((d) => d == NavDestination.server));
  // And when series come or go: annuals are put in theirs right after a scan.
  ref.watch(allSeriesProvider.select((all) => all.length));
  final api = ref.watch(apiClientProvider);
  if (!running) return null;
  try {
    return await api.getScanStatus();
  } catch (_) {
    return null;
  }
});

/// When the server last finished a scan; null while it isn't running, hasn't
/// scanned yet, or can't say.
final lastScanProvider = FutureProvider.autoDispose<DateTime?>((ref) async {
  final prefs = ref.watch(sharedPrefsProvider);
  final status = await ref.watch(macScanProvider.future);
  if (status == null) return null;
  final at = status.lastScanAt;
  // Go's zero time means not since it started.
  if (at == null || at.year < 2000) {
    final saved = prefs.getInt(_lastScanKey);
    return saved == null ? null : DateTime.fromMillisecondsSinceEpoch(saved);
  }
  await prefs.setInt(_lastScanKey, at.millisecondsSinceEpoch);
  return at.toLocal();
});
