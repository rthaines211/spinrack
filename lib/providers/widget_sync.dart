import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:path/path.dart' as p;

import '../config/reading_estimate.dart';
import '../config/scheme.dart';
import '../models/reading_progress.dart';
import '../models/reading_session.dart';
import '../models/series.dart';
import '../models/stats_summary.dart';
import '../services/reading_order.dart' show issueTitle;
import '../services/local_stats.dart' show withoutName;
import '../services/reading_panels.dart';
import '../services/mirror/mirror_database.dart' show MirrorSeries;
import '../services/widgets/widget_snapshot.dart';
import '../services/widgets/widget_store.dart';
import '../widgets/look_parts.dart' show hasDisplayLetters;
import '../widgets/resume_hero_card.dart' show heroComicInfoProvider, heroTitle;
import 'accent_provider.dart';
import 'app_breadcrumbs.dart';
import 'connectivity_provider.dart';
import 'cover_color_provider.dart';
import 'lock_provider.dart';
import 'mirror_provider.dart';
import 'private_reading_provider.dart';
import 'pro_provider.dart';
import 'providers.dart';
import 'reading_pace_provider.dart';
import 'source_provider.dart';
import 'stats_provider.dart';

final widgetBridgeProvider = Provider<WidgetBridge>((_) => const WidgetBridge());

/// In-progress comics for the widgets: all of them, locked ones too, because
/// what the app shows while its locks are open is not what they may show.
final _readingProvider = StreamProvider<List<ReadingProgress>>((ref) => ref
    .watch(mirrorDbProvider)
    .watchReadingList(listedOnly: ref.watch(isCloudSourceProvider)));

/// What stays out of sight outside the app: the locked series, open in the app
/// or not, and comics being read privately. The widgets and the shortcut both
/// ask this, so that neither can show what the other leaves out.
Future<WidgetHides> hidesOutsideApp(
    ProviderContainer container, List<MirrorSeries> library) async {
  final locks = container.read(seriesLocksProvider);
  final private = container.read(privateReadingProvider).places;
  final ids = {
    ...container.read(lockedSeriesIdsProvider),
    for (final m in library)
      if (locks.covers(m.series)) m.series.id,
  };
  // An annual shown inside a series was read in one of its own.
  final comics = ids.isEmpty
      ? const <String>{}
      : await container.read(mirrorDbProvider).comicIdsIn(ids);
  return (comic, series) =>
      // Not known to the library: nothing says that it isn't locked.
      (!locks.isEmpty && series.isEmpty) ||
      ids.contains(series) ||
      comics.contains(comic) ||
      private.containsKey(comic);
}

/// The comic to go on with, for "Continue reading" in Siri and Shortcuts: the
/// one Keep reading shows. Null when there is none, or only hidden ones.
Future<ReadingProgress?> comicToContinue(ProviderContainer container) async {
  // Listened to while it loads: nothing else may be keeping these alive yet.
  final library = container.listen(wholeLibraryProvider.future, (_, _) {});
  final reading = container.listen(_readingProvider.future, (_, _) {});
  try {
    final hides = await hidesOutsideApp(container, await library.read());
    return (await reading.read())
        .where((p) => !hides(p.comicId, p.seriesId ?? ''))
        .firstOrNull;
  } finally {
    library.close();
    reading.close();
  }
}

/// Keeps the Home and Lock Screen widgets up to date while the app runs. They
/// can't ask the app or a server for anything, so the app leaves them a file
/// with all they show ([widgetSnapshot]) and has iOS draw them again.
///
/// What they never show: anything of the reader's without Pro, a locked series
/// (also while its lock is open in the app: a widget stays when the app is
/// left), and a comic left part way in private reading.
class WidgetSync {
  WidgetSync(this.container,
      {this.wait = const Duration(seconds: 2),
      DateTime Function()? now,
      Future<Uint8List?> Function(ImageProvider image, int width)? png})
      : _now = now ?? DateTime.now,
        _png = png ?? coverPng;

  final ProviderContainer container;

  /// How long changes are gathered before the widgets are written.
  final Duration wait;
  final DateTime Function() _now;
  final Future<Uint8List?> Function(ImageProvider image, int width) _png;

