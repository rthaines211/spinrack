import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/comic_info.dart';
import '../models/bookmark.dart';
import '../models/chapter.dart';
import '../models/series.dart';
import '../config/platform.dart';
import '../config/source_urls.dart';
import '../config/string_utils.dart';
import '../models/server_source.dart';
import '../services/download_manager.dart';
import '../services/cloud/cloud_client.dart';
import '../services/cloud/cloud_drive.dart';
import '../services/cloud/clouds.dart';
import '../services/cloud/remote_zip.dart' show NotRemoteZip;
import '../services/local_pages.dart';
import '../services/opened_comic.dart';
import '../services/opds_client.dart' show isOpdsFileComic;
import 'download_provider.dart' show downloadManagerProvider;
import '../services/api_client.dart';
import '../services/api_error.dart';
import '../services/app_logger.dart';
import 'providers.dart';
import 'cache_providers.dart';
import 'connectivity_provider.dart';
import 'mirror_provider.dart';
import 'source_provider.dart';
import '../services/mirror/mirror_database.dart';
import '../services/sync_queue.dart';
import 'app_breadcrumbs.dart';
import 'private_reading_provider.dart';

String? _seriesIdFromComicId(String comicId) {
  try {
    final padded = comicId.padRight((comicId.length + 3) ~/ 4 * 4, '=');
    final path = utf8.decode(base64Url.decode(padded));
    final dir = path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : null;
    if (dir == null || dir.isEmpty) return null;
    return serverSeriesSlug(dir);
  } catch (_) {
    return null;
  }
}

class ReaderState {
  final String comicId;
  final String comicPath;
  final ComicInfo? info;

  /// Mac: why the server couldn't open it, in words, when it said.
  final String? problem;
  final int currentPage;
  final List<Bookmark> bookmarks;
  final List<Chapter> chapters;
  final List<SeriesIssue>? seriesIssues;
  final int? currentIssueIndex;
  final bool isOnLastPage;

  /// Its pages are on the device, because its file had to be fetched whole:
  /// the network has no pages of it.
  final bool fromFile;

  const ReaderState({
    required this.comicId,
    required this.comicPath,
    this.info,
    this.problem,
    this.currentPage = 0,
    this.bookmarks = const [],
    this.chapters = const [],
    this.seriesIssues,
    this.currentIssueIndex,
    this.isOnLastPage = false,
    this.fromFile = false,
  });

  SeriesIssue? get currentIssue {
    final i = currentIssueIndex ?? -1;
    return i < 0 || i >= (seriesIssues?.length ?? 0) ? null : seriesIssues![i];
  }

  SeriesIssue? get nextIssue {
    if (seriesIssues == null || currentIssueIndex == null) return null;
    final nextIdx = currentIssueIndex! + 1;
    if (nextIdx >= seriesIssues!.length) return null;
    return seriesIssues![nextIdx];
  }

  bool get hasSeriesContext =>
      seriesIssues != null && currentIssueIndex != null;

  ReaderState copyWith({
    String? comicId,
    String? comicPath,
    ComicInfo? info,
    int? currentPage,
    List<Bookmark>? bookmarks,
    List<Chapter>? chapters,
    List<SeriesIssue>? seriesIssues,
    int? currentIssueIndex,
    bool? isOnLastPage,
  }) {
    return ReaderState(
      comicId: comicId ?? this.comicId,
      comicPath: comicPath ?? this.comicPath,
      info: info ?? this.info,
      problem: problem,
      currentPage: currentPage ?? this.currentPage,
      bookmarks: bookmarks ?? this.bookmarks,
      chapters: chapters ?? this.chapters,
      seriesIssues: seriesIssues ?? this.seriesIssues,
      currentIssueIndex: currentIssueIndex ?? this.currentIssueIndex,
      isOnLastPage: isOnLastPage ?? this.isOnLastPage,
      fromFile: fromFile,
    );
  }
}

typedef ReaderKey = ({
  String comicId,
  String comicPath,
  List<SeriesIssue>? seriesIssues,
  int? currentIssueIndex,
});

