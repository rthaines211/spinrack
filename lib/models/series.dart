import '../services/reading_order.dart' as order;
import 'creator.dart';

/// Null for 0, how the server says it doesn't know the year.
int? _year(Object? json) => json == 0 ? null : json as int?;

class Series {
  final String id;
  final String name;
  final String folderPath;
  final int issueCount;
  final int readCount;

  /// Annuals read that [readCount] leaves out (Settings: annuals don't count).
  final int uncountedRead;

  /// An issue is partly read. Set by the mirror; the server doesn't send it.
  final bool started;
  final String coverUrl;
  final String? writer;
  final String? penciller;
  final String? publisher;
  final List<String> genres;
  final int? year;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? description;
  final int? startYear;
  final List<Creator> creators;
  final String? enrichmentStatus;

  const Series({
    required this.id,
    required this.name,
    required this.folderPath,
    required this.issueCount,
    required this.readCount,
    this.uncountedRead = 0,
    this.started = false,
    required this.coverUrl,
    this.writer,
    this.penciller,
    this.publisher,
    this.genres = const [],
    this.year,
    required this.createdAt,
    required this.updatedAt,
    this.description,
    this.startYear,
    this.creators = const [],
    this.enrichmentStatus,
  });

  factory Series.fromJson(Map<String, dynamic> json) {
    return Series(
      id: json['id'] as String,
      name: json['name'] as String,
      folderPath: json['folder_path'] as String? ?? '',
      issueCount: json['issue_count'] as int? ?? 0,
      readCount: json['read_count'] as int? ?? 0,
      uncountedRead: json['uncounted_read'] as int? ?? 0,
      started: json['started'] as bool? ?? false,
      coverUrl: json['cover_url'] as String? ?? '',
      writer: json['writer'] as String?,
      penciller: json['penciller'] as String?,
      publisher: json['publisher'] as String?,
      genres: (json['genres'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      year: _year(json['year']),
      // Payloads synced before created_at existed lack the field; fall back to
      // updatedAt so ordering is unchanged until each series re-syncs.
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.tryParse(json['updated_at'] as String? ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ?? DateTime.now(),
      description: json['description'] as String?,
      startYear: _year(json['start_year']),
      creators: (json['creators'] as List<dynamic>?)
              ?.map((e) => Creator.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      enrichmentStatus: json['enrichment_status'] as String?,
    );
  }

  /// How long a genuinely-added series is flagged "new" (badge + Just Added
  /// shelf). Pre-existing series carry an epoch `created_at` sentinel from the
  /// backend backfill, so they never fall inside this window.
  static const newWindow = Duration(days: 14);

  bool get isRecentlyAdded => DateTime.now().difference(createdAt) < newWindow;

  /// Whether this series gets a NEW badge, before [newBadgesUseful].
  bool get isNew => isUnread && isRecentlyAdded && !isCompleted;

  /// Whether NEW badges tell [shown] apart. In a library that was just set
  /// up nearly every series is new, and a badge on every cover marks
  /// nothing, so badges show only while new series are at most half.
  static bool newBadgesUseful(Iterable<Series> shown) {
    var total = 0;
    var fresh = 0;
    for (final s in shown) {
      total++;
      if (s.isNew) fresh++;
    }
    return fresh * 2 <= total;
  }

  int get unreadCount => issueCount - readCount;
  double get progress => issueCount > 0 ? readCount / issueCount : 0.0;
  bool get isCompleted => readCount >= issueCount && issueCount > 0;
  bool get isInProgress => !isUnread && !isCompleted;
  bool get isUnread => readCount == 0 && !started;
}

/// A series named beside another one: an annual series and the one it is
/// shown in.
typedef SeriesRef = ({String id, String name});

SeriesRef? _seriesRef(Object? json) => json is Map && json['id'] is String
    ? (id: json['id'] as String, name: json['name'] as String? ?? '')
    : null;

class SeriesDetail {
  final String id;
  final String name;
  final String folderPath;
  final int issueCount;
  final int readCount;
  final String coverUrl;
  final String? writer;
  final String? penciller;
  final String? publisher;
  final List<String> genres;
  final int? year;
  final List<SeriesIssue> issues;
  final String? description;
  final int? startYear;
  final List<Creator> creators;
  final String? enrichmentStatus;

  /// The annual series LCS shows in this one, each of which can be taken out.
  final List<SeriesRef> annualSeries;

  /// The series someone made part of this one, each of which can be taken out
  /// again. Their issues are in [issues], with a [SeriesIssue.joinedSeriesId].
  final List<SeriesRef> joined;

  /// This series is annuals shown by itself, and LCS can put it in another.
  final bool isAnnual;

  /// The series it likely belongs to, when LCS wasn't sure.
  final SeriesRef? annualSuggestion;

  /// Whether annuals count in [issueCount] and [readCount] (Settings).
  final bool countAnnuals;

  const SeriesDetail({
    required this.id,
    required this.name,
    required this.folderPath,
    required this.issueCount,
    required this.readCount,
    required this.coverUrl,
    this.writer,
    this.penciller,
    this.publisher,
    this.genres = const [],
    this.year,
    required this.issues,
    this.description,
    this.startYear,
    this.creators = const [],
    this.enrichmentStatus,
    this.annualSeries = const [],
    this.joined = const [],
    this.isAnnual = false,
    this.annualSuggestion,
    this.countAnnuals = true,
    this.ownCover = false,
  });

  /// Someone gave it a picture of their own as its cover. LCS only.
  final bool ownCover;

  factory SeriesDetail.fromJson(Map<String, dynamic> json,
      {bool countAnnuals = true}) {
    final issues = order.groupAnnuals([
      for (final e in json['issues'] as List<dynamic>? ?? const [])
        SeriesIssue.fromJson(e as Map<String, dynamic>),
    ]);
    final regular = countAnnuals || !issues.any((i) => i.annual)
        ? null
        : issues.where((i) => !i.annual);
    return SeriesDetail(
      id: json['id'] as String,
      name: json['name'] as String,
      folderPath: json['folder_path'] as String? ?? '',
      issueCount: regular?.length ?? json['issue_count'] as int? ?? 0,
      readCount: regular?.where((i) => i.status == 'completed').length ??
          json['read_count'] as int? ??
          0,
      coverUrl: json['cover_url'] as String? ?? '',
      writer: json['writer'] as String?,
      penciller: json['penciller'] as String?,
      publisher: json['publisher'] as String?,
      genres: (json['genres'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      year: _year(json['year']),
      issues: issues,
      description: json['description'] as String?,
      startYear: _year(json['start_year']),
      creators: (json['creators'] as List<dynamic>?)
              ?.map((e) => Creator.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      enrichmentStatus: json['enrichment_status'] as String?,
      ownCover: json['own_cover'] as bool? ?? false,
      annualSeries: [
        for (final a in json['annual_series'] as List<dynamic>? ?? const [])
          ?_seriesRef(a),
      ],
      joined: [
        for (final j in json['joined'] as List<dynamic>? ?? const [])
          ?_seriesRef(j),
      ],
      isAnnual: json['is_annual'] as bool? ?? false,
      annualSuggestion: _seriesRef(json['annual_suggestion']),
      countAnnuals: countAnnuals,
    );
  }

  /// [issues] lists the regular issues, then the annuals.
  List<SeriesIssue> get regular => [
        for (final i in issues)
          if (!i.annual) i,
      ];
  List<SeriesIssue> get annuals => [
        for (final i in issues)
          if (i.annual) i,
      ];

  /// The issues that count toward finishing the series.
  List<SeriesIssue> get counted => countAnnuals ? issues : regular;

  /// The issues as they are read one after another, for the reader's Next.
  List<SeriesIssue> get inReadingOrder => order.readingOrder(issues);

  SeriesIssue? get nextUnread => order.nextUnreadOf(issues);
}

class SeriesIssue {
  final String id;
  final String name;
  final String? number;
  final String coverUrl;
  final String status;
  final int? currentPage;
  final int? totalPages;
  final String? title;
  final String? summary;
  final String? coverDate;
  final String? format;
  final String? writer;
  final String? penciller;
  final List<String> characters;
  final List<String> teams;
  final String? writebackStatus;
  final String? writebackError;

  /// Owning series — only set by queries that span series (arc reading order).
  final String? seriesId;
  final String? seriesName;

  /// Shown in its series' Annuals group, called [annualName].
  final bool annual;
  final String? annualName;

  /// LCS says it's an annual, so LCS can also keep where it is read.
  final bool movable;

  /// The annual's own series on LCS, when it isn't in this series' folder.
  final String? annualSeriesId;

  /// The series its file is in, when someone joined that one to this.
  final String? joinedSeriesId;

  /// Where the user put this annual in the reading order: the id of the issue
  /// it follows, or [atEnd]. Null goes by when it came out.
  final String? readAfter;

  /// How many pages its file has, opened or not; null when the server doesn't
  /// say. [totalPages] is what the last device to read or mark it said.
  final int? filePages;

  /// The folder its file is in, when that isn't in its series' folder.
  final String? libraryFolder;

  /// When LCS first saw it; null for what its first scan found, which could
  /// have been there for years.
  final DateTime? addedAt;

  static const atEnd = 'end';

  const SeriesIssue({
    required this.id,
    required this.name,
    this.number,
    required this.coverUrl,
    required this.status,
    this.currentPage,
    this.totalPages,
    this.title,
    this.summary,
    this.coverDate,
    this.format,
    this.writer,
    this.penciller,
    this.characters = const [],
    this.teams = const [],
    this.writebackStatus,
    this.writebackError,
    this.seriesId,
    this.seriesName,
    this.annual = false,
    this.annualName,
    this.movable = false,
    this.annualSeriesId,
    this.joinedSeriesId,
    this.readAfter,
    this.filePages,
    this.libraryFolder,
    this.addedAt,
    this.ownCover = false,
  });

  /// Someone gave it a picture of their own as its cover. LCS only.
  final bool ownCover;

  SeriesIssue copyWith({String? coverUrl, bool? annual, String? annualName}) =>
      SeriesIssue(
        id: id,
        name: name,
        number: number,
        coverUrl: coverUrl ?? this.coverUrl,
        status: status,
        currentPage: currentPage,
        totalPages: totalPages,
        title: title,
        summary: summary,
        coverDate: coverDate,
        format: format,
        writer: writer,
        penciller: penciller,
        characters: characters,
        teams: teams,
        writebackStatus: writebackStatus,
        writebackError: writebackError,
        seriesId: seriesId,
        seriesName: seriesName,
        annual: annual ?? this.annual,
        annualName: annualName ?? this.annualName,
        movable: movable,
        annualSeriesId: annualSeriesId,
        joinedSeriesId: joinedSeriesId,
        readAfter: readAfter,
        filePages: filePages,
        libraryFolder: libraryFolder,
        addedAt: addedAt,
        ownCover: ownCover,
      );

  factory SeriesIssue.fromJson(Map<String, dynamic> json) {
    return SeriesIssue(
      id: json['id'] as String,
      name: json['name'] as String,
      // LCS keeps an annual's number apart, so SpinRack before 1.3, which
      // knows nothing of annuals, doesn't list a second "#1".
      number: json['annual_number'] as String? ?? json['number'] as String?,
      coverUrl: json['cover_url'] as String? ?? '',
      status: json['status'] as String? ?? 'unread',
      currentPage: json['current_page'] as int?,
      totalPages: json['total_pages'] as int?,
      title: json['title'] as String?,
      summary: json['summary'] as String?,
      coverDate: json['cover_date'] as String?,
      format: json['format'] as String?,
      writer: json['writer'] as String?,
      penciller: json['penciller'] as String?,
      characters: [
        for (final c in json['characters'] as List<dynamic>? ?? const [])
          if (c is String) c,
      ],
      teams: [
        for (final t in json['teams'] as List<dynamic>? ?? const [])
          if (t is String) t,
      ],
      writebackStatus: json['writeback_status'] as String?,
      writebackError: json['writeback_error'] as String?,
      seriesId: json['series_id'] as String?,
      seriesName: json['series_name'] as String?,
      annual: json['annual'] as bool? ?? false,
      movable: json['annual'] as bool? ?? false,
      annualSeriesId: json['annual_series_id'] as String?,
      joinedSeriesId: json['joined_series_id'] as String?,
      readAfter: json['read_after'] as String?,
      filePages: json['file_pages'] as int?,
      libraryFolder: json['library_folder'] as String?,
      addedAt: DateTime.tryParse(json['added_at'] as String? ?? '')?.toLocal(),
      ownCover: json['own_cover'] as bool? ?? false,
    );
  }

  String get displayName {
    if (annual) return annualName ?? order.annualNameOf(name, number);
    if (number != null && number!.isNotEmpty) {
      return '#$number';
    }
    // Un-numbered issues (one-shots, OGNs) fall back to the file name;
    // never show the archive extension.
    return name.replaceFirst(RegExp(r'\.(cbz|cbr|cb7|cbt|zip|rar|pdf|epub)$', caseSensitive: false), '');
  }

  /// [displayName] says which issue this is, not only its file's name.
  bool get isNumbered => annual || (number ?? '').trim().isNotEmpty;

  /// "Batman #4", "Batman Annual 2"; just [series] with no number to give.
  String nameIn(String series) => annual && !series.contains('Annual')
      ? '$series $displayName'
      : order.issueTitle(series, number);

  /// "#N · Title" when ComicVine issue enrichment provided a title;
  /// null otherwise (callers supply their own un-enriched fallback).
  String? get enrichedDisplayTitle =>
      (title != null && title!.isNotEmpty) ? '$displayName · $title' : null;
}
