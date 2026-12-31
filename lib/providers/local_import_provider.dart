import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../config/flavor.dart';
import '../models/free_shelf.dart';
import '../models/server_source.dart';
import '../services/comic_files.dart';
import '../services/keep_awake.dart';
import '../services/local_import.dart';
import '../services/pdf_pages.dart';
import 'cache_providers.dart';
import 'download_provider.dart';
import 'free_shelf_provider.dart';
import 'mirror_provider.dart';
import 'navigation_provider.dart';
import 'server_actions.dart';
import 'source_provider.dart';

/// The Files picker and the comics picked in it; tests give their own.
final comicFilesProvider = Provider<ComicFiles>((ref) => const ComicFiles());

/// Pepper&Carrot #1 by David Revoy (CC BY 4.0), for a first read with no
/// server and no files. Show [sampleComicCredit] wherever it is offered.
const sampleComicAsset = 'assets/sample/pepper_carrot_001.cbz';
const sampleComicCredit =
    'Pepper&Carrot by David Revoy, CC BY 4.0, www.peppercarrot.com';

/// The most a free shelf download may be: these books run 30 to 60 MB, so
/// anything far past that is not a comic.
const maxFreeDownloadBytes = 500 * 1024 * 1024;

class FreeShelfDownloadException implements Exception {
  final String message;
  const FreeShelfDownloadException(this.message);
  @override
  String toString() => 'FreeShelfDownloadException($message)';
}

/// One picked file: [problem] is null when it was imported.
typedef ImportOutcome = ({String fileName, String? problem});

/// What came of a pick. [alreadyHere] comics of a folder were on the device
/// and left alone. An import that ended early says why in [ended], with the
/// [notTried] comics that were left. [unread] names folders inside the picked
/// one that couldn't be opened.
class ImportReport {
  final List<ImportOutcome> outcomes;
  final int alreadyHere;
  final FetchProblem? ended;
  final int notTried;
  final List<String> unread;

  /// The last comic imported.
  final String? comicId;

  const ImportReport({
    this.outcomes = const [],
    this.comicId,
    this.alreadyHere = 0,
    this.ended,
    this.notTried = 0,
    this.unread = const [],
  });

  int get imported => outcomes.where((o) => o.problem == null).length;
}

/// A picked folder, before anything in it is fetched: [comics] are new here,
/// and take about [bytes] (null when a cloud didn't give every size).
typedef FolderImport = ({
  int comics,
  int alreadyHere,
  int? bytes,
  int? freeBytes,
  List<String> unread,
});

/// One comic to import: [fetch] gives the path of a temp file, called [name],
/// that is the import's to delete. [size] and [byName] are [findImported]'s.
typedef _Job = ({
  String name,
  int? size,
  bool byName,
  Future<String> Function() fetch,
});

typedef _Imported = ({
  List<ImportOutcome> outcomes,
  FetchProblem? ended,
  String? comicId,
});

String importProblem(LocalImportError e) => switch (e) {
      LocalImportError.notAZip =>
        "This isn't a comic $appName can open. It may be damaged, or named "
            'wrong: it opens CBZ, CBR, CB7, CBT, PDF and ePUB files.',
      LocalImportError.noImages =>
        'There are no pictures in it, so there is nothing to read.',
      LocalImportError.alreadyImported => "It's in your Library already.",
      LocalImportError.tooLarge =>
        'Too large (over 4 GB unpacked, or 512 MB for a 7z). Split it '
            'into smaller files and import those.',
      LocalImportError.encrypted =>
        'Password-protected. Remove the password and try again.',
      LocalImportError.unsupported =>
        'This kind of CBR or CB7 can\'t be opened (it may be one part of a set). '
            'Save it again as a CBZ and import that.',
      LocalImportError.damagedPdf =>
        'This PDF is damaged. Download it again and try once more.',
      LocalImportError.locked =>
        'Copy-locked by the store it came from, so it can\'t be opened here.',
      LocalImportError.textBook =>
        'A text book. $appName opens ePUBs whose pages are pictures.',
      LocalImportError.damagedEpub =>
        'This ePUB is damaged. Download it again and try once more.',
    };

/// Draws PDF pages for the import; tests give their own.
final pdfPagesProvider = Provider<PdfPages>((ref) => const PdfPages());

/// How far the PDF being imported is, or null when none is. Drawing a page
/// takes a moment, so a long PDF counts its pages.
final pdfImportProvider =
    NotifierProvider<PdfImportNotifier, ({int page, int pages})?>(
        PdfImportNotifier.new);

class PdfImportNotifier extends Notifier<({int page, int pages})?> {
  @override
  ({int page, int pages})? build() => null;

  void show(({int page, int pages})? at) => state = at;
}

/// Whether the comic whose turn it is is still on its way from a cloud.
final comicFetchingProvider =
    NotifierProvider<ComicFetchingNotifier, bool>(ComicFetchingNotifier.new);

class ComicFetchingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void show(bool on) => state = on;
}

/// How far a running import is, or null when none runs. A total of 0: still
/// looking through a folder.
final localImportProvider =
    NotifierProvider<LocalImportNotifier, ({int done, int total})?>(
        LocalImportNotifier.new);

