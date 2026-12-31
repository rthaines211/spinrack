import 'bookmark.dart';
import 'series.dart';

/// A comic shown outside its series, with the series it is in: that decides
/// whether it is locked. [issue] carries the series' id and name.
class ListedComic {
  final SeriesIssue issue;
  final Series series;
  const ListedComic({required this.issue, required this.series});

  /// "Bone #4", or the comic's own name when it has no number.
  String get title => issue.isNumbered
      ? issue.nameIn(series.name)
      : series.issueCount == 1
          ? series.name
          : issue.displayName;
}

/// A bookmark and the comic it is in.
class MarkedPage {
  final Bookmark bookmark;
  final ListedComic comic;
  const MarkedPage({required this.bookmark, required this.comic});
}

/// Single comics in the order someone wants to read them, whatever series
/// they are in. A queue lines up whole series.
class ReadingList {
  final String id;
  final String name;
  final List<ListedComic> comics;
  const ReadingList(
      {required this.id, required this.name, this.comics = const []});

  /// The one to open: half read, else the first that isn't read. Null when
  /// all of it is read.
  ListedComic? get next =>
      comics.where((c) => c.issue.status == 'in_progress').firstOrNull ??
      comics.where((c) => c.issue.status != 'completed').firstOrNull;

  int get read =>
      comics.where((c) => c.issue.status == 'completed').length;

  ReadingList withComics(List<ListedComic> comics) =>
      ReadingList(id: id, name: name, comics: comics);
}
