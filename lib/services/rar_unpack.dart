import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:koni_archive/io.dart';
// koni_archive's own header parsers: an ArchiveEntry says neither whether it
// is solid nor how big its dictionary is, and a second parser of ours could
// be told something else than koni. pubspec pins koni_rar for this.
// ignore: implementation_imports
import 'package:koni_rar/src/rar4_container.dart' show parseRar4;
// ignore: implementation_imports
import 'package:koni_rar/src/rar5_container.dart'
    show Rar5FileHeader, Rar5Toc;
import 'package:path/path.dart' as p;

import 'comic_info_xml.dart';
import 'local_import.dart';

/// ponytail: koni_archive keeps every page of a *solid* RAR in memory until
/// the archive closes, so solid files get a lower ceiling than the 4 GB of
/// [maxUnpackedBytes]. Raise it if iPads with more memory need it.
const maxSolidRarBytes = 512 * 1024 * 1024;

/// koni_archive sets aside a page's whole declared size, and the dictionary
/// it declares (up to 4 GB), before it decodes a byte. So both are checked
/// first. Real pages are a few MB, and WinRAR's usual dictionary is 32 MB.
const maxRarPageBytes = 128 * 1024 * 1024;
const maxRarDictionaryBytes = 256 * 1024 * 1024;

const _rarSignature = [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07]; // Rar!\x1a\x07

/// Whether [head] (a file's first bytes) starts with the RAR signature, RAR4
/// or RAR5.
bool isRar(List<int> head) {
  if (head.length < _rarSignature.length) return false;
  for (var i = 0; i < _rarSignature.length; i++) {
    if (head[i] != _rarSignature[i]) return false;
  }
  return true;
}

/// The file koni reads from. A RAR4 header can declare a packed size so big
/// that it wraps to a negative number, which sends koni back to a header it
/// has read, for ever, adding an entry each time. So while [guarding] (the
/// headers are being read) it may read only a few times the file's length.
class _RarSource implements ByteSource {
  _RarSource(this._file);

  final FileByteSource _file;
  bool guarding = true;
  int _read = 0;

  @override
  String? get name => _file.name;

  @override
  int get length => _file.length;

  @override
  Future<Uint8List> read(int offset, int length) {
    if (guarding) _read += length;
    if (offset < 0 || length < 0 || _read > 8 * this.length + 1024 * 1024) {
      throw CorruptArchiveException('its headers lead backwards',
          format: 'rar');
    }
    return _file.read(offset, length);
  }

  @override
  Future<void> close() => _file.close();
}

/// The RAR at [path] and its file headers, which are in the order of its
/// entries.
Future<(Archive, List<Rar5FileHeader>)> _open(String path) async {
  final source = _RarSource(await FileByteSource.open(path));
  try {
    final archive = await Archive.open(source);
    final head = await source.read(0, 8);
    final toc = head[6] == 0x01 && head[7] == 0x00
        ? await Rar5Toc.parse(source, 8)
        : await parseRar4(source, 7);
    source.guarding = false;
    return (archive, toc.files);
  } catch (_) {
    await source.close();
    rethrow;
  }
}

/// What an archive koni_archive refused has wrong with it.
LocalImportError archiveProblem(ArchiveException e) => switch (e) {
      EncryptedArchiveException() => LocalImportError.encrypted,
      UnsupportedFeatureException() => LocalImportError.unsupported,
      SizeLimitExceededException() => LocalImportError.tooLarge,
      _ => LocalImportError.notAZip,
    };

/// Whether [sizes] add up to more than [max]. A negative size (a huge
/// declared size that wrapped) counts as too much, and the sum stops at the
/// first step past [max], so it can't wrap either.
bool _over(Iterable<int> sizes, int max) {
  var total = 0;
  for (final size in sizes) {
    if (size < 0) return true;
    total += size;
    if (total > max) return true;
  }
  return false;
}

/// Whether koni can't read a run of solid files in [headers]: in a RAR5 it
/// gives up where the run gets longer than its dictionary (at least 128 KB).
bool _solidTooLong(Iterable<Rar5FileHeader> headers) {
  var total = 0, dictionary = 0x20000;
  for (final h in headers) {
    if (h.version == 29) return false; // RAR4: koni makes room for the run
    if (!h.solid) (total, dictionary) = (0, 0x20000);
    total += h.unpackedSize;
    dictionary = max(dictionary, h.windowSize);
    if (h.solid && total > dictionary) return true;
  }
  return false;
}

/// Where the ComicInfo.xml is among [archive]'s entries; null when there is
/// none, or reading it would take more than a page may.
int? _comicInfoAt(Archive archive, List<Rar5FileHeader> headers,
    {required bool solid, required int maxDictionaryBytes}) {
  final at =
      archive.entries.indexWhere((e) => e.isFile && isComicInfo(e.path));
  if (at < 0) return null;
  final h = headers[at];
  bool small(int size) => size >= 0 && size <= maxComicInfoBytes;
  return small(h.unpackedSize) &&
          small(h.dataSize) &&
          h.windowSize <= maxDictionaryBytes &&
          !(solid && _solidTooLong(headers.take(at + 1)))
      ? at
      : null;
}