class LocalImportNotifier extends Notifier<({int done, int total})?> {
  @override
  ({int done, int total})? build() => null;

  bool _picking = false;
  bool _stopped = false;

  /// Whether [stop] has something to end: an import from Files.
  bool get canStop => _picking && state != null;

  /// Whether an import runs, or its picker is open.
  bool get busy => _picking || state != null;

  /// Ends the import from Files: the comic on its way is dropped, one being
  /// unpacked is finished, and the rest aren't fetched.
  Future<void> stop() async {
    if (!canStop) return;
    _stopped = true;
    await ref.read(comicFilesProvider).stop();
  }

  /// Picks comics in Files, or a [folder] of them, and imports them into the
  /// active (local) source, one by one, then lists them in Downloads and syncs
  /// so the Library shows them. A comic in a cloud is fetched when its turn
  /// comes, and one that is on the device already isn't. A folder can hold
  /// hundreds: [confirm] is asked first. Null: cancelled, at the picker or
  /// there.
  /// [intoLocal] is the one-step path from onboarding and Servers: the local
  /// source becomes active (made if there is none) and the Library opens,
  /// but only once there is something to import, so a cancel changes nothing.
  /// [opened]: no picker, the comics are the ones opened with the app.
  /// Free: no Pro gate, never [DownloadManager.enqueue].
  Future<ImportReport?> pickAndImport({
    bool intoLocal = false,
    bool folder = false,
    bool opened = false,
    Future<bool> Function(FolderImport)? confirm,
  }) async {
    if (busy) return null;
    final files = ref.read(comicFilesProvider);
    _picking = true;
    _stopped = false;
    try {
      if (folder) state = (done: 0, total: 0);
      final ComicPick? pick;
      try {
        pick = opened
            ? await files.opened()
            : await files.pick(folder: folder);
      } on ComicFetchException catch (e) {
        if (e.problem == FetchProblem.stopped) return null;
        rethrow;
      }
      if (pick == null) return null;
      try {
        return await _importPick(files, pick,
            intoLocal: intoLocal, confirm: folder ? confirm : null);
      } finally {
        files.close().ignore();
      }
    } finally {
      _picking = false;
      state = null;
    }
  }

  Future<ImportReport?> _importPick(ComicFiles files, ComicPick pick,
      {required bool intoLocal,
      Future<bool> Function(FolderImport)? confirm}) async {
    final names = importNames(pick.comics);
    var comics = [
      for (final (i, c) in pick.comics.indexed) (comic: c, name: names[i])
    ];
    var alreadyHere = 0;
    if (confirm != null) {
      final docsDir = await ref.read(docsDirProvider.future);
      final sourceId = intoLocal
          ? ref
              .read(sourceListProvider)
              .where((s) => s.type == SourceType.local)
              .firstOrNull
              ?.id
          : ref.read(activeSourceProvider).id;
      if (sourceId != null) {
        comics = [
          for (final c in comics)
            if (findImported(docsDir, sourceId, c.name,
                    size: c.comic.size, byName: true) ==
                null)
              c
        ];
      }
      alreadyHere = pick.comics.length - comics.length;
      if (comics.isEmpty) {
        return ImportReport(alreadyHere: alreadyHere, unread: pick.unread);
      }
      final sizes = [for (final c in comics) c.comic.size];
      final go = await confirm((
        comics: comics.length,
        alreadyHere: alreadyHere,
        bytes: sizes.contains(null)
            ? null
            : sizes.fold<int>(0, (sum, size) => sum + size!),
        freeBytes: await deviceFreeBytes(),
        unread: pick.unread,
      ));
      if (!go) return null;
    }
    final report = await _import([
      for (final c in comics)
        (
          name: c.name,
          size: c.comic.size,
          byName: false,
          fetch: () => files.fetch(c.comic, name: c.name),
        )
    ], intoLocal);
    return ImportReport(
        outcomes: report.outcomes,
        comicId: report.comicId,
        alreadyHere: alreadyHere,
        ended: report.ended,
        notTried: comics.length - report.outcomes.length,
        unread: pick.unread);
  }

  /// The bundled sample ([sampleComicAsset]), imported like a picked file
  /// through the same one-step path, so the Library opens on it. Already
  /// imported: the import says so and the Library still opens.
  Future<List<ImportOutcome>> importSample() async {
    if (state != null) return const [];
    // The temp copy's name is what the import parses.
    const name = sampleComicFile;
    final report = await _import([
      (
        name: name,
        size: null,
        byName: true,
        fetch: () async {
          final data = await rootBundle.load(sampleComicAsset);
          final path = p.join(Directory.systemTemp.path, name);
          await File(path).writeAsBytes(data.buffer.asUint8List(), flush: true);
          return path;
        }
      )
    ], true);
    return report.outcomes;
  }

