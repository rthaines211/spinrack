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

  /// Folders of annuals shown inside another series, so not counted as series.
  final int tuckedAnnuals;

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
    this.tuckedAnnuals = 0,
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
      tuckedAnnuals: json['tucked_annuals'] as int? ?? 0,
    );
  }

  bool get isBusy => isScanning || pipelineRunning;

  double get progress => total > 0 ? scanned / total : 0;
}
