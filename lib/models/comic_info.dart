import '../config/platform.dart';

class ComicInfoChapter {
  final int page;
  final String title;
  const ComicInfoChapter({required this.page, required this.title});

  factory ComicInfoChapter.fromJson(Map<String, dynamic> json) =>
      ComicInfoChapter(
        page: json['page'] as int? ?? 0,
        title: json['title'] as String? ?? '',
      );
}

class ComicInfo {
  final String title;
  final String? series;
  final String? number;
  final String? writer;
  final String? penciller;
  final String? summary;
  final String? publisher;
  final int pageCount;
  final List<ComicInfoChapter> chapters;

  /// The book itself says its pages turn right to left (an ePUB can).
  final bool rightToLeft;

  /// Why LCS found no pages in it ([problemIn]).
  final String? problem;

  const ComicInfo({
    required this.title,
    this.series,
    this.number,
    this.writer,
    this.penciller,
    this.summary,
    this.publisher,
    required this.pageCount,
    this.chapters = const [],
    this.rightToLeft = false,
    this.problem,
  });

  factory ComicInfo.fromJson(Map<String, dynamic> json) {
    return ComicInfo(
      title: json['title'] as String? ?? '',
      series: json['series'] as String?,
      number: json['number'] as String?,
      writer: json['writer'] as String?,
      penciller: json['penciller'] as String?,
      summary: json['summary'] as String?,
      publisher: json['publisher'] as String?,
      pageCount: json['page_count'] as int? ?? 0,
      chapters: (json['chapters'] as List<dynamic>? ?? [])
          .map((e) => ComicInfoChapter.fromJson(e as Map<String, dynamic>))
          .toList(),
      rightToLeft: json['reading_direction'] == 'rtl',
      problem: problemIn(json),
    );
  }

  /// Why a comic won't open, from LCS's answer about it: a sentence for the
  /// reader. Only one with a `code` is that; an older server's `error` alone is
  /// for its log. A code this app doesn't know is fine.
  static String? problemIn(Object? json) {
    if (json
        case {'error': final String error, 'code': final String code}
        when error.trim().isNotEmpty && code.isNotEmpty) {
      // The server says "the computer that sends it", for a reader elsewhere.
      return (isMac ? _onThisMac[code] : null) ?? error.trim();
    }
    return null;
  }

  static const _onThisMac = {
    'drive_away':
        "The drive this comic is on isn't connected to this Mac. Connect it, then try again.",
    'no_access': "LCS isn't allowed to read this comic's file.",
    'disk_full': 'This Mac has no disk space left to open this comic.',
  };
}
