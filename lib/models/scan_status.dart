/// A comic the server can't read, and why.
class UnreadableComic {
  final String path;

  /// The server's own sentence.
  final String text;
  const UnreadableComic({required this.path, required this.text});

  String get name => path.split('/').last;
}

/// Something the server had to repair, for as long as nobody said OK to it.
class ServerNotice {
  final String id;
  final String title;

  /// What happened and where the damaged file is, in the server's own words.
  final String text;

  /// Damage that is still there: a restart puts the server's good copy back.
  final bool restartMends;
  const ServerNotice(
      {required this.id,
      required this.title,
      this.text = '',
      this.restartMends = false});
}

/// A folder the last scan couldn't read, and why, in the server's own words.
class SkippedFolder {
  final String path;
  final String text;
  const SkippedFolder({required this.path, required this.text});
}

/// What the last good scan changed.
class ScanFound {
  final int newSeries;

  /// The ones in new series too.
  final int newIssues;
  final int removedSeries;
  final int removedIssues;
  const ScanFound({
    this.newSeries = 0,
    this.newIssues = 0,
    this.removedSeries = 0,
    this.removedIssues = 0,
  });

  factory ScanFound.fromJson(Map<String, dynamic> json) => ScanFound(
        newSeries: json['new_series'] as int? ?? 0,
        newIssues: json['new_issues'] as int? ?? 0,
        removedSeries: json['removed_series'] as int? ?? 0,
        removedIssues: json['removed_issues'] as int? ?? 0,
      );
}

/// How the last scan of one series went, or goes.
class SeriesScan {
  final String seriesId;
  final bool running;
  final bool failed;

  /// The series left the library.
  final bool gone;
  final int newIssues;
  final int removedIssues;
  final int stillCopying;
  const SeriesScan({
    required this.seriesId,
    this.running = false,
    this.failed = false,
    this.gone = false,
    this.newIssues = 0,
    this.removedIssues = 0,
    this.stillCopying = 0,
  });

  factory SeriesScan.fromJson(Map<String, dynamic> json) => SeriesScan(
        seriesId: json['series_id'] as String? ?? '',
        running: json['running'] as bool? ?? false,
        failed: json['failed'] as bool? ?? false,
        gone: json['gone'] as bool? ?? false,
        newIssues: json['new_issues'] as int? ?? 0,
        removedIssues: json['removed_issues'] as int? ?? 0,
        stillCopying: json['still_copying'] as int? ?? 0,
      );
}

/// How the last scan of one comics folder went, or goes.
class FolderScan {
  final String path;
  final bool running, failed, stopped;

  /// The server had to look through every folder after all: comics had moved.
  final bool wholeLibrary;
  final int newIssues;
  const FolderScan({
    required this.path,
    this.running = false,
    this.failed = false,
    this.stopped = false,
    this.wholeLibrary = false,
    this.newIssues = 0,
  });

  factory FolderScan.fromJson(Map<String, dynamic> json) => FolderScan(
        path: json['path'] as String? ?? '',
        running: json['running'] as bool? ?? false,
        failed: json['failed'] as bool? ?? false,
        stopped: json['stopped'] as bool? ?? false,
        wholeLibrary: json['whole_library'] as bool? ?? false,
        newIssues: json['new_issues'] as int? ?? 0,
      );
}

/// How a check of every page goes. What it finds is in [ScanStatus.unreadable].
class PageCheck {
  /// never, running, waiting, stopped or done.
  final String state;

  /// scan, reading or quiet_hours, while [state] is waiting.
  final String? waitingFor;
  final int checked;
  final int total;

  /// Comics that couldn't be read then, or are new since.
  final int skipped;
  final DateTime? finishedAt;
  const PageCheck({
    this.state = 'never',
    this.waitingFor,
    this.checked = 0,
    this.total = 0,
    this.skipped = 0,
    this.finishedAt,
  });

  bool get isOn => state == 'running' || state == 'waiting';

  factory PageCheck.fromJson(Map<String, dynamic> json) => PageCheck(
        state: json['state'] as String? ?? 'never',
        waitingFor: json['waiting_for'] as String?,
        checked: json['checked'] as int? ?? 0,
        total: json['total'] as int? ?? 0,
        skipped: json['skipped'] as int? ?? 0,
        finishedAt: DateTime.tryParse(json['finished_at'] as String? ?? ''),
      );
}

/// Whether a file or folder is in the library, and if not, why.
class NotListed {
  final bool listed;

  /// The server's own sentence.
  final String text;

  /// The series it is in, or the one that has another file of it.
  final String? seriesId;
  /// The comic, when it is listed. Null from an older LCS, and for a folder.
  final String? comicId;
  const NotListed(
      {this.listed = false, required this.text, this.seriesId, this.comicId});

  factory NotListed.fromJson(Map<String, dynamic> json) => NotListed(
        listed: json['listed'] as bool? ?? false,
        text: json['text'] as String? ?? '',
        seriesId: json['series_id'] as String?,
        comicId: json['comic_id'] as String?,
      );
}

class ScanStatus {
  final bool isScanning;
  final int scanned;
  final int total;
  final int newCount;
  final int removedCount;
  final DateTime? startedAt;
  final int durationMs;
  final DateTime? lastScanAt;
  final bool pipelineRunning;

