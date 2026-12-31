import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart' hide ZLibDecoder;

/// No page picture is bigger than this: real ones are a few MB, and the reader
/// has to hold one in memory.
const maxPageBytes = 128 * 1024 * 1024;

/// An entry unpacks to more than it may.
class ZipEntryTooLarge implements Exception {
  const ZipEntryTooLarge();
}

/// The files of the zip in [input], as `ZipDecoder` gives them, without its
/// links: `ZipDecoder` unpacks each link whole just to learn where it leads,
/// which a zip made to fill the memory can use. No comic has any.
Archive openZip(InputStream input) {
  final directory = ZipDirectory()..read(input);
  final archive = Archive();
  final seen = <String>{};
  for (final header in directory.fileHeaders) {
    final file = header.file!;
    final name = file.filename;
    if (name.endsWith('/') || name.endsWith('\\')) continue;
    final unix = header.versionMadeBy >> 8 == 3;
    if (unix && (header.externalFileAttributes >> 16) & 0xf000 == 0xa000) {
      continue;
    }
    if (!seen.add(name)) continue;
    archive.add(ArchiveFile.file(name, file.uncompressedSize, file)
      ..compression = file.compressionMethod);
  }
  return archive;
}

/// Gives [add] what [entry] unpacks to, piece by piece, and throws
/// [ZipEntryTooLarge] as soon as that is more than [most] bytes. The size an
/// entry declares can be a lie, and `ArchiveFile` unpacks all of it in memory
/// before anyone can count. The entry can be read again after this.
void unpackEntry(ArchiveFile entry, void Function(List<int>) add,
    {required int most}) {
  final raw = entry.rawContent?.getStream(decompress: false);
  if (raw == null) return;
  final out = _Counted(add, most);
  final start = raw.position;
  try {
    switch (entry.compression) {
      case CompressionType.deflate:
        final sink = ZLibDecoder(raw: true).startChunkedConversion(out);
        _pieces(raw, 64 * 1024).forEach(sink.add);
        sink.close();
      case CompressionType.bzip2:
        BZip2Decoder().decodeStream(raw, _CountedStream(out));
      default:
        _pieces(raw, 1024 * 1024).forEach(out.add);
    }
  } finally {
    raw.setPosition(start);
  }
}

/// [raw] in pieces of up to [size] bytes. An entry can say that it goes on far
/// past the end of the file: the first piece with nothing in it is the last.
Iterable<Uint8List> _pieces(InputStream raw, int size) sync* {
  while (!raw.isEOS) {
    final piece = raw.readBytes(min(size, raw.length)).toUint8List();
    if (piece.isEmpty) return;
    yield piece;
  }
}

/// [entry]'s contents, at most [most] bytes of them. See [unpackEntry].
Uint8List readEntry(ArchiveFile entry, {required int most}) {
  final out = BytesBuilder(copy: false);
  unpackEntry(entry, out.add, most: most);
  return out.takeBytes();
}

class _Counted extends ByteConversionSink {
  _Counted(this._add, this._left);
  final void Function(List<int>) _add;
  int _left;

  @override
  void add(List<int> chunk) {
    _left -= chunk.length;
    if (_left < 0) throw const ZipEntryTooLarge();
    _add(chunk);
  }

  @override
  void close() {}
}

/// [_Counted] for the bzip2 decoder, which writes to a stream of its own kind.
class _CountedStream extends OutputStream {
  _CountedStream(this._out) : super(byteOrder: ByteOrder.littleEndian);
  final _Counted _out;
  final _small = BytesBuilder();
  int _length = 0;

  @override
  int get length => _length;

  @override
  void writeByte(int value) {
    _length++;
    _small.addByte(value);
    if (_small.length >= 64 * 1024) flush();
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    flush();
    final some = length == null || length == bytes.length
        ? bytes
        : bytes.sublist(0, length);
    _length += some.length;
    _out.add(some);
  }

  @override
  void writeStream(InputStream stream) => writeBytes(stream.toUint8List());

  @override
  void flush() {
    if (_small.isNotEmpty) _out.add(_small.takeBytes());
  }

  @override
  void clear() => _small.clear();

  @override
  Uint8List subset(int start, [int? end]) =>
      throw UnsupportedError('what was written is gone');
}
