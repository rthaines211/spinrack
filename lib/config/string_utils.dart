import 'dart:convert';

String stripComicExtension(String name) {
  return name.replaceAll(
      RegExp(r'\.(cbz|cbr|cb7|cbt|zip|rar|pdf|epub)$', caseSensitive: false), '');
}

/// A text without its line breaks, for where only its first lines fit.
String onOneLine(String text) => text.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim();

/// 1700 → "1,700".
String thousands(int n) => n.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// A folder's path, shortened in the middle until it [fits]: the end tells
/// folders apart, and the start says which disk.
String shortPath(String path, bool Function(String) fits) {
  if (fits(path)) return path;
  final parts = path.split('/').where((p) => p.isNotEmpty).toList();
  for (var kept = parts.length - 1; kept > 1; kept--) {
    final short =
        '/${parts.first}/…/${parts.sublist(parts.length - kept + 1).join('/')}';
    if (fits(short)) return short;
  }
  return parts.length < 2 ? path : '…/${parts.last}';
}

/// "640 MB" or "2.1 GB".
String formatBytes(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb >= 1024
      ? '${(mb / 1024).toStringAsFixed(1)} GB'
      : '${mb.toStringAsFixed(0)} MB';
}

/// Decode a base64url-encoded comic ID back to its file path. Ids that
/// don't decode to a comic file (Komga's opaque ids) come back unchanged.
String comicIdToPath(String comicId) {
  final padded = comicId.padRight((comicId.length + 3) ~/ 4 * 4, '=');
  try {
    final path = utf8.decode(base64Url.decode(padded));
    return _comicFile.hasMatch(path) ? path : comicId;
  } catch (_) {
    return comicId;
  }
}

final _comicFile = RegExp(r'\.(cbz|cbr|cb7|cbt|zip|rar|pdf|epub)$', caseSensitive: false);

final _notSlug = RegExp('[^a-z0-9]+');
final _letter = RegExp(r'\p{L}', unicode: true);
final _latinLetter = RegExp(r'\p{Script=Latin}', unicode: true);

/// A series folder's id on LCS, or null when only the server can tell: a name
/// with letters its slug loses ("ナルト (2002)") also has a hash in its id, or
/// an older id without one (`SlugifyName` in gutter-server's store/slug.go).
String? serverSeriesSlug(String folder) {
  final slug = folder
      .trim()
      .toLowerCase()
      .replaceAll(_notSlug, '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (slug.isEmpty) return null;
  final latin = slug.contains(RegExp('[a-z]'));
  for (final m in _letter.allMatches(folder)) {
    final letter = m[0]!;
    if (letter.runes.first > 0x7f && !(latin && _latinLetter.hasMatch(letter))) {
      return null;
    }
  }
  return slug;
}

/// What a saved page is called: the comic, the page, and the ending its first
/// [bytes] ask for.
String pageFileName(String title, int page, List<int> bytes) {
  bool at(int i, String s) =>
      bytes.length >= i + s.length &&
      String.fromCharCodes(bytes, i, i + s.length) == s;
  final ending = at(1, 'PNG')
      ? 'png'
      : at(0, 'GIF')
          ? 'gif'
          : at(8, 'WEBP')
              ? 'webp'
              : at(4, 'ftypavi')
                  ? 'avif'
                  : 'jpg';
  // A slash is no part of a name, and Finder shows a colon as one.
  final name = stripComicExtension(title).replaceAll(RegExp(r'[/:]'), '-').trim();
  return '${name.isEmpty ? 'Comic' : name} page ${page + 1}.$ending';
}
