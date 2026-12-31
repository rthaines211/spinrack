class ReviewItem {
  final String seriesId;
  final String name;
  final String state;
  final String localCoverUrl;
  final String guessVolumeId;
  final String guessSource;
  final String guessName;
  final String guessPublisher;
  final String guessYear;
  final int guessIssueCount;
  final String guessCoverUrl;

  /// The series it could be, likeliest first; empty when the server only has a
  /// guess.
  final List<VolumeHit> candidates;

  /// The server is nearly sure of its guess, so it can be accepted together
  /// with others. False from a server that doesn't say.
  final bool likely;

  /// Why the server couldn't look it up, in words for a person; empty when it
  /// could.
  final String reason;

  const ReviewItem({
    required this.seriesId,
    required this.name,
    required this.state,
    required this.localCoverUrl,
    required this.guessVolumeId,
    required this.guessSource,
    required this.guessName,
    required this.guessPublisher,
    required this.guessYear,
    required this.guessIssueCount,
    required this.guessCoverUrl,
    this.candidates = const [],
    this.likely = false,
    this.reason = '',
  });

  VolumeHit get guess => VolumeHit(
        source: guessSource,
        volumeId: guessVolumeId,
        name: guessName,
        year: guessYear,
        publisher: guessPublisher,
        issueCount: guessIssueCount,
        coverUrl: guessCoverUrl,
      );

  /// What to offer before anyone searches.
  List<VolumeHit> get choices => candidates.isNotEmpty || !hasGuess
      ? candidates
      : [guess];

  bool get hasGuess => guessVolumeId.isNotEmpty;
  bool get isCollection => state == 'collection';

  factory ReviewItem.fromJson(Map<String, dynamic> j) => ReviewItem(
        seriesId: j['series_id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        state: j['state'] as String? ?? '',
        localCoverUrl: j['local_cover_url'] as String? ?? '',
        guessVolumeId: j['guess_volume_id'] as String? ?? '',
        guessSource: j['guess_source'] as String? ?? '',
        guessName: j['guess_name'] as String? ?? '',
        guessPublisher: j['guess_publisher'] as String? ?? '',
        guessYear: j['guess_year'] as String? ?? '',
        guessIssueCount: (j['guess_issue_count'] as num?)?.toInt() ?? 0,
        guessCoverUrl: j['guess_cover_url'] as String? ?? '',
        candidates: [
          for (final c in j['candidates'] as List? ?? const [])
            VolumeHit.fromJson(c as Map<String, dynamic>),
        ],
        likely: j['likely'] == true,
        reason: j['reason'] as String? ?? '',
      );
}

class VolumeHit {
  final String source;
  final String volumeId;
  final String name;
  final String year;
  final String publisher;
  final int issueCount;
  final String coverUrl;

  /// The server puts the likeliest first, and says here when that one is
  /// clearly ahead of the others. False from a server that doesn't say.
  final bool likely;

  const VolumeHit({
    required this.source,
    required this.volumeId,
    required this.name,
    required this.year,
    required this.publisher,
    required this.issueCount,
    required this.coverUrl,
    this.likely = false,
  });

  factory VolumeHit.fromJson(Map<String, dynamic> j) => VolumeHit(
        source: j['source'] as String? ?? '',
        volumeId: j['volume_id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        year: j['year'] as String? ?? '',
        publisher: j['publisher'] as String? ?? '',
        issueCount: (j['issue_count'] as num?)?.toInt() ?? 0,
        coverUrl: j['cover_url'] as String? ?? '',
        likely: j['likely'] == true,
      );

  /// The same published series; ids alone overlap between databases.
  bool isSame(VolumeHit? other) =>
      other != null && source == other.source && volumeId == other.volumeId;

  /// "Night Courier (2019)".
  String get label => year.isEmpty ? name : '$name ($year)';
}

/// The words to look [name] up by: without the year and other brackets, which
/// ComicVine's search takes literally.
String matchQuery(String name) => name
    .replaceAll(RegExp(r'\([^)]*\)'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// What a series in the library is matched to.
class SeriesMatch {
  final String seriesId, name;

  /// 'matched', 'unsure', 'no_match', 'skipped' (a person said it has none),
  /// 'waiting' (not looked up yet) or 'collection'.
  final String state;

  /// Nobody confirmed the match.
  final bool auto;
  final VolumeHit? match;

  const SeriesMatch({
    required this.seriesId,
    required this.name,
    required this.state,
    this.auto = false,
    this.match,
  });

  factory SeriesMatch.fromJson(Map<String, dynamic> j) => SeriesMatch(
        seriesId: j['series_id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        state: j['state'] as String? ?? '',
        auto: j['auto'] as bool? ?? false,
        match: j['match'] == null
            ? null
            : VolumeHit.fromJson(j['match'] as Map<String, dynamic>),
      );
}
