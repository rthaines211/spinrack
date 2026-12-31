import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'download_manager.dart' show readsRightToLeft;
import 'local_pages.dart';

/// Mac: a comic file opened from Finder that isn't in the library. The helper
/// writes its pages where a download's would be, and they go when the reader
/// closes. What is read of it is private: only the page is kept.
const _prefix = 'opened-';

/// The same for the same file, so that it opens again at the page it was left.
String openedComicId(String path) =>
    '$_prefix${sha256.convert(utf8.encode(path)).toString().substring(0, 32)}';

/// The ones being opened or read now, which the sweep at launch leaves alone:
/// LCS can be started by opening a comic.
final openedNow = <String>{};

bool isOpenedComic(String comicId) => comicId.startsWith(_prefix);

/// Puts the file's details beside its pages, which makes it complete. [said] is
/// the last line of the helper's `-unpack`.
void keepOpenedComic(String comicDir, Map<String, dynamic> said) {
  forgetLocalPages(p.join(comicDir, 'pages'));
  File(p.join(comicDir, 'metadata.json')).writeAsStringSync(jsonEncode({
    // Never listed as a download, and swept at the next launch.
    'temporary': true,
    'pages': said['pages'],
    if (said['right_to_left'] == true) 'reading_direction': 'rtl',
    for (final key in const ['title', 'series', 'number'])
      if (said[key] case final String value) key: value,
  }));
}

void discardOpenedComic(String comicDir) {
  forgetLocalPages(p.join(comicDir, 'pages'));
  try {
    Directory(comicDir).deleteSync(recursive: true);
  } on FileSystemException {
    // The sweep at the next launch takes it.
  }
}

typedef OpenedComic = ({
  int pages,
  bool rightToLeft,
  String? title,
  String? series,
  String? number
});

/// What [keepOpenedComic] wrote. Its count, not the files': a damaged page has
/// none, and the ones after it keep their numbers.
OpenedComic? openedComicIn(String comicDir) {
  try {
    final m = jsonDecode(
            File(p.join(comicDir, 'metadata.json')).readAsStringSync())
        as Map<String, dynamic>;
    return (
      pages: m['pages'] as int? ?? 0,
      rightToLeft: readsRightToLeft(comicDir),
      title: m['title'] as String?,
      series: m['series'] as String?,
      number: m['number'] as String?,
    );
  } catch (_) {
    return null;
  }
}