  /// A free shelf book: downloads its CBZ to a temp file, then imports it
  /// like the sample (one step into the local source, the Library opens),
  /// with the book's publisher and scan credits kept in its metadata.
  /// Already on the device: the import says so and the Library still opens.
  /// Throws [FreeShelfDownloadException] when the download fails.
  Future<List<ImportOutcome>> importFree(FreeBook book) async {
    if (state != null || !book.available) return const [];
    state = (done: 0, total: 1);
    final Directory dir;
    try {
      dir = await Directory.systemTemp.createTemp('free_shelf');
    } catch (e) {
      state = null;
      throw FreeShelfDownloadException(e.toString());
    }
    final path = p.join(dir.path, book.fileName);
    try {
      await _download(Uri.parse(book.download), File(path));
    } catch (e) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
      throw FreeShelfDownloadException(e.toString());
    } finally {
      state = null;
    }
    try {
      final report = await _import([
        (name: book.fileName, size: null, byName: true, fetch: () async => path)
      ], true, extra: book.importMetadata);
      return report.outcomes;
    } finally {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> _download(Uri url, File to) async {
    final res = await ref
        .read(freeShelfHttpProvider)
        .send(http.Request('GET', url))
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      await res.stream.drain<void>();
      throw HttpException('HTTP ${res.statusCode}', uri: url);
    }
    final sink = to.openWrite();
    var size = 0;
    try {
      await for (final chunk
          in res.stream.timeout(const Duration(seconds: 30))) {
        size += chunk.length;
        if (size > maxFreeDownloadBytes) {
          throw HttpException('Download over the size limit', uri: url);
        }
        sink.add(chunk);
      }
    } finally {
      await sink.close();
    }
  }

  /// [job]'s temp file. A download that lost its connection gets one more try:
  /// iOS cuts it off when the app is left for long. A slow one shows in
  /// [comicFetchingProvider].
  Future<String> _fetch(_Job job) async {
    final fetching = ref.read(comicFetchingProvider.notifier);
    final slow =
        Timer(const Duration(milliseconds: 400), () => fetching.show(true));
    try {
      try {
        return await job.fetch();
      } on ComicFetchException catch (e) {
        if (e.problem != FetchProblem.network) rethrow;
        return await job.fetch();
      }
    } finally {
      slow.cancel();
      fetching.show(false);
    }
  }

  Future<_Imported> _import(
      List<_Job> jobs, bool intoLocal,
      {Map<String, dynamic>? extra}) async {
    if (jobs.isEmpty) return (outcomes: const <ImportOutcome>[], ended: null, comicId: null);
    if (intoLocal) {
      ref.read(navigationProvider.notifier).go(NavDestination.library);
      ref.read(serverActionsProvider).useLocal();
    }
    final sourceId = ref.read(activeSourceProvider).id;
    final outcomes = <ImportOutcome>[];
    FetchProblem? ended;
    String? comicId;
    state = (done: 0, total: jobs.length);
    // iOS stops the app soon after the screen goes off, and the import with it.
    KeepAwake.hold(KeepAwake.import);
    try {
      final docsDir = await ref.read(docsDirProvider.future);
      for (final job in jobs) {
        if (_picking && _stopped) {
          ended = FetchProblem.stopped;
          break;
        }
        String? problem;
        String? path;
        try {
          final here = findImported(docsDir, sourceId, job.name,
              size: job.size, byName: job.byName);
          if (here != null) {
            comicId = here;
            throw LocalImportException(
                LocalImportError.alreadyImported, job.name);
          }
          path = await _fetch(job);
          final comic = await importCbz(
              cbzPath: path,
              docsDir: docsDir,
              sourceId: sourceId,
              extra: extra,
              pdf: ref.read(pdfPagesProvider),
              onPage: (done, total) => ref
                  .read(pdfImportProvider.notifier)
                  .show((page: done, pages: total)));
          comicId = comic.comicId;
          await ref.read(downloadManagerProvider)?.adopt(comic.comicId, sourceId);
        } on ComicFetchException catch (e) {
          if (e.problem != FetchProblem.read) {
            ended = e.problem;
            break;
          }
          problem = 'Files couldn\'t open it. Check that it has finished '
              'downloading, then try again.';
        } on LocalImportException catch (e) {
          problem = importProblem(e.error);
        } catch (_) {
          problem = 'Something went wrong. Try again, or save the file to this '
              'device first.';
        } finally {
          ref.read(pdfImportProvider.notifier).show(null);
          // The fetched copy: don't keep the comic twice.
          try {
            if (path != null) await File(path).delete();
          } catch (_) {}
        }
        outcomes.add((fileName: job.name, problem: problem));
        state = (done: outcomes.length, total: jobs.length);
      }
      try {
        // ponytail: right after a source switch the engine can still be
        // null; wait up to 2 s for it, else the next timed sync lists them.
        for (var i = 0; i < 20 && ref.read(syncEngineProvider) == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await ref.read(syncEngineProvider)?.sync(force: true);
      } catch (_) {
        // The next sync (launch, resume, the 60 s timer) lists them.
      }
    } finally {
      KeepAwake.release(KeepAwake.import);
      state = null;
    }
    return (outcomes: outcomes, ended: ended, comicId: comicId);
  }
}