class ReaderNotifier extends AsyncNotifier<ReaderState> {
  final String comicId;
  final String comicPath;
  final List<SeriesIssue>? seriesIssues;
  final int? currentIssueIndex;
  late ApiClient _client;
  SyncQueue? _syncQueue;
  // _saveProgress also runs from ref.onDispose, where ANY use of ref or state
  // throws in Riverpod 3. So everything it needs must already live in fields:
  // _mirrorDb/_syncQueue are captured at build, and _pendingSave snapshots the
  // progress values at schedule time — that snapshot is what makes the
  // dispose-flush actually save instead of silently throwing.
  late MirrorDatabase _mirrorDb;
  late AppBreadcrumbsNotifier _breadcrumbs;
  late PrivateReadingNotifier _privacy;
  Timer? _saveTimer;
  ({String comicId, int currentPage, int totalPages})? _pendingSave;

  /// Where this comic stood before it was opened: what going private puts back.
  ({int currentPage, int totalPages, String updatedAt})? _before;
  bool _knowsBefore = false;

  /// The saves under way.
  Future<void> _saving = Future.value();

  /// While set, progress saves write this page instead of the current one:
  /// an undoable jump isn't "where I'm reading" until the reader reads on.
  int? _heldPage;

  /// The page this reader last wrote to the mirror, so the reader screen can
  /// tell its own progress write from another device's.
  int? lastWrittenPage;
  @visibleForTesting
  int? get heldPage => _heldPage;

  ReaderNotifier(
    this.comicId,
    this.comicPath, {
    this.seriesIssues,
    this.currentIssueIndex,
  });

