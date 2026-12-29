import 'package:flutter/foundation.dart' show visibleForTesting;
import '../services/api_client.dart';
import '../services/sync_queue.dart';

class ReadingSessionTracker {
  DateTime? _sessionStart;
  int _sessionStartPage;
  /// Pages read before the last jump; pages read is measured from the start
  /// page, so a jump re-bases it instead of counting the pages it skipped.
  int _pagesBeforeJump = 0;
  final String comicId;
  final String Function() deriveSeriesId;

  /// Reading privately: nothing is timed or sent while this is set.
  bool private = false;

  ApiClient? client;
  SyncQueue? syncQueue;
  /// Called once a session is saved (not when it's queued offline).
  void Function()? onRecorded;

  @visibleForTesting
  set startedAtForTesting(DateTime t) => _sessionStart = t;

  ReadingSessionTracker({
    required this.comicId,
    required this.deriveSeriesId,
    required int initialPage,
  }) : _sessionStartPage = initialPage {
    _sessionStart = DateTime.now();
  }

  void updateCaptures(
      {required ApiClient client,
      SyncQueue? syncQueue,
      void Function()? onRecorded}) {
    this.client = client;
    this.syncQueue = syncQueue;
    this.onRecorded = onRecorded;
  }

  void pause(int currentPage) {
    endSessionWithPage(currentPage);
  }

  void resume(int currentPage) {
    _sessionStart = DateTime.now();
    _sessionStartPage = currentPage;
    _pagesBeforeJump = 0;
  }

  void jumped(int from, int to) {
    _pagesBeforeJump += (from - _sessionStartPage).abs();
    _sessionStartPage = to;
  }

  void endSessionWithPage(int currentPage) {
    if (private) {
      _sessionStart = null;
      return;
    }
    if (_sessionStart == null || client == null) return;
    final startedAt = _sessionStart!;
    final durationS = DateTime.now().difference(startedAt).inSeconds;
    if (durationS < 5) return;

    final pagesRead =
        _pagesBeforeJump + (currentPage - _sessionStartPage).abs();
    final seriesId = deriveSeriesId();

    client!.postReadingSession(
      comicId: comicId,
      seriesId: seriesId,
      startedAt: startedAt,
      pagesRead: pagesRead,
      durationS: durationS,
    ).then((_) => onRecorded?.call()).catchError((_) {
      syncQueue?.enqueue({
        'type': 'session',
        'payload': {
          'comic_id': comicId,
          'series_id': seriesId,
          'started_at': startedAt.toIso8601String(),
          'pages_read': pagesRead,
          'duration_s': durationS,
        },
      });
    });

    _sessionStart = null;
  }
}
