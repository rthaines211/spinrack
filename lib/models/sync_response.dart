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

  /// Comics and series that have another id now, under the old one. This and the
  /// three below are only from an LCS that knows several devices share it.
  final Map<String, String> movedComics;
  final Map<String, String> movedSeries;

  /// All the bookmarks of each comic in which one was added or removed; null
  /// from a server that doesn't share them.
  final Map<String, List<Map<String, dynamic>>>? bookmarks;

  /// The collections and smart lists, with their `digest`; null when they are
  /// as they were.
  final Map<String, dynamic>? lists;

  /// The library was put back from an older copy than the last sync, and
  /// nothing else is in this answer: see `SyncEngine`.
  final bool wentBack;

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
    this.movedComics = const {},
    this.movedSeries = const {},
    this.bookmarks,
    this.lists,
    this.wentBack = false,
  });

  factory SyncResponse.fromJson(Map<String, dynamic> json) {
    final moved = json['moved'] as Map<String, dynamic>? ?? const {};
    return SyncResponse(
      movedComics: (moved['comics'] as Map<String, dynamic>? ?? const {})
          .cast<String, String>(),
      movedSeries: (moved['series'] as Map<String, dynamic>? ?? const {})
          .cast<String, String>(),
      bookmarks: (json['bookmarks'] as Map<String, dynamic>?)?.map((id, list) =>
          MapEntry(id, (list as List<dynamic>).cast<Map<String, dynamic>>())),
      lists: json['lists'] as Map<String, dynamic>?,
      wentBack: json['went_back'] as bool? ?? false,
      serverId: json['server_id'] as String?,
      publisherNames:
          (json['publisher_names'] as Map<String, dynamic>? ?? const {})
              .cast<String, String>(),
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
