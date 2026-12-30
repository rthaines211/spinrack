import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../local_import.dart' show compareNatural, isPageEntry;

/// [length] bytes of a file from [start], or its last [length] when [start] is
/// null, and how long the whole file is.
typedef ReadRange = Future<({Uint8List bytes, int total})> Function(
    {int? start, required int length});

/// A file that can't be read piece by piece: not a zip (a RAR called .cbz), or
/// one of a kind this reader doesn't do. The whole file may still open.
class NotRemoteZip implements Exception {
  final String why;
  const NotRemoteZip(this.why);
  @override
  String toString() => 'NotRemoteZip($why)';
}

typedef ZipEntryAt = ({
  String name,
  int method,
  int packed,
  int size,
  int offset,
});

/// A CBZ in a cloud, read without fetching it: a zip's list of files is at its
/// end, so two small reads give the page count and one more gives any page.
/// Pages are in the order an import puts them ([isPageEntry],
/// [compareNatural]), so page 7 here is page 7 of the downloaded copy.
class RemoteZip {
  RemoteZip._(this._read, this.pages, this.comicInfo);

  final ReadRange _read;
  final List<ZipEntryAt> pages;

  /// The entry of its ComicInfo.xml.
  final ZipEntryAt? comicInfo;

  /// The end record (22 bytes) and the longest comment it can have.
  static const _tail = 22 + 65535;

  /// ponytail: a page bigger than this is not a page.
  static const _maxEntry = 128 * 1024 * 1024;

  static Future<RemoteZip> open(ReadRange read) async {
    final (bytes: tail, :total) = await read(length: _tail);
    final start = total - tail.length;
    final d = ByteData.sublistView(tail);
    var end = tail.length - 22;
    while (end >= 0 && d.getUint32(end, Endian.little) != 0x06054b50) {
      end--;
    }
    if (end < 0) throw const NotRemoteZip('no end record');
    var count = d.getUint16(end + 10, Endian.little);
    var size = d.getUint32(end + 12, Endian.little);
    var at = d.getUint32(end + 16, Endian.little);
    var listEnd = start + end;
    if (at == 0xffffffff || size == 0xffffffff || count == 0xffff) {
      // Zip64: the real numbers are in a record of their own.
      final loc = end - 20;
      if (loc < 0 || d.getUint32(loc, Endian.little) != 0x07064b50) {
        throw const NotRemoteZip('zip64 without a locator');
      }
      final where = _u64(d, loc + 8);
      final rec = (await read(start: where, length: 56)).bytes;
      final r = ByteData.sublistView(rec);
      if (rec.length < 56 || r.getUint32(0, Endian.little) != 0x06064b50) {
        throw const NotRemoteZip('bad zip64 record');
      }
      count = _u64(r, 32);
      size = _u64(r, 40);
      at = _u64(r, 48);
      listEnd = where;
    }
    // Something in front of the zip moves everything by as much.
    final shift = listEnd - size - at;
    at += shift;
    if (shift < 0 || size > 64 * 1024 * 1024) {
      throw const NotRemoteZip('bad list');
    }
    final list = at >= start
        ? Uint8List.sublistView(tail, at - start, at - start + size)
        : (await read(start: at, length: size)).bytes;
    if (list.length < size) throw const NotRemoteZip('cut short');
    final entries = _entries(list, count, shift);
    return RemoteZip._(
      read,
      entries.where((e) => isPageEntry(e.name)).toList()
        ..sort((a, b) => compareNatural(a.name, b.name)),
      entries
          .where((e) =>
              p.posix.basename(e.name).toLowerCase() == 'comicinfo.xml' &&
              e.size <= 1024 * 1024)
          .firstOrNull,
    );
  }

  static int _u64(ByteData d, int at) {
    final v = d.getUint64(at, Endian.little);
    if (v < 0) throw const NotRemoteZip('bad number');
    return v;
  }

