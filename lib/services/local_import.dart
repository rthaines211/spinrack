import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path/path.dart' as p;

import 'archive_unpack.dart';
import 'comic_info_xml.dart';
import 'download_manager.dart' show isDownloadComplete;
import 'epub.dart';
import 'pdf_pages.dart';
import 'rar_unpack.dart';
import 'zip_read.dart';

enum LocalImportError {
  notAZip,
  noImages,
  alreadyImported,
  tooLarge,
  encrypted,
  unsupported,
  damagedPdf,

  /// An ePUB with its store's copy lock on.
  locked,

  /// An ePUB of text, not of pictures.
  textBook,
  damagedEpub,
}

/// ponytail: one fixed ceiling on what a zip may unpack to (a zip bomb
/// would fill the disk); compare with free space if 4 GB is ever too low.
const maxUnpackedBytes = 4 * 1024 * 1024 * 1024;

class LocalImportException implements Exception {
  final LocalImportError error;

  /// The file's name, for the message the person sees.
  final String fileName;
  const LocalImportException(this.error, this.fileName);

  @override
  String toString() => 'LocalImportException(${error.name}, $fileName)';
}

typedef ImportedComic = ({
  String comicId,
  String seriesId,
  String seriesName,
  String comicName,
  String? number,
  int pageCount,

  /// The book says its pages turn right to left (an ePUB can).
  bool rightToLeft,
});

/// A comic's pages written as pictures; [epub] is what an ePUB says about
/// itself, null for every other kind of file. [info] is the ComicInfo.xml of a
/// RAR, 7z or TAR, read as they unpack; a CBZ's is read apart ([readComicInfo]).
typedef UnpackedComic = ({
  int pageCount,
  int size,
  String firstPage,
  EpubDetails? epub,
  Map<String, dynamic> info,
});

/// Series name and issue number from a comic's file name: bracketed groups
/// and underscores go, and a trailing number (`#3`, `003`, `v2`, `Vol. 2`)
/// is the issue. "Saga (2012) 003 (digital).cbz" → Saga, 3.
///
/// Don't change what this answers: a cloud's and an OPDS catalog's series ids
/// come from it on every sync, and locks, reading direction and queues are kept
/// by series id. A locked series would come back unlocked under a new one.
/// Imports, which keep their series in `metadata.json`, use [parseImportName].
({String series, String? number}) parseComicFileName(String fileName) {
  final name = p
      .basenameWithoutExtension(fileName)
      .replaceAll('_', ' ')
      .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final m = RegExp(
          r'^(.*?\S)\s*(?:#|\s(?:v|vol\.?|volume)\s*|\s)(\d{1,4}(?:\.\d+)?)$',
          caseSensitive: false)
      .firstMatch(name);
  if (m == null) {
    return (
      series: name.isEmpty ? p.basenameWithoutExtension(fileName) : name,
      number: null
    );
  }
  final series = m[1]!.replaceAll(RegExp(r'[\s\-,]+$'), '');
  if (series.isEmpty) return (series: name, number: null);
  return (series: series, number: m[2]!.replaceFirst(RegExp(r'^0+(?=\d)'), ''));
}

