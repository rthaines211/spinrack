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

  /// The guess's page on ComicVine, and its other name if that's what fits.
  final String guessUrl, guessAlsoNamed;

  /// A series of annuals that shows inside this one; empty for any other.
  final String parentId, parentName;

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
    this.guessUrl = '',
    this.guessAlsoNamed = '',
    this.parentId = '',
    this.parentName = '',
  });

  VolumeHit get guess => VolumeHit(
        source: guessSource,
        volumeId: guessVolumeId,
        name: guessName,
        year: guessYear,
        publisher: guessPublisher,
        issueCount: guessIssueCount,
        coverUrl: guessCoverUrl,
        url: guessUrl,
        alsoNamed: guessAlsoNamed,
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
        guessUrl: j['guess_url'] as String? ?? '',
        guessAlsoNamed: j['guess_also_named'] as String? ?? '',
        parentId: j['parent_id'] as String? ?? '',
        parentName: j['parent_name'] as String? ?? '',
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

  /// Its page on ComicVine or the Grand Comics Database, to look it up; empty
  /// from a server that doesn't say.
  final String url;

  /// The other name of it that the search or the folder goes by; empty when
  /// [name] is.
  final String alsoNamed;

  const VolumeHit({
    required this.source,
    required this.volumeId,
    required this.name,
    required this.year,
    required this.publisher,
    required this.issueCount,
    required this.coverUrl,
    this.likely = false,
    this.url = '',
    this.alsoNamed = '',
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
        url: j['url'] as String? ?? '',
        alsoNamed: j['also_named'] as String? ?? '',
      );

  /// The same published series; ids alone overlap between databases.
  bool isSame(VolumeHit? other) =>
      other != null && source == other.source && volumeId == other.volumeId;

  /// "Night Courier (2019)".
  String get label => year.isEmpty ? name : '$name ($year)';
}

/// A series that LCS matched without asking anyone.
class MatchedItem {
  final String seriesId, name, localCoverUrl;

  /// When it began, from the folder's name or what someone typed; 0 when
  /// neither says.
  final int year;
  final int issueCount;
  final VolumeHit match;

  /// See [ReviewItem.parentName].
  final String parentName;

  MatchedItem.fromJson(Map<String, dynamic> j)
      : seriesId = j['series_id'] as String? ?? '',
        name = j['name'] as String? ?? '',
        localCoverUrl = j['local_cover_url'] as String? ?? '',
        year = (j['year'] as num?)?.toInt() ?? 0,
        issueCount = (j['issue_count'] as num?)?.toInt() ?? 0,
        match = VolumeHit.fromJson(j['match'] as Map<String, dynamic>? ?? {}),
        parentName = j['parent_name'] as String? ?? '';
}

/// Where a series' details come from.
class DetailSources {
  /// The match's page; empty without a match.
  final String url;

  /// The issues it lacks between the ones that are there.
  final List<int> missing;

  /// The details someone typed: the series', and each comic's by its id.
  final List<String> typed;
  final Map<String, List<String>> typedIssues;

  /// How big each comic's file is, in bytes, by its id. Empty from an older
  /// LCS.
  final Map<String, int> sizes;

  /// A match has other details to go back to; else the comic files do.
  bool get isMatched => url.isNotEmpty;

  DetailSources.fromJson(Map<String, dynamic> j)
      : url = j['url'] as String? ?? '',
        missing = [
          for (final n in j['missing'] as List? ?? const []) (n as num).toInt(),
        ],
        typed = [...(j['typed'] as List? ?? const []).cast<String>()],
        typedIssues = {
          for (final MapEntry(:key, :value)
              in (j['issues'] as Map<String, dynamic>? ?? const {}).entries)
            key: [...(value as List).cast<String>()],
        },
        sizes = {
          for (final MapEntry(:key, :value)
              in (j['sizes'] as Map<String, dynamic>? ?? const {}).entries)
            key: (value as num).toInt(),
        };

  String get missingLine => missingLineOf(missing);
}

/// "Missing 7, 12 and 13", with runs as "3–6"; empty when nothing is.
String missingLineOf(List<int> missing) {
  if (missing.isEmpty) return '';
  final parts = <String>[];
  var shown = 0;
  for (var i = 0; i < missing.length && parts.length < 6;) {
    var j = i;
    while (j + 1 < missing.length && missing[j + 1] == missing[j] + 1) {
      j++;
    }
    if (j - i >= 2) {
      parts.add('${missing[i]}–${missing[j]}');
    } else {
      j = i;
      parts.add('${missing[i]}');
    }
    shown += j - i + 1;
    i = j + 1;
  }
  if (shown < missing.length) parts.add('${missing.length - shown} more');
  return 'Missing ${parts.length == 1 ? parts.single : '${parts.take(parts.length - 1).join(', ')} and ${parts.last}'}';
}

/// Who [url] belongs to, for the credit under a match's details.
String matchSiteName(String url) =>
    url.contains('comics.org') ? 'the Grand Comics Database' : 'ComicVine';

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
