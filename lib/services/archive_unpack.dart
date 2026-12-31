import 'dart:convert';
import 'dart:io';

import 'package:koni_archive/io.dart';
import 'package:path/path.dart' as p;

import 'comic_info_xml.dart';
import 'local_import.dart';
import 'rar_unpack.dart' show archiveProblem;

/// ponytail: koni_archive unpacks a whole block of a 7z into memory to read
/// one page of it, and a CB7 is usually a single block. So a CB7
/// has a lower ceiling than the 4 GB of [maxUnpackedBytes]; raise it if iPads
/// with more memory need it.
const maxSevenZipBlockBytes = 512 * 1024 * 1024;

const _sevenZipSignature = [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c]; // 7z¼¯'\x1c

/// Whether [head] (a file's first bytes) starts a 7z.
bool isSevenZip(List<int> head) {
  if (head.length < _sevenZipSignature.length) return false;
  for (var i = 0; i < _sevenZipSignature.length; i++) {
    if (head[i] != _sevenZipSignature[i]) return false;
  }
  return true;
}

/// Whether [head] (a file's first 512 bytes or more) starts a TAR. A TAR has
/// no signature that every version writes, but each header holds the sum of
/// its own bytes, counting the eight of the sum itself as spaces.
bool isTar(List<int> head) {
  if (head.length < 512) return false;
  const at = 148, end = at + 8;
  final written = int.tryParse(
      latin1
          .decode(head.sublist(at, end))
          .replaceAll(RegExp(r'[\x00 ]+'), ' ')
          .trim(),
      radix: 8);
  if (written == null) return false;
  var sum = 0;
  for (var i = 0; i < 512; i++) {
    sum += i >= at && i < end ? 0x20 : head[i];
  }
  return sum == written;
}

/// [unpackCbzSync] for a 7z or a TAR: the same pages, names, record and
/// exceptions, and its ComicInfo.xml in the record's `info`. Pages are
/// streamed to disk one at a time, counted against [maxBytes] as they arrive.
/// A 7z with a block over [maxBlockBytes] is refused before the block is
/// unpacked. On failure [pagesDir] is left for the caller to delete. Run it
/// off the UI isolate.
Future<UnpackedComic> unpackSevenZipOrTar(String path, String pagesDir,
    {int maxBytes = maxUnpackedBytes,
    int maxBlockBytes = maxSevenZipBlockBytes,
    String? fileName}) async {
  final name = fileName ?? p.basename(path);
  Never fail(LocalImportError e) => throw LocalImportException(e, name);

  final source = await FileByteSource.open(path);
  try {
    // Not `Archive.open`: its streams throw what koni can't unpack where no
    // `catch` here sees it.
    final archive = await builtInFormats.openReader(source,
        options: ArchiveReadOptions(maxContainerDecodeSize: maxBlockBytes));
    final files = archive.entries.where((e) => e.isFile).toList();
    if (files.any((e) => e.isEncrypted)) fail(LocalImportError.encrypted);
    final pages = files
        .where((e) => !e.pathEscapedRoot && isPageEntry(e.path))
        .toList()
      ..sort((a, b) => compareNatural(a.path, b.path));
    if (pages.isEmpty) fail(LocalImportError.noImages);
    // The declared sizes, checked before anything is written.
    var declared = 0;
    for (final e in pages) {
      final size = e.uncompressedSize;
      if (size < 0) fail(LocalImportError.notAZip);
      declared += size;
      if (declared > maxBytes) fail(LocalImportError.tooLarge);
    }

    Directory(pagesDir).createSync(recursive: true);
    String dest(int i) => p.join(pagesDir,
        '${pageFileName(i)}${p.extension(pages[i].path).toLowerCase()}');
    final numbers = {for (final (i, e) in pages.indexed) e: i};
    final comicInfo = files
        .where((e) =>
            e.uncompressedSize <= maxComicInfoBytes &&
            isComicInfo(e.path))
        .firstOrNull;
    var info = const <String, dynamic>{};
    var size = 0;
    // In the file's own order, not the pages': koni keeps only the last
    // blocks of a 7z, so going back to one would unpack it again.
    for (final e in files) {
      if (identical(e, comicInfo)) {
        try {
          info = parseComicInfo(utf8.decode(
              [await for (final chunk in archive.openRead(e)) ...chunk],
              allowMalformed: true));
        } on ArchiveException {
          // The pages matter; what a file says about itself is extra.
        }
      }
      final i = numbers[e];
      if (i == null) continue;
      final out = File(dest(i)).openSync(mode: FileMode.writeOnly);
      try {
        await for (final chunk in archive.openRead(e)) {
          size += chunk.length;
          // A size the file lied about.
          if (size > maxBytes) fail(LocalImportError.tooLarge);
          out.writeFromSync(chunk);
        }
      } finally {
        out.closeSync();
      }
    }
    return (
      pageCount: pages.length,
      size: size,
      firstPage: dest(0),
      epub: null,
      info: info,
    );
  } on ArchiveException catch (e) {
    fail(archiveProblem(e)); // a full disk (FileSystemException) goes through
  } on OutOfMemoryError {
    // A step inside a block can declare a size [maxBlockBytes] doesn't see.
    fail(LocalImportError.tooLarge);
  } on RangeError {
    fail(LocalImportError.notAZip); // what koni throws at some damaged headers
  } on StateError {
    fail(LocalImportError.notAZip);
  } finally {
    await source.close();
  }
}