  @override
  Future<ReaderState> build() async {
    // Listened to, not watched: LCS restarting its server takes the login away
    // and gives it back, and building this again opens the comic at page 0.
    final sourceId = ref.read(activeSourceProvider).id;
    _client = ref.read(apiClientProvider);
    ref.listen(apiClientProvider, (_, client) {
      // Another server has nothing to do with this comic.
      if (ref.read(activeSourceProvider).id != sourceId) return;
      _client = client;
      // Nothing open yet to keep: try again.
      if ((state.value?.info?.pageCount ?? 0) == 0) ref.invalidateSelf();
    });
    _syncQueue = ref.read(syncQueueProvider);
    _mirrorDb = ref.read(mirrorDbProvider);
    _breadcrumbs = ref.read(appBreadcrumbsProvider.notifier);
    _privacy = ref.read(privateReadingProvider.notifier);
    // read, not watch: only the initial info fetch needs it, and a flip
    // mid-read rebuilt the notifier at page 0, then saved page 0 as progress.
    final isOnline = ref.read(connectivityProvider);

    ref.onDispose(() {
      // If a debounced save was pending, flush it so swipe-back doesn't drop
      // the last page turns. Fire-and-forget is acceptable here because the
      // Read tab refetch is gated on the explicit close handler awaiting.
      final hadPendingSave = _saveTimer?.isActive ?? false;
      _saveTimer?.cancel();
      if (hadPendingSave) {
        _saveProgress();
      }
      // Captured at build: ref.read inside onDispose asserts in Riverpod 3.
      try {
        _breadcrumbs.readerClosed();
      } catch (_) {
        // Whole-container teardown — breadcrumbs already disposed.
      }
    });

    // Once: when this is built again, the row is this sitting's own.
    if (!_knowsBefore) {
      if (await _mirrorDb.progressForComic(comicId) case final row?) {
        _before = (
          currentPage: row.currentPage,
          totalPages: row.totalPages,
          updatedAt: row.updatedAt
        );
      }
      _knowsBefore = true;
    }

    late final source = ref.read(activeSourceProvider);

    // A catalog that serves whole files, not pages (Calibre-Web, BookOrbit),
    // and a cloud's CBR, PDF or ePUB: get the file first, then read it from the
    // device like a download. Free, unlike a download: it's the only way to
    // read these, and the copy goes when the reader closes (DownloadManager).
    final cloud = _client is CloudClient;
    // Unpacked already (open_comic.dart), and no server knows it.
    final opened = isOpenedComic(comicId);
    var fileComic = opened || (cloud
        ? isCloudWholeFile(comicId)
        : isOpdsFileComic(comicId) && source.type == SourceType.opds);

    ComicInfo? info;
    String? infoSource, problem;
    if (cloud && !fileComic) {
      // Here already: no need to ask the cloud about it.
      final docs = await ref.read(docsDirProvider.future);
      if (isDownloadComplete('$docs/downloads/${source.id}/$comicId')) {
        fileComic = true;
      } else if (isOnline) {
        try {
          info = await _client
              .getComicInfo(comicId)
              .timeout(const Duration(seconds: 45));
          infoSource = 'network';
        } on NotRemoteZip {
          // A name that says CBZ on something else, or a zip made in an odd
          // way: the whole file may still open.
          fileComic = true;
        } catch (e) {
          AppLogger.instance.reader(
            level: LogLevel.warn,
            message: 'cloud comic failed to open',
            context: {'comicId': _logId, 'error': e.toString()},
          );
          throw ReaderOpenException(cloudProblemText(
              e is CloudException ? e.problem : CloudProblem.network,
              source.type.label));
        }
      }
    }

    final manager = fileComic && !opened ? ref.read(downloadManagerProvider) : null;
    if (manager != null && isOnline) {
      try {
        await manager.fetchToRead(
          comicId: comicId,
          sourceId: source.id,
          seriesId: await _mirrorDb.seriesIdForComic(comicId) ?? '',
          seriesName: '',
          comicName: comicPath,
          comicUrl: source.comicDownload(comicId),
          headers: {'X-Device-ID': ref.read(serverConfigProvider).deviceId},
        );
      } catch (e) {
        AppLogger.instance.reader(
          level: LogLevel.warn,
          message: 'comic file download failed',
          context: {'comicId': _logId, 'error': e.toString()},
        );
        throw ReaderOpenException(
            'Couldn\'t download this comic. ${e.toString().replaceFirst('Exception: ', '')}');
      }
    }

    // The Mac's server can be back before anything has noticed.
    if ((isOnline || isMac) && !fileComic && !cloud) {
      try {
        info = await _client.getComicInfo(comicId)
            .timeout(const Duration(seconds: 5));
        infoSource = 'network';
        if (isMac && info.pageCount == 0) problem = info.problem;
      } catch (e) {
        if (isMac) problem = comicProblem(e);
        AppLogger.instance.reader(
          level: LogLevel.warn,
          message: 'getComicInfo failed',
          context: {'comicId': _logId, 'error': e.toString()},
        );
      }
    }

    var resolvedIssues = seriesIssues;
    var resolvedIndex = currentIssueIndex;
    if (resolvedIssues == null && isOnline && !opened) {
      final seriesId = await _mirrorDb.seriesIdForComic(comicId) ??
          _seriesIdFromComicId(comicId);
      if (seriesId != null) {
        try {
          final detail = await _client.fetchSeriesDetail(seriesId)
              .timeout(const Duration(seconds: 5));
          final run = resolvedIssues = detail.inReadingOrder;
          resolvedIndex = run.indexWhere((i) => i.id == comicId);
          if (resolvedIndex < 0) resolvedIndex = null;
        } catch (e) {
          AppLogger.instance.reader(
            level: LogLevel.warn,
            message: 'fetchSeriesDetail failed',
            context: {'seriesId': seriesId, 'error': e.toString()},
          );
        }
      }
    }

    if (info == null) {
      final docsDir = ref.read(docsDirProvider).value ??
          // Its file just landed: worth waiting for the path.
          (fileComic ? await ref.read(docsDirProvider.future) : null);
      if (docsDir != null) {
        final comicDir = '$docsDir/downloads/$sourceId/$comicId';
        if (isDownloadComplete(comicDir)) {
          final file = opened ? openedComicIn(comicDir) : null;
          final pageCount = file?.pages ??
              Directory('$comicDir/pages').listSync().whereType<File>().length;
          info = ComicInfo(
              title: file?.title ?? comicPath,
              series: file?.series,
              number: file?.number,
              pageCount: pageCount,
              rightToLeft: readsRightToLeft(comicDir));
          infoSource = 'local';
          if (cloud) {
            // The only time a CBR, PDF or ePUB shows its first page.
            final first = localPageFile('$comicDir/pages', 0);
            if (first != null) {
              Clouds.of(source).keepCover(comicId, first).ignore();
            }
          }
        }
      }
    }

    final pageCount = info?.pageCount ?? 0;
    AppLogger.instance.reader(
      level: pageCount == 0 ? LogLevel.warn : LogLevel.info,
      message: pageCount == 0 ? 'reader has no pages' : 'reader info loaded',
      context: {
        'comicId': _logId,
        'pageCount': pageCount,
        'source': infoSource ?? 'none',
        'online': isOnline,
      },
    );

    ref.read(appBreadcrumbsProvider.notifier).readerOpened(
      comicId: _logId,
      totalPages: pageCount,
      initialPage: 0,
    );

    final rawChapters = await _mirrorDb.chaptersForComic(comicId);
    final loadedChapters =
        rawChapters.map((m) => Chapter.fromJson(m)).toList();

    return ReaderState(
      comicId: comicId,
      comicPath: comicPath,
      info: info,
      problem: problem,
      chapters: loadedChapters,
      bookmarks: await _mirrorDb.bookmarksFor(comicId),
      seriesIssues: resolvedIssues,
      currentIssueIndex: resolvedIndex,
      fromFile: fileComic,
    );
  }

