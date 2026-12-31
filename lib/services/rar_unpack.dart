import 'dart:convert';
import 'dart:io';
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
import 'rar_solid.dart';

/// koni_archive sets aside a page's whole declared size, and the dictionary
/// it declares (up to 4 GB), before it decodes a byte. So both are checked
/// first. Real pages are a few MB, and WinRAR's usual dictionary is 32 MB. A
/// solid RAR ([unpackSolidRar]) takes no more: its dictionary, one page, and
/// that page as it was packed.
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

/// [unpackCbzSync] for a RAR: the same pages, names, record and exceptions,
/// and its ComicInfo.xml in the record's `info`. Pages are written to disk one
/// at a time, counted against [maxBytes] as they arrive. Refused before
/// anything is decoded: a page over [maxPageBytes], a dictionary over
/// [maxDictionaryBytes], and in a solid file any entry over [maxPageBytes],
/// because the ones between the pages are decoded too. On failure [pagesDir] is left for the caller to
/// delete. Run it off the UI isolate.
Future<UnpackedComic> unpackRar(
    String path, String pagesDir,
    {int maxBytes = maxUnpackedBytes,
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
    final pages = [
      for (final (i, e) in archive.entries.indexed)
        if (e.isFile && !e.pathEscapedRoot && isPageEntry(e.path))
          (at: i, entry: e, header: headers[i]),
    ]..sort((a, b) => compareNatural(a.entry.path, b.entry.path));
    if (pages.isEmpty) fail(LocalImportError.noImages);
    final infoAt = archive.entries.indexWhere((e) =>
        e.isFile && e.uncompressedSize <= maxComicInfoBytes && isComicInfo(e.path));
    // Whether a file goes on from the one before it is up to that file's own
    // flag; the archive's flag, in the main header, can say something else.
    final solid = headers.any((h) => h.solid);
    final decoded = solid ? headers : [for (final f in pages) f.header];
    if (_over(decoded.map((h) => h.unpackedSize), maxBytes) ||
        // The packed size too: a page's packed bytes are read in one go.
        decoded.any((h) =>
            h.unpackedSize > maxPageBytes ||
            h.dataSize > maxPageBytes ||
            h.windowSize > maxDictionaryBytes)) {
      fail(LocalImportError.tooLarge);
    }

    Directory(pagesDir).createSync(recursive: true);
    String dest(int i) => p.join(pagesDir,
        '${pageFileName(i)}${p.extension(pages[i].entry.path).toLowerCase()}');
    var info = const <String, dynamic>{};
    void readInfo(List<int> bytes) =>
        info = parseComicInfo(utf8.decode(bytes, allowMalformed: true));
    var size = 0;
    void count(int bytes) {
      size += bytes;
      // A size the file lied about.
      if (size > maxBytes) fail(LocalImportError.tooLarge);
    }

    if (solid) {
      final numbers = {for (final (i, f) in pages.indexed) f.at: i};
      unpackSolidRar(path, headers,
          wanted: (at) => at == infoAt || numbers.containsKey(at),
          onFile: (at, bytes) {
            if (at == infoAt) return readInfo(bytes);
            count(bytes.length);
            File(dest(numbers[at]!)).writeAsBytesSync(bytes);
          });
    } else {
      if (infoAt >= 0) {
        try {
          readInfo([
            await for (final chunk in archive.openRead(archive.entries[infoAt]))
              ...chunk
          ]);
        } on ArchiveException {
          // The pages matter; what a file says about itself is extra.
        }
      }
      for (final (i, page) in pages.indexed) {
        final out = File(dest(i)).openSync(mode: FileMode.writeOnly);
        try {
          await for (final chunk in archive.openRead(page.entry)) {
            count(chunk.length);
            out.writeFromSync(chunk);
          }
        } finally {
          out.closeSync();
        }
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
    fail(archiveProblem(e)); // FileSystemException goes through: a full disk isn't the file's fault
  } finally {
    await archive.close();
  }
}
