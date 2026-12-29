import 'dart:io';

import 'package:koni_archive/io.dart';
import 'package:path/path.dart' as p;

import 'local_import.dart';

/// ponytail: koni_archive keeps every page of a *solid* RAR in memory until
/// the archive closes, so solid files get a lower ceiling than the 4 GB of
/// [maxUnpackedBytes]. Raise it if iPads with more memory need it.
const maxSolidRarBytes = 512 * 1024 * 1024;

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

/// Whether the RAR whose first bytes are [head] is solid, from its main
/// header. False for anything it can't read, including RAR5 files with
/// encrypted headers (their first header is the encryption header).
bool isSolidRar(List<int> head) {
  if (!isRar(head) || head.length < 8) return false;
  if (head[6] == 0x00) {
    // RAR4: 7-byte signature, then the main header: CRC u16, type (0x73),
    // flags u16 little-endian. Solid is flag 0x0008.
    if (head.length < 12 || head[9] != 0x73) return false;
    return (head[10] | head[11] << 8) & 0x0008 != 0;
  }
  if (head[6] != 0x01 || head[7] != 0x00) return false;
  // RAR5: 8-byte signature, CRC32, then variable-length ints.
  var at = 12;
  int? vint() {
    var v = 0;
    for (var shift = 0; at < head.length && shift < 64; shift += 7) {
      final b = head[at++];
      v |= (b & 0x7f) << shift;
      if (b & 0x80 == 0) return v;
    }
    return null;
  }

  final size = vint(), type = vint(), flags = vint();
  if (size == null || type == null || flags == null || type != 1) return false;
  if (flags & 0x0001 != 0 && vint() == null) return false; // extra area size
  final archiveFlags = vint();
  return archiveFlags != null && archiveFlags & 0x0004 != 0;
}

LocalImportError _problem(ArchiveException e) => switch (e) {
      EncryptedArchiveException() => LocalImportError.encrypted,
      UnsupportedFeatureException() => LocalImportError.unsupported,
      SizeLimitExceededException() => LocalImportError.tooLarge,
      _ => LocalImportError.notAZip,
    };

/// Whether [entries] declare more than [max] bytes in all. A negative size
/// (a huge declared size that wrapped) counts as too much, and the sum
/// stops at the first step past [max], so it can't wrap either.
bool _over(Iterable<ArchiveEntry> entries, int max) {
  var total = 0;
  for (final e in entries) {
    if (e.uncompressedSize < 0) return true;
    total += e.uncompressedSize;
    if (total > max) return true;
  }
  return false;
}

/// [unpackCbzSync] for a RAR: the same pages, names, record and exceptions.
/// Pages are streamed to disk one at a time, counted against [maxBytes] as
/// they arrive; a solid file whose entries total more than [maxSolidBytes]
/// is refused before anything is written. On failure [pagesDir] is left for
/// the caller to delete. Run it off the UI isolate.
Future<({int pageCount, int size, String firstPage})> unpackRar(
    String path, String pagesDir,
    {int maxBytes = maxUnpackedBytes,
    int maxSolidBytes = maxSolidRarBytes,
    String? fileName}) async {
  final name = fileName ?? p.basename(path);
  Never fail(LocalImportError e) => throw LocalImportException(e, name);

  final raf = File(path).openSync();
  final List<int> head;
  try {
    head = raf.readSync(64);
  } finally {
    raf.closeSync();
  }

  final Archive archive;
  try {
    archive = await openArchiveFile(path);
  } on ArchiveException catch (e) {
    fail(_problem(e));
  }
  try {
    // ponytail: koni reads a bare signature followed by garbage as an empty
    // archive; so would a real empty RAR, which is no comic either.
    if (archive.entries.isEmpty) fail(LocalImportError.notAZip);
    final files = archive.entries.where((e) => e.isFile).toList();
    // First: encrypted.rar has no images, and must not say "no pages".
    if (files.any((e) => e.isEncrypted)) fail(LocalImportError.encrypted);
    // Every entry of a solid file is decoded, the skipped ones too (links
    // included, so count all of them, not only files).
    if (isSolidRar(head) && _over(archive.entries, maxSolidBytes)) {
      fail(LocalImportError.tooLarge);
    }
    final pages = files
        .where((e) => !e.pathEscapedRoot && isPageEntry(e.path))
        .toList()
      ..sort((a, b) => compareNatural(a.path, b.path));
    if (pages.isEmpty) fail(LocalImportError.noImages);
    if (_over(pages, maxBytes)) {
      fail(LocalImportError.tooLarge);
    }

    Directory(pagesDir).createSync(recursive: true);
    var size = 0;
    String? first;
    for (var i = 0; i < pages.length; i++) {
      final ext = p.extension(pages[i].path).toLowerCase();
      final dest = p.join(pagesDir, '${pageFileName(i)}$ext');
      first ??= dest;
      final out = File(dest).openSync(mode: FileMode.writeOnly);
      try {
        await for (final chunk in archive.openRead(pages[i])) {
          size += chunk.length;
          // A size the file lied about.
          if (size > maxBytes) fail(LocalImportError.tooLarge);
          out.writeFromSync(chunk);
        }
      } finally {
        out.closeSync();
      }
    }
    return (pageCount: pages.length, size: size, firstPage: first!);
  } on ArchiveException catch (e) {
    fail(_problem(e)); // FileSystemException goes through: a full disk isn't the file's fault
  } finally {
    await archive.close();
  }
}