/// [parseComicFileName] for a comic being imported, which knows more kinds of
/// names. A story's title after the number goes too, when the number can't be
/// part of the name (`003`, `#3`, `v3`, but not `66`), and so does "of 6".
({String series, String? number}) parseImportName(String fileName) {
  final name = p
      .basenameWithoutExtension(fileName)
      // Marks for right-to-left text, which don't show.
      .replaceAll(RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '')
      .replaceAll('_', ' ')
      .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]|\{[^}]*\}'), ' ')
      .replaceAll(RegExp(r'(?<=\d) of \d+(?=\s|$)', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  // Digit for digit, so a match in one is at the same place in the other.
  final plain = name.replaceAllMapped(_otherDigits, (m) => _plainDigit(m[0]!));
  final m = RegExp(
              r'^(.*?\S)\s*(?:#|\s(?:v|vol\.?|volume)\s*|\s)(\d{1,4}(?:\.\d+)?)$',
              caseSensitive: false)
          .firstMatch(plain) ??
      RegExp(
              r'^(.*?\S)\s*(?:#|\s(?:v|vol\.?|volume)\s*|\s(?=0\d))'
              r'(\d{1,4}(?:\.\d+)?)\s+[-–—]\s+\S',
              caseSensitive: false)
          .firstMatch(plain) ??
      // "Saga-003", "Saga.003", "Saga T03", "Saga c003".
      RegExp(r'^(.*?[^\s\d])(?:[-.]|\s[tc])(0\d{1,3})$', caseSensitive: false)
          .firstMatch(plain) ??
      RegExp(r'^(.*?\S)\s*第\s*(\d{1,4})\s*[巻卷話话集]$').firstMatch(plain);
  if (m == null) {
    return (
      series: name.isEmpty ? p.basenameWithoutExtension(fileName) : name,
      number: null
    );
  }
  final series = name
      .substring(0, m[1]!.length)
      .replaceAll(RegExp(r'[\s\-–—,]+$'), '');
  if (series.isEmpty) return (series: name, number: null);
  return (series: series, number: m[2]!.replaceFirst(RegExp(r'^0+(?=\d)'), ''));
}

/// Arabic, Persian, Hindi and full-width digits.
final _otherDigits = RegExp('[\u0660-\u0669\u06f0-\u06f9\u0966-\u096f\uff10-\uff19]');

String _plainDigit(String c) {
  final at = c.codeUnitAt(0);
  for (final zero in const [0xff10, 0x0966, 0x06f0, 0x0660]) {
    if (at >= zero) return '${at - zero}';
  }
  return c;
}

/// Text order with runs of digits compared as numbers ("page2" < "page10"),
/// ignoring case.
int compareNatural(String a, String b) {
  final chunk = RegExp(r'\d+|\D+');
  final x = chunk.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final y = chunk.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final nx = BigInt.tryParse(x[i]), ny = BigInt.tryParse(y[i]);
    final c = nx != null && ny != null ? nx.compareTo(ny) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

/// A stable id from a name. ponytail: 64-bit FNV-1a, so two names can
/// collide in theory; use a real digest if that ever shows.
String localId(String prefix, String name) {
  var h = 0xcbf29ce484222325;
  for (final b in utf8.encode(name.toLowerCase())) {
    h = (h ^ b) * 0x100000001b3;
  }
  String hex(int v) => v.toRadixString(16).padLeft(8, '0');
  return '$prefix${hex(h >>> 32)}${hex(h & 0xffffffff)}';
}

/// The file name (no extension) of 0-based page [index], as
/// DownloadManager writes it.
String pageFileName(int index) => (index + 1).toString().padLeft(3, '0');

const _imageExts = {'.jpg', '.jpeg', '.png', '.webp', '.gif'};

/// Whether a zip entry is a comic page. The name is untrusted: an absolute
/// path or a `..` segment is refused, as are `__MACOSX`, dotfiles and
/// anything that isn't an image. (Pages are written as `<n>.<ext>`, never
/// under the entry's own name.)
bool isPageEntry(String entryName) {
  final name = entryName.replaceAll('\\', '/');
  if (name.startsWith('/')) return false;
  final parts = name.split('/');
  if (parts.any((s) => s == '..' || s == '__MACOSX' || s.startsWith('.'))) {
    return false;
  }
  return _imageExts.contains(p.extension(parts.last).toLowerCase());
}

/// The id the comic in [fileName] gets.
/// ponytail: it is the file name, so a different file with the same name
/// counts as already imported.
String importedComicId(String fileName) =>
    localId('c', p.basenameWithoutExtension(fileName));

/// The bundled sample comic's file name, which its series, number and id come
/// from: Pepper&Carrot, #1.
const sampleComicFile = 'Pepper&Carrot 001.cbz';
final sampleComicId = importedComicId(sampleComicFile);

/// Whether a comic called [fileName] is in the local source already, so it
/// needn't be fetched to find that out.
bool isImported(String docsDir, String sourceId, String fileName) =>
    isDownloadComplete(
        p.join(docsDir, 'downloads', sourceId, importedComicId(fileName)));

/// Brings the CBZ, CBR, CB7, CBT, PDF or comic ePUB at [cbzPath] (its first bytes decide which, not
/// its extension) into the downloads layout
/// (`<docsDir>/downloads/<sourceId>/<comicId>/pages/<n>.<ext>`, then
/// `metadata.json` last), so the reader opens it like any downloaded comic.
/// The first page becomes the series cover if the series has none. Archives
/// unpack in an isolate; a PDF's pages are drawn by [pdf], on the platform's
/// own thread, with [onPage] told after each one. Throws
/// [LocalImportException]. Free: never goes through
/// DownloadManager.enqueue or the Pro gate. [extra] (JSON values) goes into
/// `metadata.json` beside the import's own keys, which win on a clash: the
/// free shelf keeps a book's publisher and scan credits there. What the comic's
/// own ComicInfo.xml says goes in as `info` (see [readComicInfo]; not a CBR's), or else what
/// an ePUB says; an ePUB that names its series is filed under it.
Future<ImportedComic> importCbz({
  required String cbzPath,
  required String docsDir,
  required String sourceId,
  Map<String, dynamic>? extra,
  PdfPages pdf = const PdfPages(),
  void Function(int done, int total)? onPage,
}) async =>
    // The same pick twice in one batch: the first import deleted the copy,
    // and [_importFile] must still get to say "already imported".
    File(cbzPath).existsSync() && isPdf(_head(cbzPath, 1024))
        ? _importFile(cbzPath, docsDir, sourceId, extra,
            (pagesDir) => drawPdf(cbzPath, pagesDir, pdf, onPage: onPage))
        : _importArchive(cbzPath, docsDir, sourceId, extra);

/// On its own, so the closure sent to the isolate doesn't share a scope with
/// [importCbz]'s `onPage`, which can't be sent.
Future<ImportedComic> _importArchive(String cbzPath, String docsDir,
        String sourceId, Map<String, dynamic>? extra) =>
    Isolate.run(
        () => importCbzFile(cbzPath, docsDir, sourceId, extra: extra));

/// [importCbz] for an archive, in the calling isolate.
Future<ImportedComic> importCbzFile(
        String cbzPath, String docsDir, String sourceId,
        {int maxBytes = maxUnpackedBytes, Map<String, dynamic>? extra}) =>
    _importFile(cbzPath, docsDir, sourceId, {
      ...?extra,
      if (_isZip(_head(cbzPath)))
        if (readComicInfo(cbzPath) case final info when info.isNotEmpty)
          'info': info,
    }, (pagesDir) => unpackArchive(cbzPath, pagesDir, maxBytes: maxBytes));

/// Unpacks the pages of the CBZ, ePUB, CBR, CB7 or CBT at [path] into
/// [pagesDir], going by its first bytes and not its name. Shared by [importCbz]
/// and whole-file downloads. Run it off the UI isolate.
Future<UnpackedComic> unpackArchive(String path, String pagesDir,
    {int maxBytes = maxUnpackedBytes, String? fileName}) async {
  final head = _head(path, 512);
  if (isRar(head)) {
    return unpackRar(path, pagesDir, maxBytes: maxBytes, fileName: fileName);
  }
  if (!_isZip(head) && (isSevenZip(head) || isTar(head))) {
    return unpackSevenZipOrTar(path, pagesDir,
        maxBytes: maxBytes, fileName: fileName);
  }
  return unpackCbzSync(path, pagesDir, maxBytes: maxBytes, fileName: fileName);
}

bool _isZip(List<int> head) =>
    head.length > 1 && head[0] == 0x50 && head[1] == 0x4b;

/// The import around [toPages], which writes the page pictures into the
/// directory it is given.
Future<ImportedComic> _importFile(
    String cbzPath,
    String docsDir,
    String sourceId,
    Map<String, dynamic>? extra,
    Future<UnpackedComic> Function(String pagesDir) toPages) async {
  final fileName = p.basename(cbzPath);
  Never fail(LocalImportError e) => throw LocalImportException(e, fileName);

  final comicName = p.basenameWithoutExtension(fileName);
  final comicId = importedComicId(fileName);
  final comicDir = p.join(docsDir, 'downloads', sourceId, comicId);
  if (isDownloadComplete(comicDir)) fail(LocalImportError.alreadyImported);

  final dir = Directory(comicDir);
  // A leftover from an import that was killed partway.
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  try {
    final unpacked = await toPages(p.join(comicDir, 'pages'));
    final size = unpacked.size;
    final epub = unpacked.epub;
    final parsed = _filedUnder(fileName, epub);
    final seriesId = localId('s', parsed.series);

    // ponytail: the first issue imported gives the series its cover, not
    // the lowest-numbered one.
    final cover = File(p.join(docsDir, 'covers', sourceId, '$seriesId.jpg'));
    if (!cover.existsSync()) {
      cover.parent.createSync(recursive: true);
      File(unpacked.firstPage).copySync(cover.path);
    }

    // metadata.json marks the comic complete, so it goes last, atomically.
    final tmp = File(p.join(comicDir, 'metadata.json.tmp'));
    tmp.writeAsStringSync(
        jsonEncode({
          if (epub != null && epub.info.isNotEmpty) 'info': epub.info,
          if (unpacked.info.isNotEmpty) 'info': unpacked.info,
          ...?extra,
          if (epub?.rightToLeft ?? false) 'reading_direction': 'rtl',
          'comic_id': comicId,
          'source_id': sourceId,
          'series_id': seriesId,
          'series_name': parsed.series,
          'comic_name': comicName,
          'number': parsed.number,
          'page_count': unpacked.pageCount,
          'downloaded_at': DateTime.now().toUtc().toIso8601String(),
          'size_bytes': size,
        }),
        flush: true);
    tmp.renameSync(p.join(comicDir, 'metadata.json'));
    return (
      comicId: comicId,
      seriesId: seriesId,
      seriesName: parsed.series,
      comicName: comicName,
      number: parsed.number,
      pageCount: unpacked.pageCount,
      rightToLeft: epub?.rightToLeft ?? false,
    );
  } catch (_) {
    // Any failure (a bad zip, a full disk): leave no partial comic behind.
    try {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    } catch (_) {}
    rethrow;
  }
}

/// The series and number of the comic in [fileName]. Shops name ePUBs after a
/// web address or an ISBN, so what the book itself says comes first.
({String series, String? number}) _filedUnder(
    String fileName, EpubDetails? epub) {
  final named = parseImportName(fileName);
  final series = epub?.series;
  if (series != null) {
    return (series: series, number: epub!.number ?? named.number);
  }
  final title = epub?.title;
  // "9781974700523.epub" says nothing; its title does.
  if (title == null || named.series.contains(RegExp(r'\p{L}', unicode: true))) {
    return named;
  }
  return parseImportName('$title.epub');
}

/// A file's first bytes, as many as there are up to [n].
List<int> _head(String path, [int n = 8]) {
  final f = File(path).openSync();
  try {
    return f.readSync(n);
  } finally {
    f.closeSync();
  }
}

/// Whether a file whose first bytes are [head] is a PDF. The mark may come
/// after some junk, as PDF readers allow, but an archive that starts with a PDF
/// is still an archive.
bool isPdf(List<int> head) {
  final start = latin1.decode(head);
  return !start.startsWith('PK') &&
      !isRar(head) &&
      !isSevenZip(head) &&
      !isTar(head) &&
      start.contains('%PDF-');
}

/// Draws every page of the PDF at [pdfPath] into [pagesDir] as `<n>.jpg` (the
/// names a download has), one at a time. Throws [LocalImportException] for a
/// file that is locked, damaged, empty, or would draw past [maxBytes]; on any
/// failure [pagesDir] is left for the caller to delete.
Future<UnpackedComic> drawPdf(
    String pdfPath, String pagesDir, PdfPages pdf,
    {int maxBytes = maxUnpackedBytes,
    void Function(int done, int total)? onPage}) async {
  Never fail(LocalImportError e) =>
      throw LocalImportException(e, p.basename(pdfPath));
  String page(int i) => p.join(pagesDir, '${pageFileName(i)}.jpg');
  try {
    final count = await pdf.pageCount(pdfPath);
    if (count == 0) fail(LocalImportError.noImages);
    await Directory(pagesDir).create(recursive: true);
    var size = 0;
    for (var i = 0; i < count; i++) {
      await pdf.render(pdfPath, i, page(i));
      size += await File(page(i)).length();
      if (size > maxBytes) fail(LocalImportError.tooLarge);
      onPage?.call(i + 1, count);
    }
    return (pageCount: count, size: size, firstPage: page(0), epub: null, info: const <String, dynamic>{});
  } on PlatformException catch (e) {
    final error = pdfImportError(e);
    if (error == null) rethrow;
    fail(error);
  }
}

/// Unpacks the page images of the CBZ at [cbzPath] into [pagesDir] as
/// `<n>.<ext>` (the names a download has), in natural name order, or in the
/// book's own order when the zip is an ePUB. Throws [LocalImportException]
/// (named [fileName]) for a file that isn't a zip, has no images, or would
/// unpack past [maxBytes]; on any failure [pagesDir] is left for the caller
/// to delete. Synchronous: run it in an isolate.
UnpackedComic unpackCbzSync(
    String cbzPath, String pagesDir,
    {int maxBytes = maxUnpackedBytes, String? fileName}) {
  final name = fileName ?? p.basename(cbzPath);
  Never fail(LocalImportError e) => throw LocalImportException(e, name);

  final head = File(cbzPath).openSync();
  final List<int> magic;
  try {
    magic = head.readSync(2);
  } finally {
    head.closeSync();
  }
  if (magic.length < 2 || magic[0] != 0x50 || magic[1] != 0x4b) {
    fail(LocalImportError.notAZip);
  }

  final input = InputFileStream(cbzPath);
  try {
    final Archive archive;
    try {
      archive = openZip(input);
    } catch (_) {
      fail(LocalImportError.notAZip);
    }
    final ({List<EpubPage> pages, EpubDetails details})? book;
    try {
      book = readEpub(archive);
    } on EpubException catch (e) {
      fail(switch (e.problem) {
        EpubProblem.locked => LocalImportError.locked,
        EpubProblem.textBook => LocalImportError.textBook,
        EpubProblem.noPictures => LocalImportError.noImages,
        EpubProblem.damaged => LocalImportError.damagedEpub,
      });
    }
    final pages = book?.pages ??
        ([
          for (final f in archive.files)
            if (f.isFile && !f.isSymbolicLink && isPageEntry(f.name))
              (entry: f, extension: p.extension(f.name).toLowerCase()),
        ]..sort((a, b) => compareNatural(a.entry.name, b.entry.name)));
    if (pages.isEmpty) fail(LocalImportError.noImages);
    // The declared sizes, checked before anything is written.
    if (pages.any((f) => f.entry.size > maxPageBytes) ||
        pages.fold<int>(0, (n, f) => n + f.entry.size) > maxBytes) {
      fail(LocalImportError.tooLarge);
    }

    Directory(pagesDir).createSync(recursive: true);
    var size = 0;
    String? first;
    for (var i = 0; i < pages.length; i++) {
      // Same names as a download (`001`, `002`…): the readers match on them.
      final dest = p.join(pagesDir, '${pageFileName(i)}${pages[i].extension}');
      first ??= dest;
      final out = File(dest).openSync(mode: FileMode.writeOnly);
      try {
        // Counted as they come: a zip can lie about its sizes.
        unpackEntry(pages[i].entry, (some) {
          out.writeFromSync(some);
          size += some.length;
        }, most: min(maxPageBytes, maxBytes - size));
      } on ZipEntryTooLarge {
        fail(LocalImportError.tooLarge);
      } on FileSystemException {
        rethrow; // disk full: not the zip's fault
      } catch (_) {
        fail(book == null
            ? LocalImportError.notAZip
            : LocalImportError.damagedEpub);
      } finally {
        out.closeSync();
      }
    }
    return (
      pageCount: pages.length,
      size: size,
      firstPage: first!,
      epub: book?.details,
      info: const <String, dynamic>{},
    );
  } finally {
    input.closeSync();
  }
}
