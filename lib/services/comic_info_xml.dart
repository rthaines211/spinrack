import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'zip_read.dart';

/// The most a ComicInfo.xml may be. Real ones are a few kilobytes.
const maxComicInfoBytes = 1024 * 1024;

/// Whether the file called [entryName] in an archive is its ComicInfo.xml.
bool isComicInfo(String entryName) =>
    p.posix.basename(entryName.replaceAll('\\', '/')).toLowerCase() ==
    'comicinfo.xml';

const _roles = {
  'Writer': 'writer',
  'Penciller': 'penciller',
  'Inker': 'inker',
  'Colorist': 'colorist',
  'Letterer': 'letterer',
  'CoverArtist': 'cover',
  'Editor': 'editor',
  'Translator': 'translator',
};

/// What the ComicInfo.xml inside the CBZ at [path] says, in the `/sync` issue
/// shape plus `series`, `publisher`, `genres`, `creators` and `start_year`.
/// Empty when
/// there is none or it can't be read: an import never fails over it.
/// Synchronous: run it in an isolate.
Map<String, dynamic> readComicInfo(String path) {
  InputFileStream? input;
  try {
    input = InputFileStream(path);
    final entry = openZip(input)
        .files
        .where((f) =>
            f.isFile &&
            f.size <= maxComicInfoBytes &&
            isComicInfo(f.name))
        .firstOrNull;
    return entry == null
        ? const {}
        : parseComicInfo(utf8.decode(readEntry(entry, most: maxComicInfoBytes),
            allowMalformed: true));
  } catch (_) {
    return const {};
  } finally {
    input?.closeSync();
  }
}

/// See [readComicInfo].
Map<String, dynamic> parseComicInfo(String xml) {
  final XmlElement root;
  try {
    root = XmlDocument.parse(xml.replaceFirst('\u{FEFF}', '')).rootElement;
  } catch (_) {
    return const {};
  }
  String? text(String name) {
    final t = root.getElement(name)?.innerText.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  List<String> list(String name) => [
        for (final part in (text(name) ?? '').split(','))
          if (part.trim().isNotEmpty) part.trim(),
      ];

  int? year(String name) {
    final y = int.tryParse(text(name) ?? '');
    return y != null && y > 1800 && y < 2200 ? y : null;
  }

  final published = year('Year');
  final month = int.tryParse(text('Month') ?? '') ?? 0;
  final genres = list('Genre'), characters = list('Characters');
  final creators = [
    for (final MapEntry(:key, :value) in _roles.entries)
      for (final name in list(key)) {'name': name, 'role': value},
  ];
  return {
    'series': ?text('Series'),
    'number': ?text('Number'),
    'title': ?text('Title'),
    'summary': ?text('Summary'),
    'format': ?text('Format'),
    'writer': ?text('Writer'),
    'penciller': ?text('Penciller'),
    'publisher': ?text('Publisher'),
    if (published != null)
      'cover_date': month >= 1 && month <= 12
          ? '$published-${'$month'.padLeft(2, '0')}'
          : '$published',
    // Taggers write the year a series began as its volume.
    'start_year': ?year('Volume'),
    if (genres.isNotEmpty) 'genres': genres,
    if (characters.isNotEmpty) 'characters': characters,
    if (creators.isNotEmpty) 'creators': creators,
  };
}
