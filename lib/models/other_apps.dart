/// A place that another app has for a comic that is in LCS too.
class OtherPlace {
  OtherPlace.fromJson(Map<String, dynamic> j)
      : series = j['series'] as String? ?? '',
        number = j['number'] as String? ?? '',
        file = j['file'] as String? ?? '',
        read = j['read'] as bool? ?? false,
        page = j['page'] as int? ?? 0,
        pages = j['pages'] as int? ?? 0,
        wasPage = j['was_page'] as int?;

  final String series, number, file;
  final bool read;

  /// From 0.
  final int page, pages;

  /// Where LCS is now; null when it isn't begun there.
  final int? wasPage;

  String get title => number.isEmpty ? file : '$series #$number';

  /// "Read", "Page 5 of 24, now page 2".
  String get line => [
        read
            ? 'Read'
            : pages > 0
                ? 'Page ${page + 1} of $pages'
                : 'Page ${page + 1}',
        if (wasPage case final w?) 'now page ${w + 1}',
      ].join(', ');
}

/// A comic as another app names it.
String _theirs(Map<String, dynamic> j) {
  final file = (j['file'] as String? ?? '').split(RegExp(r'[/\\]')).last;
  if (file.isNotEmpty) return file;
  final number = j['number'] as String? ?? '';
  return '${j['series'] ?? ''}${number.isEmpty ? '' : ' #$number'}';
}

/// What another app's library would bring.
class PlacesFound {
  PlacesFound.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        app = j['app'] as String? ?? 'the other app',
        comics = j['comics'] as int? ?? 0,
        marked = j['marked'] as int? ?? 0,
        keptNewer = j['kept_newer'] as int? ?? 0,
        keptAhead = j['kept_ahead'] as int? ?? 0,
        hidden = j['hidden'] as int? ?? 0,
        bring = [
          for (final p in j['bring'] as List? ?? const [])
            OtherPlace.fromJson(p as Map<String, dynamic>),
        ],
        notFound = _names(j['not_found']),
        unclear = _names(j['unclear']);

  static List<String> _names(Object? list) => [
        for (final c in list as List? ?? const [])
          _theirs(c as Map<String, dynamic>),
      ];

  final String id, app;

  /// In the other app, and those read or begun there.
  final int comics, marked;
  final List<OtherPlace> bring;

  /// Places that stay as LCS has them.
  final int keptNewer, keptAhead;

  /// Also brought, but in hidden series: not named.
  final int hidden;
  final List<String> notFound, unclear;

  int get count => bring.length + hidden;
}

/// What was brought in before.
typedef PlacesBrought = ({int id, String app, DateTime at, int comics, bool undone});

class BroughtPlaces {
  BroughtPlaces.fromJson(Map<String, dynamic> j)
      : imports = [
          for (final i in j['imports'] as List? ?? const [])
            (
              id: i['id'] as int,
              app: i['app'] as String? ?? '',
              at: DateTime.fromMillisecondsSinceEpoch(i['at'] as int? ?? 0),
              comics: i['comics'] as int? ?? 0,
              undone: i['undone'] as bool? ?? false,
            ),
        ],
        folders = [
          for (final f in j['yacreader_folders'] as List? ?? const [])
            f as String,
        ];

  final List<PlacesBrought> imports;

  /// Comics folders that YACReader keeps a library in.
  final List<String> folders;
}

enum ListedState { have, missing, unclear }

/// A comic on a reading list, and whether it is in the library.
class ListedComic {
  ListedComic.fromJson(Map<String, dynamic> j)
      : title = '${j['series'] ?? ''}'
            '${(j['number'] as String? ?? '').isEmpty ? '' : ' #${j['number']}'}',
        year = j['year'] as int? ?? 0,
        state = switch (j['state']) {
          'have' => ListedState.have,
          'unclear' => ListedState.unclear,
          _ => ListedState.missing,
        },
        comicId = j['comic_id'] as String?,
        file = j['comic_file'] as String? ?? '';

  final String title, file;
  final int year;
  final ListedState state;
  final String? comicId;
}

/// A ComicRack reading list.
class ComicList {
  ComicList.fromJson(Map<String, dynamic> j)
      : name = j['name'] as String? ?? 'Reading List',
        have = j['have'] as int? ?? 0,
        books = [
          for (final b in j['books'] as List? ?? const [])
            ListedComic.fromJson(b as Map<String, dynamic>),
        ];

  final String name;
  final int have;
  final List<ListedComic> books;
}