  static List<ZipEntryAt> _entries(Uint8List list, int count, int shift) {
    final d = ByteData.sublistView(list);
    final out = <ZipEntryAt>[];
    var at = 0;
    for (var i = 0; i < count; i++) {
      if (at + 46 > list.length ||
          d.getUint32(at, Endian.little) != 0x02014b50) {
        throw const NotRemoteZip('bad entry');
      }
      final flags = d.getUint16(at + 8, Endian.little);
      final method = d.getUint16(at + 10, Endian.little);
      var packed = d.getUint32(at + 20, Endian.little);
      var size = d.getUint32(at + 24, Endian.little);
      final nameLength = d.getUint16(at + 28, Endian.little);
      final extraLength = d.getUint16(at + 30, Endian.little);
      final noteLength = d.getUint16(at + 32, Endian.little);
      var offset = d.getUint32(at + 42, Endian.little);
      final extraAt = at + 46 + nameLength;
      final next = extraAt + extraLength + noteLength;
      if (next > list.length) throw const NotRemoteZip('bad entry');
      final nameBytes = Uint8List.sublistView(list, at + 46, extraAt);
      for (var x = extraAt; x + 4 <= extraAt + extraLength;) {
        final tag = d.getUint16(x, Endian.little);
        final length = d.getUint16(x + 2, Endian.little);
        var v = x + 4;
        x = v + length;
        if (tag != 1 || x > extraAt + extraLength) continue;
        // Zip64: only the numbers that didn't fit, in this order.
        int big(int small) {
          if (small != 0xffffffff || v + 8 > x) return small;
          v += 8;
          return _u64(d, v - 8);
        }

        size = big(size);
        packed = big(packed);
        offset = big(offset);
      }
      final name = flags & 0x800 != 0
          ? utf8.decode(nameBytes, allowMalformed: true)
          : _oldName(nameBytes);
      at = next;
      if (name.endsWith('/')) continue;
      if (flags & 1 != 0 && isPageEntry(name)) {
        throw const NotRemoteZip('password');
      }
      out.add((
        name: name,
        method: method,
        packed: packed,
        size: size,
        offset: offset + shift
      ));
    }
    return out;
  }

  /// Many tools write UTF-8 and don't say so.
  static String _oldName(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// The contents of [e].
  Future<Uint8List> bytes(ZipEntryAt e) async {
    if (e.packed > _maxEntry || e.size > _maxEntry) {
      throw const NotRemoteZip('page too large');
    }
    // The entry's own header repeats its name and has extras of its own
    // length: guess it, and read the rest if the guess was short.
    final guess = 30 + e.name.length * 3 + 256;
    var got =
        (await _read(start: e.offset, length: guess + e.packed)).bytes;
    if (got.length < 30 ||
        ByteData.sublistView(got).getUint32(0, Endian.little) != 0x04034b50) {
      throw const NotRemoteZip('bad page');
    }
    final d = ByteData.sublistView(got);
    final from = 30 +
        d.getUint16(26, Endian.little) +
        d.getUint16(28, Endian.little);
    if (got.length < from + e.packed) {
      got = (await _read(
              start: e.offset + from, length: max(1, e.packed)))
          .bytes;
      if (got.length < e.packed) throw const NotRemoteZip('cut short');
      got = Uint8List.sublistView(got, 0, e.packed);
    } else {
      got = Uint8List.sublistView(got, from, from + e.packed);
    }
    switch (e.method) {
      case 0:
        return got;
      case 8:
        final out = _Capped(_maxEntry);
        try {
          ZLibDecoder(raw: true).startChunkedConversion(out)
            ..add(got)
            ..close();
        } on NotRemoteZip {
          rethrow;
        } catch (_) {
          throw const NotRemoteZip('damaged page');
        }
        return out.taken.takeBytes();
      default:
        throw NotRemoteZip('method ${e.method}');
    }
  }
}

/// Collects what a page unpacks to, and stops one that never ends.
class _Capped extends ByteConversionSink {
  _Capped(this.most);
  final int most;
  final taken = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    taken.add(chunk);
    if (taken.length > most) throw const NotRemoteZip('page too large');
  }

  @override
  void close() {}
}
