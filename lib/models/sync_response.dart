import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The start of the SHA-256 of [ids], sorted, with a line feed after each.
/// LCS does the same (`idDigest` in its `server/sync.go`).
String idDigest(Iterable<String> ids) {
  final text = StringBuffer();
  for (final id in ids.toList()..sort()) {
    text.write('$id\n');
  }
  return sha256.convert(utf8.encode(text.toString())).toString().substring(0, 32);
}

/// Which series, places, queues and arcs there are, without their ids.
typedef IdDigests = ({
  String series,
  String progress,
  String queues,
  String arcs,
});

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

  /// Sent by LCS in place of the id lists; null from any other server and from
  /// an older LCS. The mirror prunes nothing then, and when it doesn't have the
  /// same ids afterwards, `SyncEngine` asks for the lists.
  final IdDigests? digests;
  /// The usual spelling of publishers LCS has under another one:
  /// `{'VIZ Media': 'Viz'}`. It sends the series with the name they had,
  /// because an older SpinRack locks by that.
  final Map<String, String> publisherNames;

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
    this.digests,
    this.publisherNames = const {},
  });

  factory SyncResponse.fromJson(Map<String, dynamic> json) {
    final digests = json['id_digests'] as Map<String, dynamic>?;
    return SyncResponse(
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
      complete: digests == null,
      digests: digests == null
          ? null
          : (
              series: digests['series'] as String,
              progress: digests['progress'] as String,
              queues: digests['queues'] as String,
              arcs: digests['arcs'] as String,
            ),
    );
  }
}