  /// What the log and the breadcrumbs, which land in it, call this comic: one
  /// read privately has no id there.
  String get _logId => _privacy.covers(comicId) ? 'private' : comicId;

  ReaderState get _current => state.value ??
      ReaderState(
        comicId: comicId,
        comicPath: comicPath,
        seriesIssues: seriesIssues,
        currentIssueIndex: currentIssueIndex,
      );

  void goToPage(int page) {
    final current = _current;
    if (current.info == null) return;
    final pageCount = current.info!.pageCount;
    // Allow landing on the virtual end-card index when there is series context.
    final maxIndex = current.hasSeriesContext ? pageCount : pageCount - 1;
    final clamped = page.clamp(0, maxIndex);
    // isOnLastPage stays true ONLY on the actual last image, so existing
    // scrubber/spread consumers see no behavior change.
    final onLastPage =
        clamped == pageCount - 1 && current.hasSeriesContext;
    state = AsyncData(
        current.copyWith(currentPage: clamped, isOnLastPage: onLastPage));
    ref.read(appBreadcrumbsProvider.notifier).readerPageTurn(
      comicId: _logId,
      page: clamped,
    );
    _scheduleSave();
  }

  /// Hold progress at [page] (null releases it). Reschedules the save so the
  /// pending snapshot — the one the dispose flush uses — matches.
  void holdProgressAt(int? page) {
    _heldPage = page;
    _scheduleSave();
  }

  /// Drop the hold without saving. [cancelPendingSave] also drops a queued
  /// save — completion needs that, or the dispose flush would rewrite a
  /// mid-issue page over the "completed" write.
  void releaseHold({bool cancelPendingSave = false}) {
    _heldPage = null;
    if (cancelPendingSave) {
      _saveTimer?.cancel();
      _pendingSave = null;
    }
  }

  void nextPage() => goToPage(_current.currentPage + 1);
  void prevPage() => goToPage(_current.currentPage - 1);

  void toggleBookmark(int pageNum, {String? note}) {
    final current = _current;
    final existing =
        current.bookmarks.where((b) => b.pageNum == pageNum).toList();
    final List<Bookmark> updated;
    if (existing.isNotEmpty) {
      updated = current.bookmarks.where((b) => b.pageNum != pageNum).toList();
    } else {
      updated = [
        ...current.bookmarks,
        Bookmark(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          comicId: current.comicId,
          pageNum: pageNum,
          note: note,
          createdAt: DateTime.now(),
        ),
      ];
    }
    state = AsyncData(current.copyWith(bookmarks: updated));
    // The mirror is what the next open reads; the PUT below is a copy.
    unawaited(_mirrorDb.saveBookmarks(current.comicId, updated));
    _scheduleSave();
  }

  bool isBookmarked(int pageNum) =>
      _current.bookmarks.any((b) => b.pageNum == pageNum);

  void addChapter(int pageNum, String title) {
    final current = _current;
    final pageCount = current.info?.pageCount ?? 0;
    if (pageNum < 0 || (pageCount > 0 && pageNum >= pageCount)) return;
    final resolved = title.trim().isEmpty
        ? 'Chapter ${current.chapters.length + 1}'
        : title.trim();
    final next = current.chapters.where((c) => c.pageNum != pageNum).toList()
      ..add(Chapter.create(
          comicId: current.comicId, pageNum: pageNum, title: resolved));
    next.sort((a, b) => a.pageNum.compareTo(b.pageNum));
    state = AsyncData(current.copyWith(chapters: next));
    _persistChapters();
  }

  void renameChapter(String id, String title) {
    final current = _current;
    final t = title.trim();
    if (t.isEmpty) return;
    final next = current.chapters
        .map((c) => c.id == id ? c.copyWith(title: t) : c)
        .toList();
    state = AsyncData(current.copyWith(chapters: next));
    _persistChapters();
  }