  /// File names of ePUBs the server can't list: their store copy-locked them.
  final List<String> lockedEpubs;

  /// Every comic that can't be read, those ePUBs too: the first 200 of
  /// [unreadableCount]. Null from an LCS from before it kept the list.
  final List<UnreadableComic>? unreadable;
  final int unreadableCount;

  /// Folders of annuals shown inside another series, so not counted as series.
  final int tuckedAnnuals;

  /// Why the last scan stopped, in the server's own words; empty when it went
  /// well, and from an LCS from before it said so.
  final String lastScanError;
  final List<ServerNotice> notices;

  /// Null until a scan has gone well since the server started, and from an
  /// LCS from before it counted.
  final ScanFound? found;
  final List<SkippedFolder> skippedFolders;

  /// Folders with comics that a cloud keeps off this Mac, with what to do.
  final List<SkippedFolder> cloudFolders;

  /// Null when no series was scanned by itself since the server started.
  final SeriesScan? seriesScan;

  /// The same for one comics folder.
  final FolderScan? folderScan;

  /// The last scan was stopped by someone.
  final bool stopped;

  /// When the server scans by itself next; null when it doesn't, or when
  /// [saysNext] is off.
  final DateTime? nextScanAt;

  /// A scan is due and starts once this Mac is plugged in.
  final bool waitsForPower;

  /// Whether this LCS says when the next scan is: older ones don't.
  final bool saysNext;

  /// Whether this LCS can say why a comic isn't listed: older ones can't.
  final bool saysWhy;

  const ScanStatus({
    this.isScanning = false,
    this.scanned = 0,
    this.total = 0,
    this.newCount = 0,
    this.removedCount = 0,
    this.startedAt,
    this.durationMs = 0,
    this.lastScanAt,
    this.pipelineRunning = false,
    this.lockedEpubs = const [],
    this.unreadable,
    this.unreadableCount = 0,
    this.tuckedAnnuals = 0,
    this.lastScanError = '',
    this.notices = const [],
    this.found,
    this.skippedFolders = const [],
    this.cloudFolders = const [],
    this.seriesScan,
    this.folderScan,
    this.stopped = false,
    this.nextScanAt,
    this.waitsForPower = false,
    this.saysNext = false,
    this.saysWhy = false,
  });

  factory ScanStatus.fromJson(Map<String, dynamic> json) {
    return ScanStatus(
      isScanning: json['is_scanning'] as bool? ?? false,
      scanned: json['scanned'] as int? ?? 0,
      total: json['total'] as int? ?? 0,
      newCount: json['new_count'] as int? ?? 0,
      removedCount: json['removed_count'] as int? ?? 0,
      startedAt: json['started_at'] != null
          ? DateTime.tryParse(json['started_at'] as String)
          : null,
      durationMs: json['duration_ms'] as int? ?? 0,
      lastScanAt: json['last_scan_at'] != null
          ? DateTime.tryParse(json['last_scan_at'] as String)
          : null,
      pipelineRunning: json['pipeline_running'] as bool? ?? false,
      lockedEpubs: (json['locked_epubs'] as List?)?.cast<String>() ?? const [],
      unreadable: (json['unreadable_comics'] as List?)
          ?.whereType<Map<String, dynamic>>()
          .map((c) => UnreadableComic(
              path: c['path'] as String? ?? '',
              text: c['text'] as String? ?? ''))
          .toList(),
      unreadableCount: json['unreadable_comic_count'] as int? ?? 0,
      tuckedAnnuals: json['tucked_annuals'] as int? ?? 0,
      lastScanError: json['last_scan_error'] as String? ?? '',
      notices: [
        for (final n in (json['notices'] as List? ?? const [])
            .whereType<Map<String, dynamic>>())
          if (n['id'] != null)
            ServerNotice(
                id: '${n['id']}',
                title: n['title'] as String? ?? '',
                text: n['text'] as String? ?? '',
                restartMends: n['kind'] == 'library_damage_found'),
      ],
      found: switch (json['found']) {
        final Map<String, dynamic> f => ScanFound.fromJson(f),
        _ => null,
      },
      skippedFolders: _folders(json['skipped_folders']),
      cloudFolders: _folders(json['cloud_folders']),
      seriesScan: switch (json['series_scan']) {
        final Map<String, dynamic> s => SeriesScan.fromJson(s),
        _ => null,
      },
      folderScan: switch (json['folder_scan']) {
        final Map<String, dynamic> s => FolderScan.fromJson(s),
        _ => null,
      },
      stopped: json['stopped'] as bool? ?? false,
      nextScanAt:
          DateTime.tryParse(json['next_scan_at'] as String? ?? '')?.toLocal(),
      waitsForPower: json['waits_for_power'] as bool? ?? false,
      saysNext: json.containsKey('next_scan_at'),
      saysWhy: json.containsKey('skipped_folders'),
    );
  }

  static List<SkippedFolder> _folders(Object? list) => [
        for (final f in (list as List? ?? const [])
            .whereType<Map<String, dynamic>>())
          SkippedFolder(
              path: f['path'] as String? ?? '',
              text: f['text'] as String? ?? ''),
      ];

  bool get isBusy => isScanning || pipelineRunning;

  double get progress => total > 0 ? scanned / total : 0;
}