  WidgetStore? _store;
  Timer? _timer;
  Future<void>? _running;
  bool _again = false;

  /// The last week's sessions with the streak, and whose they are. Asked for
  /// again only when a session was recorded or the day changed.
  ({String source, DateTime day, List<ReadingSession> sessions, StreakStats streak})?
      _week;
  bool _weekIsOld = true;

  final _subs = <ProviderSubscription<Object?>>[];
  AppLifecycleListener? _life;

  /// The app is off the screen, and the widgets are what is seen.
  bool _away = false;

  Future<void> start() async {
    final folder = await container.read(widgetBridgeProvider).folder();
    if (folder == null) return;
    _store = WidgetStore(folder);
    // At once: a lock, a purchase or another server must show on them now.
    void now(Object? _, Object? _) => unawaited(flush());
    void soon(Object? _, Object? _) => _schedule();
    _listen(proProvider, now);
    _listen(activeSourceProvider.select((s) => (s.id, s.baseUrl)), now);
    _listen(seriesLocksProvider, now);
    _listen(lockedSeriesIdsProvider, now);
    _listen<Object?>(privateReadingProvider.select((r) => r.places.keys.join('\n')), now);
    _listen(_readingProvider, soon);
    _listen(wholeLibraryProvider, soon);
    _listen(highlightProvider, soon);
    _listen(readingPaceProvider, soon);
    // A page turn changes the reading list; the widgets can wait for the
    // reader to close. Nobody sees them behind it.
    _listen<Object?>(appBreadcrumbsProvider.select((b) => b.comicId), soon);
    _listen(sessionsRecordedProvider, (_, _) {
      _weekIsOld = true;
      _schedule();
    });
    _listen(connectivityProvider, (_, online) {
      if (!online) return;
      _weekIsOld = true; // what couldn't be asked while offline
      _schedule();
    });
    _life = AppLifecycleListener(
        onHide: () {
          _away = true;
          unawaited(flush());
        },
        onShow: () => _away = false);
    await flush();
  }

  void _listen<T>(ProviderListenable<T> provider, void Function(T?, T) f) =>
      _subs.add(container.listen<T>(provider, f, onError: (_, _) {}));

  void dispose() {
    _timer?.cancel();
    _life?.dispose();
    for (final s in _subs) {
      s.close();
    }
  }

  void _schedule() {
    // A reader left open saves its page and its minutes only now, after
    // onHide, and iOS may stop the app before a timer runs.
    if (_away) {
      unawaited(flush());
      return;
    }
    _timer?.cancel();
    _timer = Timer(wait, () {
      // The reader closing comes back here.
      if (container.read(appBreadcrumbsProvider).comicId != null) return;
      unawaited(flush());
    });
  }

  /// Writes the widgets now. One at a time: a change that comes while it runs
  /// makes it run once more.
  Future<void> flush() {
    _timer?.cancel();
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = () async {
      try {
        do {
          _again = false;
          await _write();
        } while (_again);
      } catch (e) {
        debugPrint('widgets: $e');
      } finally {
        _running = null;
      }
    }();
  }

  Future<void> _write() async {
    final store = _store;
    if (store == null) return;
    // What must go goes first: the rest asks servers and reads covers.
    if (!container.read(proProvider)) {
      await _save(store, widgetSnapshotWithoutPro());
      return;
    }
    final source = container.read(activeSourceProvider);
    if (source.baseUrl.isEmpty) {
      await _save(
          store,
          widgetSnapshot(
              source: source.id,
              accent: _accent(),
              hasComics: false,
              reading: null,
              added: const [],
              days: widgetDays(
                  sessions: const [],
                  streak: 0,
                  best: 0,
                  now: _now(),
                  cover: (_) => null)));
      return;
    }
    final library = await container.read(wholeLibraryProvider.future);
    final hides = await hidesOutsideApp(container, library);
    var was = await store.read();
    if (was?['source'] != source.id) was = null;
    if (was != null) await _save(store, was = withoutHidden(was, hides));
    final snapshot = await _gather(store, source.id, was, library, hides);
    // Something changed meanwhile, a lock perhaps: this one is already old,
    // and the next is on its way.
    if (_again) return;
    await _save(store, snapshot);
  }