  void deleteChapter(String id) {
    final current = _current;
    final next = current.chapters.where((c) => c.id != id).toList();
    state = AsyncData(current.copyWith(chapters: next));
    _persistChapters();
  }

  /// The page to persist. Without series context there is no end card, so
  /// reaching the last image is the only "finished" signal: save it as
  /// pageCount, which the server and mirror treat as read.
  int _progressPage(ReaderState current) {
    final held = _heldPage;
    if (held != null) return held;
    final pageCount = current.info!.pageCount;
    if (!current.hasSeriesContext && current.currentPage == pageCount - 1) {
      return pageCount;
    }
    return current.currentPage;
  }

  void _scheduleSave() {
    // Snapshot while the provider is still alive — _saveProgress may later run
    // from ref.onDispose, where reading state throws (Riverpod 3).
    final current = _current;
    if (current.info != null) {
      _pendingSave = (
        comicId: current.comicId,
        currentPage: _progressPage(current),
        totalPages: current.info!.pageCount,
      );
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _saveProgress);
  }

  Future<void> _saveProgress() {
    final save = _save();
    _saving = Future.wait([_saving, save]).then((_) {}, onError: (_) {});
    return save;
  }

  Future<void> _save() async {
    // Prefer live state (includes bookmarks). Reading state throws if the
    // provider is disposed (the onDispose flush path) — fall back to the
    // snapshot captured in _scheduleSave, which has no bookmarks.
    String comicId;
    int currentPage;
    int totalPages;
    List<Bookmark>? bookmarks;
    try {
      final current = _current;
      if (current.info == null) return;
      comicId = current.comicId;
      currentPage = _progressPage(current);
      totalPages = current.info!.pageCount;
      bookmarks = current.bookmarks;
    } catch (_) {
      final pending = _pendingSave;
      if (pending == null) return;
      comicId = pending.comicId;
      currentPage = pending.currentPage;
      totalPages = pending.totalPages;
    }
    _pendingSave = null;
    // Read privately: the page is kept on the device, and nowhere else.
    if (_privacy.covers(comicId)) {
      _privacy.savePlace(comicId, currentPage, totalPages);
      return;
    }
    lastWrittenPage = currentPage;
    // Progress only — chapters are NOT carried here. They persist separately via
    // _persistChapters() so a routine progress save can never wipe the chapter
    // set (mirror omits the column, server omits the field). Local-first: the
    // mirror is the UI's source of truth, so shelves update instantly even if
    // the network write fails.
    await _mirrorDb.saveProgressLocal(
      comicId: comicId,
      currentPage: currentPage,
      totalPages: totalPages,
    );
    // Auto-remove a series from queues once it's fully read.
    for (final q in await _mirrorDb.autoRemoveOnComplete(comicId)) {
      await _syncQueue?.enqueue({'type': 'queue_upsert', 'payload': q.toSyncJson()});
    }
    try {
      await _client.updateProgress(
        comicId: comicId,
        currentPage: currentPage,
        totalPages: totalPages,
        bookmarks: bookmarks,
      );
    } catch (_) {
      await _syncQueue?.enqueue({
        'type': 'progress',
        'payload': {
          'comic_id': comicId,
          'current_page': currentPage,
          'total_pages': totalPages,
        },
      });
    }
  }

  /// Persists the current chapter set (mirror + server) independently of
  /// progress saves. Called after every chapter mutation; both writes carry the
  /// full list, so the backend's replace-set stays correct without progress
  /// saves ever touching chapters.
  Future<void> _persistChapters() async {
    final ReaderState current;
    try {
      current = _current;
    } catch (_) {
      return; // provider disposed mid-op
    }
    if (current.info == null) return;
    final comicId = current.comicId;
    var currentPage = _progressPage(current);
    var totalPages = current.info!.pageCount;
    if (_privacy.covers(comicId)) {
      // Chapters are saved with a place. Privately that is the normal one,
      // left as it was; with none, the chapters last until the comic closes.
      final normal = await _mirrorDb.progressForComic(comicId);
      if (normal == null || !ref.mounted) return;
      currentPage = normal.currentPage;
      totalPages = normal.totalPages;
    }
    final chapters = current.chapters;
    lastWrittenPage = currentPage;
    final chaptersJson = chapters.map((c) => c.toJson()).toList();
    await _mirrorDb.saveProgressLocal(
      comicId: comicId,
      currentPage: currentPage,
      totalPages: totalPages,
      chapters: chaptersJson,
    );
    try {
      await _client.updateProgress(
        comicId: comicId,
        currentPage: currentPage,
        totalPages: totalPages,
        chapters: chapters,
      );
    } catch (_) {
      await _syncQueue?.enqueue({
        'type': 'progress',
        'payload': {
          'comic_id': comicId,
          'current_page': currentPage,
          'total_pages': totalPages,
          'chapters': chaptersJson,
        },
      });
    }
  }

