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
  const ServerNotice({required this.id, required this.title, this.text = ''});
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
                text: n['text'] as String? ?? ''),
      ],
    );
  }

  bool get isBusy => isScanning || pipelineRunning;

  double get progress => total > 0 ? scanned / total : 0;
}
