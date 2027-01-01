import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../config/platform.dart';
import 'mirror_database.dart';
import 'sync_progress.dart';

/// Downloads cover thumbnails for mirrored series into permanent storage
/// (`<coversDir>/<seriesId>.jpg`). Sequential and best-effort: failures are
/// skipped and retried on the next run because coverSyncedAt is only set
/// after a successful write.
class CoverSyncer {
  final MirrorDatabase db;
  final String baseUrl;
  final String coversDir;
  final http.Client httpClient;
  final Map<String, String> headers;

  /// Covers-done reporting for the sync UI.
  final SyncProgressUpdate? onProgress;

  CoverSyncer({
    this.onProgress,
    required this.db,
    required this.baseUrl,
    required this.coversDir,
    http.Client? httpClient,
    this.headers = const {},
  }) : httpClient = httpClient ?? http.Client();

  /// Sweep in progress per covers dir. Every drain (incl. the 60s periodic
  /// one) kicks a sweep unawaited; on a first sync of hundreds of series they
  /// piled up, re-downloading the same covers onto the same files at once.
  static final Map<String, Future<void>> _running = {};

  Future<void> syncCovers() => _running[coversDir] ??=
      _sweep().catchError((_) {}).whenComplete(() {
        // Block body: an arrow would return the removed future — this one —
        // and whenComplete would await itself forever.
        _running.remove(coversDir);
      });

  Future<void> _sweep() async {
    if (isMac) await _deleteLeft();
    final rows = await db.listSeriesNeedingCovers();
    if (rows.isEmpty) return;
    // Never stomp the stage of an engine sync that started meanwhile.
    onProgress?.call((p) => p.next(
        stage: p.running ? null : SyncStage.covers,
        coversDone: 0,
        coversTotal: rows.length));
    try {
      await _download(rows);
    } finally {
      onProgress?.call((p) =>
          p.stage == SyncStage.covers ? p.next(stage: SyncStage.done) : p);
    }
  }

  /// Deletes the covers of series that have left the library, as when a comics
  /// folder was removed. Not before a sync has said what the library holds.
  Future<void> _deleteLeft() async {
    if (await db.getSyncState('last_server_time') == null) return;
    final dir = Directory(coversDir);
    if (!await dir.exists()) return;
    final ids = await db.allSeriesIds();
    await for (final file in dir.list(followLinks: false)) {
      final id = RegExp(r'^(.+)\.jpg(\.tmp)?$').firstMatch(p.basename(file.path));
      if (file is! File || id == null || ids.contains(id[1])) continue;
      try {
        await file.delete();
        evictCover(file.path);
      } on FileSystemException {
        // In use, or gone already: the next sweep looks again.
      }
    }
  }

  Future<void> _download(List<SeriesRow> rows) async {
    for (final row in rows) {
      try {
        final payload = jsonDecode(row.payload) as Map<String, dynamic>;
        final coverUrl = payload['cover_url'] as String? ?? '';
        if (coverUrl.isEmpty) {
          // No cover server-side; mark synced so we don't retry forever.
          await db.markCoverSynced(row.id, row.updatedAt);
          continue;
        }
        final resp = await httpClient
            .get(Uri.parse('$baseUrl$coverUrl'), headers: headers)
            .timeout(const Duration(seconds: 30));
        if (resp.statusCode != 200) continue;
        final path = p.join(coversDir, '${row.id}.jpg');
        await Directory(coversDir).create(recursive: true);
        // Temp + rename so a tile never renders a half-written cover.
        final replaced = isMac && await File(path).exists();
        final tmp = File('$path.tmp');
        await tmp.writeAsBytes(resp.bodyBytes, flush: true);
        await tmp.rename(path);
        // A replaced cover keeps its path, so drop the old decode from the
        // in-memory cache or tiles keep showing it until the app restarts.
        evictCover(path);
        if (replaced) coverChanges._add(path);
        await db.markCoverSynced(row.id, row.updatedAt);
        onProgress?.call((p) => p.next(coversDone: p.coversDone + 1));
      } catch (_) {
        // Network error or malformed payload — skip row, retry on next sync trigger.
      }
    }
  }
}

/// How often each cover's file was replaced: what shows one on the Mac loads it
/// again then, as the picture's name says nothing.
class CoverChanges extends ChangeNotifier {
  final _times = <String, int>{};

  int of(String path) => _times[path] ?? 0;

  void _add(String path) {
    _times[path] = of(path) + 1;
    notifyListeners();
  }
}

final coverChanges = CoverChanges();

/// Decode width tiles use for local covers ([SeriesGridTile]).
const coverDecodeWidth = 700;

/// The widths, in pixels, LCS's shelves have decoded covers at: what is shown
/// on this screen ([coverPixels]).
final _shelfWidths = <int>{};

/// How wide to decode a cover shown [width] points wide: sharp on a Retina
/// screen, and no more than that in memory. [evictCover] then finds it.
int coverPixels(double width, double pixelRatio) {
  final px = (width * pixelRatio).ceil().clamp(1, coverDecodeWidth);
  _shelfWidths.add(px);
  return px;
}

/// Removes a local cover from Flutter's image cache, as decoded at full size
/// and at every width it's shown at. No-op outside a Flutter binding (tests).
void evictCover(String path) {
  try {
    PaintingBinding.instance; // throws without a binding (plain Dart tests)
  } catch (_) {
    return; // nothing is cached anyway
  }
  final file = FileImage(File(path));
  file.evict();
  for (final width in {coverDecodeWidth, ..._shelfWidths}) {
    ResizeImage(file, width: width).evict();
  }
}