  Future<void> saveProgressNow() => _saveProgress();

  /// Goes private part way through a comic, or back. Going private takes back
  /// what this sitting saved: the comic leaves Read, or returns to the page it
  /// had. Going back saves the page on screen like any other.
  Future<void> setPrivate(bool on) async {
    if (_privacy.covers(comicId) == on) return;
    _saveTimer?.cancel();
    _privacy.set(comicId, on);
    if (!on) _privacy.forgetPlace(comicId);
    await _saveProgress();
    if (!on) return;
    // A save still on its way would reach the server after what takes it back.
    await _saving;
    await _takeBack();
  }

  Future<void> _takeBack() async {
    final now = await _mirrorDb.progressForComic(comicId);
    final before = _before;
    final bookmarks = ref.mounted ? state.value?.bookmarks : null;
    if (now == null ||
        (now.currentPage == before?.currentPage &&
            now.totalPages == before?.totalPages &&
            now.updatedAt == before?.updatedAt)) {
      return;
    }
    if (before == null) {
      await _mirrorDb.deleteProgressLocal(comicId);
      try {
        await _client.batchDeleteProgress([comicId]);
      } catch (_) {
        await _syncQueue?.enqueue({
          'type': 'progress_delete',
          'payload': {'comic_id': comicId},
        });
      }
      return;
    }
    await _mirrorDb.restoreProgressLocal(
        comicId: comicId,
        currentPage: before.currentPage,
        totalPages: before.totalPages,
        updatedAt: before.updatedAt);
    try {
      await _client.updateProgress(
          comicId: comicId,
          currentPage: before.currentPage,
          totalPages: before.totalPages,
          bookmarks: bookmarks);
    } catch (_) {
      await _syncQueue?.enqueue({
        'type': 'progress',
        'payload': {
          'comic_id': comicId,
          'current_page': before.currentPage,
          'total_pages': before.totalPages,
        },
      });
    }
  }
}

/// Why a comic couldn't be opened, in words for the reader's dead end.
class ReaderOpenException implements Exception {
  final String message;
  const ReaderOpenException(this.message);
  @override
  String toString() => message;
}

final readerProvider = AsyncNotifierProvider.family
    .autoDispose<ReaderNotifier, ReaderState, ReaderKey>(
  (arg) => ReaderNotifier(
    arg.comicId,
    arg.comicPath,
    seriesIssues: arg.seriesIssues,
    currentIssueIndex: arg.currentIssueIndex,
  ),
  // A comic file that failed to download isn't fetched again and again:
  // the reader says why at once.
  retry: (count, error) => error is ReaderOpenException
      ? null
      : ProviderContainer.defaultRetry(count, error),
);

/// Page sizes for a comic from the Gutter server's manifest; null on other
/// sources (they answer unknown paths with HTML), the local source, or any
/// error. Pairing treats null/unknown as portrait.
final pageManifestProvider = FutureProvider.family<List<Size?>?, String>(
    (ref, comicId) async =>
        (await ref.watch(_manifestProvider(comicId).future))?.sizes);

/// Whether the server can draw [comicId]'s pages larger for zooming in (a PDF
/// on LCS).
final largerPagesProvider = FutureProvider.family<bool, String>(
    (ref, comicId) async =>
        (await ref.watch(_manifestProvider(comicId).future))?.larger ?? false);

final _manifestProvider =
    FutureProvider.family<({List<Size?> sizes, bool larger})?, String>(
        (ref, comicId) async {
  if (isOpenedComic(comicId) ||
      !ref.watch(isCustomSourceProvider) ||
      ref.watch(isLocalSourceProvider)) {
    return null;
  }
  try {
    return await ref.watch(apiClientProvider).fetchManifest(comicId);
  } catch (_) {
    return null;
  }
});