  Future<void> _save(WidgetStore store, Map<String, Object?> snapshot) async {
    if (await store.write(snapshot)) {
      await container.read(widgetBridgeProvider).reload();
    }
  }

  WidgetColors _accent() {
    final fill = container.read(highlightProvider);
    return (fill: _hex(fill), on: _hex(Scheme.onAccent(fill)));
  }

  Future<Map<String, Object?>> _gather(
      WidgetStore store,
      String source,
      Map<String, Object?>? was,
      List<MirrorSeries> library,
      WidgetHides hides) async {
    final reading = await container.read(_readingProvider.future);
    final current = reading
        .where((p) => !hides(p.comicId, p.seriesId ?? ''))
        .firstOrNull;
    final byId = {for (final m in library) m.series.id: m.series};
    final added = [
      for (final m in library)
        if (m.series.isUnread &&
            m.series.isRecentlyAdded &&
            !hides('', m.series.id))
          m.series,
    ]..sort((a, b) {
        final byDate = b.createdAt.compareTo(a.createdAt);
        return byDate != 0 ? byDate : a.name.compareTo(b.name);
      });

    return widgetSnapshot(
      source: source,
      accent: _accent(),
      hasComics: library.isNotEmpty,
      reading: current == null
          ? null
          : await _reading(store, source, current, byId[current.seriesId]),
      added: [
        for (final s in added.take(widgetAddedCount))
          (
            id: s.id,
            name: s.name,
            cover: await _seriesCover(store, s),
            url: widgetLink('series', id: s.id, source: source),
          ),
      ],
      days: await _days(store, source, was, hides),
    );
  }

  Future<WidgetReading> _reading(WidgetStore store, String source,
      ReadingProgress p, Series? series) async {
    final title = await _title(p, series);
    final color = await _once(coverColorProvider(p.comicId).future);
    final left = (p.totalPages - p.currentPage - 1).clamp(0, p.totalPages);
    return WidgetReading(
      title: title,
      page: p.currentPage,
      pages: p.totalPages,
      left: formatMinutesLeft(left,
          secondsPerPage: container.read(readingPaceProvider)),
      // 600 wide: the largest widget is 350 points across, at two pixels each.
      cover: await _issueCover(store, p.comicId, 600),
      light: (
        fill: _hex(Color(color?.light ?? _yellow)),
        on: _hex(Color(color?.onLight ?? _ink)),
      ),
      dark: (
        fill: _hex(Color(color?.dark ?? _yellow)),
        on: _hex(Color(color?.onDark ?? _ink)),
      ),
      display: hasDisplayLetters(title),
      url: widgetLink('read', id: p.comicId, source: source),
      comicId: p.comicId,
      seriesId: p.seriesId ?? '',
    );
  }

  static const _yellow = 0xFFE9B44C, _ink = 0xFF111111;

  /// The title Read shows, or what the library knows while the server can't
  /// say more.
  Future<String> _title(ReadingProgress p, Series? series) async {
    final info = await _once(heroComicInfoProvider(p.comicId).future,
        most: const Duration(seconds: 5));
    if ((info?.series ?? '').trim().isNotEmpty || series == null) {
      return heroTitle(p, info);
    }
    final issue = (await container
        .read(mirrorDbProvider)
        .issuesByIds({p.comicId}))[p.comicId];
    return issue == null || (issue.number ?? '').isEmpty
        ? heroTitle(p, null)
        : issueTitle(series.name, issue.number, fileName: issue.name);
  }

