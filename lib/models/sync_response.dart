class SyncResponse {
  final int serverTime;
  final List<Map<String, dynamic>> series;
  final List<Map<String, dynamic>> progress;
  final List<String> seriesIds;
  final List<String> progressIds;
  final List<Map<String, dynamic>> queues;
  final List<String> queueIds;
  final List<Map<String, dynamic>> arcs;
  final List<String> arcIds;

  /// False for servers with no queues or arcs (Komga): the mirror then keeps
  /// its local ones instead of pruning them to the empty id lists.
  final bool serverHasQueues;

  /// False when the id lists may miss some of the library (an OPDS crawl
  /// cut short): the mirror then upserts but prunes nothing.
  final bool complete;

  /// Which LCS answered (see `lcs_identity.dart`); null from an older one and
  /// from every other kind of server.
  final String? serverId;

  /// The usual spelling of publishers LCS has under another one:
  /// `{'VIZ Media': 'Viz'}`. It sends the series with the name they had,
  /// because an older SpinRack locks by that.
  final Map<String, String> publisherNames;

  /// The directions and stars that changed, when they were asked for.
  final List<Map<String, dynamic>> seriesReading;

  const SyncResponse({
    required this.serverTime,
    required this.series,
    required this.progress,
    required this.seriesIds,
    required this.progressIds,
    this.queues = const [],
    this.queueIds = const [],
    this.arcs = const [],
    this.arcIds = const [],
    this.serverHasQueues = true,
    this.complete = true,
    this.serverId,
    this.publisherNames = const {},
    this.seriesReading = const [],
  });

  factory SyncResponse.fromJson(Map<String, dynamic> json) {
    return SyncResponse(
      serverId: json['server_id'] as String?,
      publisherNames:
          (json['publisher_names'] as Map<String, dynamic>? ?? const {})
              .cast<String, String>(),
      seriesReading: (json['series_reading'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>(),
      serverTime: json['server_time'] as int? ?? 0,
      series: (json['series'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>(),
      progress: (json['progress'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>(),
      seriesIds: (json['series_ids'] as List<dynamic>? ?? []).cast<String>(),
      progressIds: (json['progress_ids'] as List<dynamic>? ?? [])
          .cast<String>(),
      queues: (json['queues'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>(),
      queueIds: (json['queue_ids'] as List<dynamic>? ?? []).cast<String>(),
      arcs: (json['arcs'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>(),
      arcIds: (json['arc_ids'] as List<dynamic>? ?? []).cast<String>(),
    );
  }
}
