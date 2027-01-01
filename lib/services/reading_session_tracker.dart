import 'package:flutter/foundation.dart' show visibleForTesting;
import '../services/api_client.dart';
import '../services/sync_queue.dart';

class ReadingSessionTracker {
  DateTime? _sessionStart;

  /// Times the session, not the clock on the wall: setting that right midway
  /// would count as years of reading.
  Stopwatch _time = Stopwatch();
  Duration _before = Duration.zero;

  int _sessionStartPage;
  /// Pages read before the last jump; pages read is measured from the start
  /// page, so a jump re-bases it instead of counting the pages it skipped.
  int _pagesBeforeJump = 0;
  final String comicId;
  final String Function() deriveSeriesId;

  /// Reading privately: nothing is timed or sent while this is set.
  bool private = false;

  /// What this sitting has recorded so far: leaving the app ends a session.
  final _recorded = <({DateTime startedAt, Future<void> saved})>[];

  ApiClient? client;
  SyncQueue? syncQueue;
  /// Called once a session is saved (not when it's queued offline).
  void Function()? onRecorded;

  @visibleForTesting
  set startedAtForTesting(DateTime t) {
    _sessionStart = t;
    _before = DateTime.now().difference(t);
  }

  ReadingSessionTracker({
    required this.comicId,
    required this.deriveSeriesId,
    required int initialPage,
  }) : _sessionStartPage = initialPage {
    _start();
  }

  void _start() {
    _sessionStart = DateTime.now();
    _time = Stopwatch()..start();
    _before = Duration.zero;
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

  /// Stops the clock without a session, for one too short to record: nobody is
  /// reading until [resume].
  void stop() => _sessionStart = null;

  /// Done once every session recorded so far is saved or queued.
  Future<void> get saved => Future.wait([for (final s in _recorded) s.saved]);

  void resume(int currentPage) {
    _start();
    _sessionStartPage = currentPage;
    _pagesBeforeJump = 0;
  }

  /// Takes back what this sitting recorded: the comic is private now.
  Future<void> takeBack() async {
    final client = this.client, queue = syncQueue, told = onRecorded;
    final sessions = [..._recorded];
    _recorded.clear();
    if (sessions.isEmpty) return;
    for (final s in sessions) {
      try {
        await s.saved;
        await queue?.removeSession(comicId, s.startedAt);
        await client?.takeBackSession(comicId, s.startedAt);
      } catch (_) {
        // It stays recorded.
      }
    }
    told?.call();
  }

  void jumped(int from, int to) {
    _pagesBeforeJump += (from - _sessionStartPage).abs();
    _sessionStartPage = to;
  }

  /// Pages read in this session, with the reader on [currentPage].
  int pagesReadTo(int currentPage) =>
      _pagesBeforeJump + (currentPage - _sessionStartPage).abs();

  void endSessionWithPage(int currentPage) {
    if (private) {
      _sessionStart = null;
      return;
    }
    if (_sessionStart == null || client == null) return;
    final startedAt = _sessionStart!;
    final durationS = (_before + _time.elapsed).inSeconds;
    if (durationS < 5) return;

    final pagesRead = pagesReadTo(currentPage);
    final seriesId = deriveSeriesId();

    final saved = client!.postReadingSession(
      comicId: comicId,
      seriesId: seriesId,
      startedAt: startedAt,
      pagesRead: pagesRead,
      durationS: durationS,
    ).then((_) => onRecorded?.call()).catchError((_) async {
      await syncQueue?.enqueue({
        'type': 'session',
        'payload': {
          'comic_id': comicId,
          'series_id': seriesId,
          'started_at': startedAt.toUtc().toIso8601String(),
          'pages_read': pagesRead,
          'duration_s': durationS,
        },
      });
    });

    _recorded.add((startedAt: startedAt, saved: saved));
    _sessionStart = null;
  }
}