/// What the ComicInfo.xml at [at] says. A comic opens without it.
Future<Map<String, dynamic>> _readInfo(Archive archive, int at) async {
  try {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in archive.openRead(archive.entries[at])) {
      bytes.add(chunk);
      if (bytes.length > maxComicInfoBytes) return const {};
    }
    return parseComicInfo(utf8.decode(bytes.takeBytes(), allowMalformed: true));
  } on ArchiveException catch (_) {
    return const {};
  }
}

/// [unpackCbzSync] for a RAR: the same pages, names, record and exceptions.
/// Pages are streamed to disk one at a time, counted against [maxBytes] as
/// they arrive. Refused before anything is decoded: a solid file whose entries
/// total more than [maxSolidBytes], a page over [maxPageBytes], a dictionary
/// over [maxDictionaryBytes]. On failure [pagesDir] is left for the caller to
/// delete. Run it off the UI isolate.
Future<UnpackedComic> unpackRar(
    String path, String pagesDir,
    {int maxBytes = maxUnpackedBytes,
    int maxSolidBytes = maxSolidRarBytes,
    int maxPageBytes = maxRarPageBytes,
    int maxDictionaryBytes = maxRarDictionaryBytes,
    String? fileName}) async {
  final name = fileName ?? p.basename(path);
  Never fail(LocalImportError e) => throw LocalImportException(e, name);

  final Archive archive;
  final List<Rar5FileHeader> headers;
  try {
    (archive, headers) = await _open(path);
  } on ArchiveException catch (e) {
    fail(archiveProblem(e));
  }
  try {
    // ponytail: koni reads a bare signature followed by garbage as an empty
    // archive; so would a real empty RAR, which is no comic either.
    if (archive.entries.isEmpty) fail(LocalImportError.notAZip);
    final files = archive.entries.where((e) => e.isFile).toList();
    // First: encrypted.rar has no images, and must not say "no pages".
    if (files.any((e) => e.isEncrypted)) fail(LocalImportError.encrypted);
    // Whether koni decodes a file as solid is up to that file's own flag; the
    // archive's flag, in the main header, can say something else.
    final solid = headers.any((h) => h.solid);
    // Every entry of a solid file is decoded, the skipped ones too (links
    // included, so count all of them, not only files).
    if (solid &&
        (_over(headers.map((h) => h.unpackedSize), maxSolidBytes) ||
            _over(headers.map((h) => h.dataSize), maxSolidBytes))) {
      fail(LocalImportError.tooLarge);
    }
    final pages = [
      for (final (i, e) in archive.entries.indexed)
        if (e.isFile && !e.pathEscapedRoot && isPageEntry(e.path))
          (at: i, entry: e, header: headers[i]),
    ]..sort((a, b) => compareNatural(a.entry.path, b.entry.path));
    if (pages.isEmpty) fail(LocalImportError.noImages);
    if (_over(pages.map((f) => f.header.unpackedSize), maxBytes) ||
        // The packed size too: koni reads a page's packed bytes in one go.
        pages.any((f) =>
            f.header.unpackedSize > maxPageBytes ||
            f.header.dataSize > maxPageBytes) ||
        (solid ? headers : pages.map((f) => f.header))
            .any((h) => h.windowSize > maxDictionaryBytes)) {
      fail(LocalImportError.tooLarge);
    }
    if (_solidTooLong(headers.take(pages.map((f) => f.at).reduce(max) + 1))) {
      fail(LocalImportError.unsupported);
    }

    Directory(pagesDir).createSync(recursive: true);
    String dest(int i) => p.join(pagesDir,
        '${pageFileName(i)}${p.extension(pages[i].entry.path).toLowerCase()}');
    final order = [for (var i = 0; i < pages.length; i++) i];
    // Last one first in a solid file: koni then decodes the run once and has
    // the rest ready. Going forward it starts over for every page.
    if (solid) order.sort((a, b) => pages[b].at.compareTo(pages[a].at));
    final about = _comicInfoAt(archive, headers,
        solid: solid, maxDictionaryBytes: maxDictionaryBytes);
    final lastPage = pages.map((f) => f.at).reduce(max);
    var info = const <String, dynamic>{};
    // In a solid file whichever comes last goes first, as with the pages.
    if (about != null && about > lastPage) {
      info = await _readInfo(archive, about);
    }
    var size = 0;
    for (final i in order) {
      final out = File(dest(i)).openSync(mode: FileMode.writeOnly);
      try {
        await for (final chunk in archive.openRead(pages[i].entry)) {
          size += chunk.length;
          // A size the file lied about.
          if (size > maxBytes) fail(LocalImportError.tooLarge);
          out.writeFromSync(chunk);
        }
      } finally {
        out.closeSync();
      }
    }
    if (about != null && about < lastPage) {
      info = await _readInfo(archive, about);
    }
    return (
      pageCount: pages.length,
      size: size,
      firstPage: dest(0),
      epub: null,
      info: info,
    );
  } on ArchiveException catch (e) {
    fail(archiveProblem(e)); // FileSystemException goes through: a full disk isn't the file's fault
  } finally {
    await archive.close();
  }
}