  Future<List<Map<String, Object?>>> _days(
      WidgetStore store,
      String source,
      Map<String, Object?>? was,
      WidgetHides hides) async {
    final now = _now(), today = DateTime(now.year, now.month, now.day);
    if (_weekIsOld || _week?.source != source || _week?.day != today) {
      _weekIsOld = false;
      final stats = await _once(statsSummaryProvider.future);
      final sessions = await _once(recentSessionsProvider.future);
      if (stats != null && sessions != null) {
        _week = (
          source: source,
          day: today,
          sessions: sessions,
          streak: stats.streak,
        );
      } else {
        _weekIsOld = true;
        // Asked before the server changed: not this one's.
        if (_week?.source != source) _week = null;
      }
    }
    final week = _week;
    if (week == null) {
      if (was?['days'] case final List<Object?> days when days.isNotEmpty) {
        return withoutHiddenDays(days, hides);
      }
      return widgetDays(
          sessions: const [], streak: 0, best: 0, now: now, cover: (_) => null);
    }
    final since = DateTime(now.year, now.month, now.day - 6);
    final sessions = [
      for (final s in week.sessions)
        if (!s.startedAt.toLocal().isBefore(since))
          // Fetched while the locks were open, it can still name them.
          s.comicId.isNotEmpty && hides(s.comicId, s.seriesId)
              ? withoutName(s)
              : s,
    ];
    final covers = <String, String?>{};
    for (final id in {
      for (final d in weekPanels(sessions, now)) d.most.comicId
    }) {
      if (id.isNotEmpty) covers[id] = await _issueCover(store, id, 420);
    }
    return widgetDays(
        sessions: sessions,
        streak: week.streak.current,
        best: week.streak.longest,
        now: now,
        cover: (s) => covers[s.comicId]);
  }

  // -- Pictures -------------------------------------------------------------

  Future<String?> _issueCover(WidgetStore store, String comicId, int width) {
    final url = container.read(issueCoverUrlProvider(comicId));
    return _picture(store, url, width,
        () => container.read(coverImageProvider(url)));
  }

  Future<String?> _seriesCover(WidgetStore store, Series s) {
    if (s.coverUrl.isEmpty) return Future.value();
    final url = '${container.read(activeSourceProvider).baseUrl}${s.coverUrl}';
    final dir = container.read(coversDirProvider);
    final saved = dir == null ? null : File(p.join(dir, '${s.id}.jpg'));
    // A changed cover gets a new date, and with it a new name.
    return _picture(
        store,
        '$url ${s.updatedAt.toIso8601String()}',
        200,
        () => saved != null && saved.existsSync()
            ? FileImage(saved)
            : container.read(coverImageProvider(url)));
  }

  /// The name of the picture [key] stands for, made on first use. Null while
  /// it can't be loaded: the next write tries again.
  Future<String?> _picture(WidgetStore store, String key, int width,
      ImageProvider Function() image) async {
    // Hashed: some addresses hold a key.
    final name = '${sha1.convert(utf8.encode('$key $width'))}.png';
    if (store.hasCover(name)) return name;
    try {
      final png = await _png(image(), width);
      if (png == null) return null;
      await store.putCover(name, png);
      return name;
    } catch (_) {
      return null;
    }
  }

  // -- Asking providers -----------------------------------------------------

  /// What [future] gives, kept alive until it does; null when it fails or
  /// takes longer than [most].
  Future<T?> _once<T>(ProviderListenable<Future<T>> future,
      {Duration most = const Duration(seconds: 20)}) async {
    final sub = container.listen<Future<T>>(future, (_, _) {});
    try {
      return await sub.read().timeout(most);
    } catch (_) {
      return null;
    } finally {
      sub.close();
    }
  }
}

String _hex(Color c) => (c.toARGB32() & 0xFFFFFF)
    .toRadixString(16)
    .padLeft(6, '0')
    .toUpperCase();

/// [image] as a PNG [width] wide.
Future<Uint8List?> coverPng(ImageProvider image, int width) async {
  final done = Completer<ui.Image>();
  final stream =
      ResizeImage(image, width: width).resolve(ImageConfiguration.empty);
  final listener = ImageStreamListener((info, _) {
    if (done.isCompleted) {
      info.dispose();
    } else {
      done.complete(info.image);
    }
  }, onError: (e, st) {
    if (!done.isCompleted) done.completeError(e, st);
  });
  stream.addListener(listener);
  try {
    final picture = await done.future.timeout(const Duration(seconds: 30));
    final data = await picture.toByteData(format: ui.ImageByteFormat.png);
    picture.dispose();
    return data?.buffer.asUint8List();
  } finally {
    stream.removeListener(listener);
  }
}
