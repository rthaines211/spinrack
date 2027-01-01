import 'package:flutter/foundation.dart' show listEquals;

/// What the Series page and the Library list. A kind (publisher, writer,
/// penciller, genre) can name several: a series with any of them is in. Only
/// LCS on the Mac picks more than one; SpinRack asks for the first.
class LibraryFilter {
  /// The kinds with names, by their facet, in the order LCS shows them.
  static const nameKinds = ['publisher', 'writer', 'penciller', 'genre'];

  final String sort;
  final String order;
  final String status;
  final String query;
  final List<String> publishers;
  final List<String> genres;
  final List<String> writers;
  final List<String> pencillers;
  final int? yearMin;
  final int? yearMax;

  const LibraryFilter({
    this.sort = 'name',
    this.order = 'asc',
    this.status = 'all',
    this.query = '',
    this.publishers = const [],
    this.genres = const [],
    this.writers = const [],
    this.pencillers = const [],
    this.yearMin,
    this.yearMax,
  });

  String? get publisher => publishers.firstOrNull;
  String? get genre => genres.firstOrNull;
  String? get writer => writers.firstOrNull;
  String? get penciller => pencillers.firstOrNull;

  /// The names picked of [kind], one of [nameKinds].
  List<String> valuesOf(String kind) => switch (kind) {
        'publisher' => publishers,
        'genre' => genres,
        'writer' => writers,
        'penciller' => pencillers,
        _ => const [],
      };

  LibraryFilter withValues(String kind, List<String> values) => LibraryFilter(
        sort: sort,
        order: order,
        status: status,
        query: query,
        publishers: kind == 'publisher' ? values : publishers,
        genres: kind == 'genre' ? values : genres,
        writers: kind == 'writer' ? values : writers,
        pencillers: kind == 'penciller' ? values : pencillers,
        yearMin: yearMin,
        yearMax: yearMax,
      );

  LibraryFilter copyWith({
    String? sort,
    String? order,
    String? status,
    String? query,
    String? publisher,
    String? genre,
    String? writer,
    String? penciller,
    int? yearMin,
    int? yearMax,
    bool clearPublisher = false,
    bool clearGenre = false,
    bool clearWriter = false,
    bool clearPenciller = false,
    bool clearYearMin = false,
    bool clearYearMax = false,
  }) {
    return LibraryFilter(
      sort: sort ?? this.sort,
      order: order ?? this.order,
      status: status ?? this.status,
      query: query ?? this.query,
      publishers: clearPublisher ? const [] : (publisher == null ? publishers : [publisher]),
      genres: clearGenre ? const [] : (genre == null ? genres : [genre]),
      writers: clearWriter ? const [] : (writer == null ? writers : [writer]),
      pencillers: clearPenciller ? const [] : (penciller == null ? pencillers : [penciller]),
      yearMin: clearYearMin ? null : (yearMin ?? this.yearMin),
      yearMax: clearYearMax ? null : (yearMax ?? this.yearMax),
    );
  }

  bool get isDefault =>
      sort == 'name' &&
      order == 'asc' &&
      status == 'all' &&
      query.isEmpty &&
      publishers.isEmpty &&
      genres.isEmpty &&
      writers.isEmpty &&
      pencillers.isEmpty &&
      yearMin == null &&
      yearMax == null;

  /// A search or a filter hides some of the view it is used in. How the view
  /// is sorted hides nothing.
  bool get narrows => query.isNotEmpty || activeFilterCount > 0;

  int get activeFilterCount {
    int count = 0;
    if (publishers.isNotEmpty) count++;
    if (genres.isNotEmpty) count++;
    if (writers.isNotEmpty) count++;
    if (pencillers.isNotEmpty) count++;
    if (yearMin != null) count++;
    if (yearMax != null) count++;
    return count;
  }

  bool get hasYears => yearMin != null || yearMax != null;

  /// As many as LCS shows chips: each name is one, and so are the years,
  /// whether it's one year, some years or everything since one.
  int get chipCount =>
      [for (final kind in nameKinds) ...valuesOf(kind)].length +
      (hasYears ? 1 : 0);

  @override
  bool operator ==(Object other) =>
      other is LibraryFilter &&
      other.sort == sort &&
      other.order == order &&
      other.status == status &&
      other.query == query &&
      other.yearMin == yearMin &&
      other.yearMax == yearMax &&
      nameKinds.every((k) => listEquals(other.valuesOf(k), valuesOf(k)));

  @override
  int get hashCode => Object.hash(
      sort,
      order,
      status,
      query,
      yearMin,
      yearMax,
      Object.hashAll([for (final k in nameKinds) Object.hashAll(valuesOf(k))]));

  String get sortLabel {
    switch (sort) {
      case 'unread':
        return 'Unread';
      case 'recent':
        return 'Recently Added';
      case 'recently_read':
        return 'Recently Read';
      case 'publisher':
        return 'Publisher';
      case 'year':
        return 'Year';
      case 'issue_count':
        return 'Issue Count';
      case 'unread_count':
        return 'Unread Count';
      case 'progress':
        return 'Progress';
      case 'stars':
        return 'Stars';
      default:
        return 'Name';
    }
  }
}
