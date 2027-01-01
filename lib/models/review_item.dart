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

  /// The first lines of what it's about; empty when no one wrote any.
  final String description;

  /// It has [fits] of the [of] numbered issues the library has. [of] is 0 when
  /// its issues aren't known yet.
  final int fits, of;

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
    this.description = '',
    this.fits = 0,
    this.of = 0,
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
        description: j['description'] as String? ?? '',
        fits: (j['fits'] as num?)?.toInt() ?? 0,
        of: (j['of'] as num?)?.toInt() ?? 0,
      );

  /// "fits 18 of your 20"; empty when it isn't known.
  String get fitLine => of == 0
      ? ''
      : of == 1
          ? (fits == 1 ? 'has the one you have' : "doesn't have yours")
          : fits == of
              ? 'fits all $of of yours'
              : 'fits ${fits == 0 ? 'none' : fits} of your $of';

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

/// A series a person said has no match.
class SetAsideItem {
  final String seriesId, name, localCoverUrl;

  /// See [MatchedItem.year].
  final int year;
  final int issueCount;

  SetAsideItem.fromJson(Map<String, dynamic> j)
      : seriesId = j['series_id'] as String? ?? '',
        name = j['name'] as String? ?? '',
        localCoverUrl = j['local_cover_url'] as String? ?? '',
        year = (j['year'] as num?)?.toInt() ?? 0,
        issueCount = (j['issue_count'] as num?)?.toInt() ?? 0;
}

/// How far a run through the matching data file is.
typedef MatchingNow = ({int done, int total});

MatchingNow? matchingFrom(Object? j) => j is Map && j['total'] is num
    ? (
        done: (j['done'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num).toInt(),
      )
    : null;

/// One of the last changes to a match, or to the details of several series.
class LibraryChange {
  final int id;
  final DateTime at;

  /// No person did it.
  final bool byLcs;

  /// The series a match is of; empty when it's about several series' details.
  final String seriesId, name, localCoverUrl;

  /// 'open', 'matched', 'skipped' or 'collection', and what to when matched.
  final String wasState, nowState;
  final VolumeHit? was, now;

  /// How many series got other details, and which.
  final int series;
  final Map<String, String> fields;

  final bool undone, canUndo;

  bool get isDetails => seriesId.isEmpty;

  LibraryChange.fromJson(Map<String, dynamic> j)
      : id = (j['id'] as num).toInt(),
        at = DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
        byLcs = j['by_lcs'] == true,
        seriesId = j['series_id'] as String? ?? '',
        name = j['name'] as String? ?? '',
        localCoverUrl = j['local_cover_url'] as String? ?? '',
        wasState = _state(j['was']),
        nowState = _state(j['now']),
        was = _match(j['was']),
        now = _match(j['now']),
        series = (j['series'] as num?)?.toInt() ?? 0,
        fields = {
          for (final MapEntry(:key, :value)
              in (j['fields'] as Map<String, dynamic>? ?? const {}).entries)
            key: '$value',
        },
        undone = j['undone'] == true,
        canUndo = j['can_undo'] == true;

  static String _state(Object? j) =>
      j is Map ? j['state'] as String? ?? 'open' : 'open';
  static VolumeHit? _match(Object? j) => j is Map && j['match'] is Map
      ? VolumeHit.fromJson((j['match'] as Map).cast<String, dynamic>())
      : null;

  static String _said(String state, VolumeHit? m) => switch (state) {
        'matched' => m == null || m.name.isEmpty ? 'a match' : m.label,
        'skipped' => 'No Match',
        'collection' => 'separate books',
        _ => 'not decided',
      };

  static const _fieldNames = {
    'publisher': 'Publisher',
    'writer': 'Writer',
    'penciller': 'Artist',
    'genres': 'Genres',
  };

  /// What it's about.
  String get title => isDetails
      ? 'Details of $series series'
      : name;

  /// What it was and what it became.
  String get line => isDetails
      ? [
          for (final MapEntry(:key, :value) in fields.entries)
            '${_fieldNames[key] ?? key}: ${value.isEmpty ? 'none' : value}',
        ].join(', ')
      : 'From ${_said(wasState, was)} to ${_said(nowState, now)}';
}

/// What the library doesn't say about its comics.
class MissingDetails {
  /// Series, by id and name.
  final List<({String id, String name})> publisher, year;

  /// Comics without a number, in a series that has more of them.
  final List<({String id, String file, String seriesId, String series})> number;

  bool get isEmpty => publisher.isEmpty && year.isEmpty && number.isEmpty;

  MissingDetails.fromJson(Map<String, dynamic> j)
      : publisher = _series(j['publisher']),
        year = _series(j['year']),
        number = [
          for (final n in j['number'] as List? ?? const [])
            (
              id: n['id'] as String,
              file: n['file'] as String? ?? '',
              seriesId: n['series_id'] as String? ?? '',
              series: n['series'] as String? ?? '',
            ),
        ];

  static List<({String id, String name})> _series(Object? list) => [
        for (final s in list as List? ?? const [])
          (id: s['id'] as String, name: s['name'] as String? ?? ''),
      ];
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

  /// The other series with this same match, by id: two folders of one series.
  final List<({String id, String name})> sameAs;

  /// The match's own name, to offer once; empty when there's nothing to offer.
  final String offeredName;

  /// A comic's exact issue can be picked by hand.
  final bool canPick;

  /// The comic someone chose the series' cover from; empty while LCS picks it,
  /// null from an older LCS, which can't be told.
  final String? coverComic;

  DetailSources.fromJson(Map<String, dynamic> j)
      : url = j['url'] as String? ?? '',
        sameAs = [
          for (final s in j['same_as'] as List? ?? const [])
            (id: s['id'] as String, name: s['name'] as String),
        ],
        offeredName = j['name'] as String? ?? '',
        canPick = j['can_pick'] == true,
        coverComic = j['cover_comic'] as String?,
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

/// One of the issues of a published series.
class VolumeIssue {
  final int id;
  final String number, title, coverDate;

  VolumeIssue.fromJson(Map<String, dynamic> j)
      : id = (j['id'] as num).toInt(),
        number = j['number'] as String? ?? '',
        title = j['title'] as String? ?? '',
        coverDate = j['cover_date'] as String? ?? '';

  /// "#4, Part 4".
  String get label => [if (number.isNotEmpty) '#$number', title]
      .where((s) => s.isNotEmpty)
      .join(', ');

  /// "2012-07", for the end of a row.
  String get month =>
      coverDate.length >= 7 ? coverDate.substring(0, 7) : coverDate;
}

/// What one comic can be: the issues of its series' match, or of another.
class IssueChoices {
  /// The issue it is now; 0 for none.
  final int issueId;

  /// What someone picked, with 0 for "none of them"; null when no one did.
  final ({int volume, int issue})? picked;
  final VolumeHit? volume;
  final List<VolumeIssue> issues;

  /// The issue whose address was asked for; else 0.
  final int suggest;

  IssueChoices.fromJson(Map<String, dynamic> j)
      : issueId = (j['issue_id'] as num?)?.toInt() ?? 0,
        picked = switch (j['picked']) {
          final Map<String, dynamic> p => (
              volume: (p['volume_id'] as num?)?.toInt() ?? 0,
              issue: (p['issue_id'] as num?)?.toInt() ?? 0
            ),
          _ => null,
        },
        volume = j['volume'] == null
            ? null
            : VolumeHit.fromJson(j['volume'] as Map<String, dynamic>),
        issues = [
          for (final i in j['issues'] as List? ?? const [])
            VolumeIssue.fromJson(i as Map<String, dynamic>),
        ],
        suggest = (j['suggest'] as num?)?.toInt() ?? 0;
}
