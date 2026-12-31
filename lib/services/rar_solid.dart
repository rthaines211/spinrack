import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:koni_archive/koni_archive.dart';
// koni's RAR parts that a solid run can share: see rar_unpack.dart.
// ignore: implementation_imports
import 'package:koni_rar/src/rar4_filters.dart' show Rar4Filters;
// ignore: implementation_imports
import 'package:koni_rar/src/rar4_ppmd.dart'
    show Ppmd7Model, PpmdError, PpmdRarRangeDecoder;
// ignore: implementation_imports
import 'package:koni_rar/src/rar5_container.dart' show Rar5FileHeader;

// Solid RARs (RAR 3/4 and RAR 5), read front to back with little memory.
//
// In a solid RAR each file goes on where the one before it stopped, so page
// 20 can't be read without 1 to 19. koni_rar keeps the whole run in memory
// for that, and misreads real ones (it takes only the first file to have its
// own code tables). All that has to be kept is the dictionary (4 MB in a
// RAR 4, usually 32 MB in a RAR 5) and the file being read.
//
// Ported from rardecode, Copyright (c) 2015 Nicholas Waples, BSD 2-Clause,
// and koni_rar, MIT. Both notices are in assets/licenses.txt.

const _damaged = FormatException('damaged RAR data');
const _maxRar4Window = 4 * 1024 * 1024;

/// Decodes [headers]' files in order and hands each one [wanted] to [onFile].
/// The bytes are good only until [onFile] returns. A run is decoded no
/// further than its last wanted file. Sizes are not limited here: the caller
/// checks the headers first. Throws a koni [ArchiveException].
void unpackSolidRar(String path, List<Rar5FileHeader> headers,
    {required bool Function(int index) wanted,
    required void Function(int index, Uint8List bytes) onFile}) {
  final file = File(path).openSync();
  try {
    for (var start = 0; start < headers.length;) {
      var end = start + 1;
      while (end < headers.length && headers[end].solid) {
        end++;
      }
      var last = end - 1;
      while (last >= start && !wanted(last)) {
        last--;
      }
      if (last >= start) {
        _Run(file, headers, start, last).unpack(wanted, onFile);
      }
      start = end;
    }
  } on FormatException {
    throw CorruptArchiveException('damaged data in a solid file', format: 'rar');
  } on PpmdError {
    throw CorruptArchiveException('damaged data in a solid file', format: 'rar');
  } on RangeError {
    throw CorruptArchiveException('damaged data in a solid file', format: 'rar');
  } finally {
    file.closeSync();
  }
}

/// Files [first] to [last] of [headers], each packed with the ones before it.
class _Run {
  _Run(this._file, this._headers, this._first, this._last);

  final RandomAccessFile _file;
  final List<Rar5FileHeader> _headers;
  final int _first, _last;

  // Kept from file to file, and made bigger when one needs it.
  Uint8List _packed = Uint8List(0), _out = Uint8List(0);

  static bool _isFile(Rar5FileHeader h) =>
      !h.isDirectory && h.redirectTarget == null;

  static bool _isPacked(Rar5FileHeader h) =>
      _isFile(h) && h.method != 0 && h.dataSize > 0;

  void unpack(bool Function(int) wanted, void Function(int, Uint8List) onFile) {
    final files = _headers.sublist(_first, _last + 1);
    var lastPacked = _last;
    while (lastPacked > _first && !_isPacked(_headers[lastPacked])) {
      lastPacked--;
    }
    _Decoder? decoder;
    for (var i = _first; i <= _last; i++) {
      final h = _headers[i];
      if (!_isFile(h)) continue;
      final size = h.unpackedSize;
      final Uint8List bytes;
      if (_isPacked(h)) {
        decoder ??= _decoderFor(files);
        if (_out.length < size) _out = Uint8List(size);
        decoder.unpack(_read(h), h.dataSize, _out, size, more: i < lastPacked);
        bytes = Uint8List.sublistView(_out, 0, size);
      } else {
        // Stored as it is. It isn't part of what the next file refers to.
        if (!wanted(i)) continue;
        if (h.dataSize != size) throw _damaged;
        bytes = Uint8List.sublistView(_read(h), 0, size);
      }
      // Not checked before: koni gets a program of over 16 MB wrong, in what
      // it does after unpacking it. The next files don't depend on that.
      if (!wanted(i)) continue;
      if (h.crc32 case final crc? when getCrc32(bytes) != crc) {
        throw _damaged;
      }
      onFile(i, bytes);
    }
  }

  _Decoder _decoderFor(List<Rar5FileHeader> files) {
    final packed = files.where(_isPacked);
    final total = packed.fold(0, (sum, h) => sum + h.unpackedSize);
    if (packed.every((h) => h.version == 29 && h.unpackVersion == 29)) {
      return _Rar4(min(total, _maxRar4Window));
    }
    if (packed.every((h) => h.version == 50)) {
      return _Rar5(min(total, packed.map((h) => h.windowSize).reduce(max)));
    }
    throw UnsupportedFeatureException('solid RAR 2 or RAR 7',
        format: 'rar');
  }

  /// [h]'s packed bytes, with [_pad] zeros after them.
  Uint8List _read(Rar5FileHeader h) {
    if (_packed.length < h.dataSize + _pad) {
      _packed = Uint8List(h.dataSize + _pad);
    }
    _file.setPositionSync(h.dataOffset);
    if (_file.readIntoSync(_packed, 0, h.dataSize) != h.dataSize) {
      throw _damaged;
    }
    _packed.fillRange(h.dataSize, h.dataSize + _pad, 0);
    return _packed;
  }
}

/// A step reads at most this much past the end before [_Bits.check] sees it.
const _pad = 64;

/// Reads bits, the highest of each byte first.
class _Bits {
  _Bits(this._data, int length) : end = length * 8;

  final Uint8List _data;
  final int end;
  int pos = 0;

  /// Throws once more has been read than there is.
  @pragma('vm:prefer-inline')
  void check() {
    if (pos > end) throw _damaged;
  }

  /// The next [n] bits (up to 24).
  @pragma('vm:prefer-inline')
  int peek(int n) {
    final i = pos >> 3;
    final d = _data;
    final word = d[i] << 24 | d[i + 1] << 16 | d[i + 2] << 8 | d[i + 3];
    return (word >> (32 - (pos & 7) - n)) & ((1 << n) - 1);
  }

  @pragma('vm:prefer-inline')
  int read(int n) {
    final value = peek(n);
    pos += n;
    return value;
  }

  int readByte() {
    check();
    return read(8);
  }

  void align() => pos = (pos + 7) & ~7;
}

/// A table of codes: the shorter a code, the more often it is used.
class _Codes {
  static const _quickBits = 10;

  // For each length, one past its last code (as 16 bits), and where its first
  // symbol is in _symbols.
  final _limit = Int32List(16), _start = Int32List(16);
  Int32List _symbols = Int32List(0);
  final _quick = Int32List(1 << _quickBits); // symbol << 4 | length, 0 = longer

  void build(Uint8List lengths, int from, int count) {
    final counts = Int32List(16);
    for (var i = 0; i < count; i++) {
      counts[lengths[from + i]]++;
    }
    counts[0] = 0;
    if (_symbols.length < count) _symbols = Int32List(count);
    var code = 0, symbols = 0;
    for (var length = 1; length < 16; length++) {
      _start[length] = symbols - code;
      code += counts[length];
      symbols += counts[length];
      if (code > 1 << length) throw _damaged;
      _limit[length] = code << (16 - length);
      code <<= 1;
    }
    final next = Int32List(16);
    for (var length = 2; length < 16; length++) {
      next[length] = next[length - 1] + counts[length - 1];
    }
    for (var i = 0; i < count; i++) {
      final length = lengths[from + i];
      if (length > 0) _symbols[next[length]++] = i;
    }
    _quick.fillRange(0, _quick.length, 0);
    for (var length = 1, at = 0, s = 0; length <= _quickBits; length++) {
      final step = 1 << (_quickBits - length);
      for (var n = counts[length]; n > 0; n--) {
        _quick.fillRange(at, at + step, _symbols[s++] << 4 | length);
        at += step;
      }
    }
  }

  @pragma('vm:prefer-inline')
  int read(_Bits bits) {
    final next = bits.peek(16);
    final quick = _quick[next >> (16 - _quickBits)];
    if (quick != 0) {
      bits.pos += quick & 15;
      return quick >> 4;
    }
    return _readLong(bits, next);
  }

  int _readLong(_Bits bits, int next) {
    for (var length = 1; length < 16; length++) {
      if (next < _limit[length]) {
        bits.pos += length;
        return _symbols[_start[length] + (next >> (16 - length))];
      }
    }
    throw _damaged;
  }
}

/// Reads the lengths both versions pack their code tables as: 20 lengths of
/// four bits first, whose codes then spell out the lengths in [into]. RAR 4
/// can give them as changes to the table before ([add]).
void _readLengths(_Bits bits, Uint8List into, {required bool add}) {
  final first = Uint8List(20);
  for (var i = 0; i < 20;) {
    final length = bits.read(4);
    if (length == 15) {
      final zeros = bits.read(4);
      if (zeros > 0) {
        i += zeros + 2; // already zero
        continue;
      }
    }
    first[i++] = length;
  }
  final codes = _Codes()..build(first, 0, 20);
  for (var i = 0; i < into.length;) {
    bits.check();
    final code = codes.read(bits);
    if (code < 16) {
      into[i] = add ? (into[i] + code) & 15 : code;
      i++;
      continue;
    }
    final n = code.isEven ? bits.read(3) + 3 : bits.read(7) + 11;
    final end = min(i + n, into.length);
    if (code < 18) {
      if (i == 0) throw _damaged;
      into.fillRange(i, end, into[i - 1]);
    } else {
      into.fillRange(i, end, 0);
    }
    i = end;
  }
  bits.check();
}

/// What the two versions share: the dictionary, and copying from it.
sealed class _Decoder {
  _Decoder(int window) : _window = Uint8List(max(window, 1));

  /// The last bytes of the files before this one, in a ring. As they were
  /// before any filter: that is what later files refer to.
  final Uint8List _window;
  int _windowAt = 0, _windowFilled = 0;

  // The file being read.
  late Uint8List _out;
  late int _size;
  int _at = 0;

  // The last four distances, newest first, and the last length.
  int _d0 = 0, _d1 = 0, _d2 = 0, _d3 = 0;
  int _length = 0;

  /// Fills the first [size] bytes of [out] from [packed], whose first
  /// [length] bytes count. [more]: another file goes on from here.
  void unpack(Uint8List packed, int length, Uint8List out, int size,
      {required bool more}) {
    _out = out;
    _size = size;
    _at = 0;
    _decode(_Bits(packed, length), more);
    if (_at != size) throw _damaged;
    if (more) _remember();
    _filter();
  }

  void _decode(_Bits bits, bool more);
  void _filter();

  void _remember() {
    final n = min(_size, _window.length);
    final from = _size - n;
    final first = min(n, _window.length - _windowAt);
    _window.setRange(_windowAt, _windowAt + first, _out, from);
    _window.setRange(0, n - first, _out, from + first);
    _windowAt = (_windowAt + n) % _window.length;
    _windowFilled = min(_windowFilled + n, _window.length);
  }

  @pragma('vm:prefer-inline')
  void _literal(int byte) {
    if (_at >= _size) throw _damaged;
    _out[_at++] = byte;
  }

  void _push(int distance) {
    _d3 = _d2;
    _d2 = _d1;
    _d1 = _d0;
    _d0 = distance;
  }

  /// Makes the [i]th last distance the newest.
  void _again(int i) {
    final distance = [_d0, _d1, _d2, _d3][i];
    if (i > 2) _d3 = _d2;
    if (i > 1) _d2 = _d1;
    if (i > 0) _d1 = _d0;
    _d0 = distance;
  }

  void _copy(int length, int distance) {
    final out = _out;
    var at = _at;
    final end = at + length;
    if (end > _size) throw _damaged;
    var back = distance - at; // how far before this file it starts
    if (back > 0) {
      if (back > _windowFilled) throw _damaged;
      final window = _window;
      var from = _windowAt - back;
      if (from < 0) from += window.length;
      while (back > 0 && at < end) {
        out[at++] = window[from++];
        if (from == window.length) from = 0;
        back--;
      }
    }
    if (at < end && distance <= 0) throw _damaged;
    for (var from = at - distance; at < end;) {
      out[at++] = out[from++];
    }
    _at = end;
  }
}

/// RAR 2.9 to 4.
class _Rar4 extends _Decoder {
  _Rar4(super.window);

  static const _mainCodes = 299, _distanceCodes = 60, _lowCodes = 17;
  static const _lengthCodes = 28;

  final _lengths =
      Uint8List(_mainCodes + _distanceCodes + _lowCodes + _lengthCodes);
  final _main = _Codes(), _distance = _Codes(), _low = _Codes();
  final _lengthTable = _Codes();
  int _lowDistance = 0, _lowRepeats = 0;

  /// Whether the next bytes start with a block header: at the start, and when
  /// the last file ended by saying so. Else its tables go on.
  bool _needsHeader = true;

  final _filters = Rar4Filters();

  // PPMd, the other way a block can be packed. Pictures never are, but a
  // text file between them can be.
  bool _isPpmd = false;
  Ppmd7Model? _model;
  PpmdRarRangeDecoder? _range;
  int _escape = 2;

  static const _lengthBase = [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 20, //
    24, 28, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224,
  ];
  static const _lengthBits = [
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, //
    2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5,
  ];
  static const _distanceBits = [
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, //
    10, 10, 11, 11, 12, 12, 13, 13, 14, 14, 15, 15, 16, 16, 16, 16, 16, //
    16, 16, 16, 16, 16, 16, 16, 16, 16, 18, 18, 18, 18, 18, 18, 18, 18, //
    18, 18, 18, 18,
  ];
  static final _distanceBase = () {
    final base = Int32List(_distanceCodes);
    for (var i = 1; i < base.length; i++) {
      base[i] = base[i - 1] + (1 << _distanceBits[i - 1]);
    }
    return base;
  }();
  static const _shortBase = [0, 4, 8, 16, 32, 64, 128, 192];
  static const _shortBits = [2, 2, 3, 4, 5, 6, 6, 6];

  @override
  void _filter() {
    if (_filters.isNotEmpty) _filters.apply(_out, 0, _size);
  }

  @override
  void _decode(_Bits bits, bool more) {
    if (_needsHeader) _readHeader(bits);
    // The end is marked, and what the mark says matters to the next file. It
    // is read only when there is one.
    while (more || _at < _size) {
      if (!(_isPpmd ? _ppmdStep(bits) : _step(bits))) return;
    }
  }

  void _readHeader(_Bits bits) {
    _needsHeader = false;
    bits.align();
    bits.check();
    _isPpmd = bits.read(1) == 1;
    if (_isPpmd) return _readPpmdHeader(bits);
    final add = bits.read(1) == 1;
    _readLengths(bits, _lengths, add: add);
    var from = 0;
    _main.build(_lengths, from, _mainCodes);
    _distance.build(_lengths, from += _mainCodes, _distanceCodes);
    _low.build(_lengths, from += _distanceCodes, _lowCodes);
    _lengthTable.build(_lengths, from += _lowCodes, _lengthCodes);
    _lowDistance = _lowRepeats = 0;
  }

  /// One byte, copy or command. False: the file ends here.
  bool _step(_Bits bits) {
    bits.check();
    final code = _main.read(bits);
    if (code < 256) {
      _literal(code);
      return true;
    }
    if (code >= 271) {
      final i = code - 271;
      var length = _lengthBase[i] + 3;
      if (_lengthBits[i] > 0) length += bits.read(_lengthBits[i]);
      final d = _distance.read(bits);
      var distance = _distanceBase[d] + 1;
      final extra = _distanceBits[d];
      if (extra >= 4) {
        if (extra > 4) distance += bits.read(extra - 4) << 4;
        if (_lowRepeats > 0) {
          _lowRepeats--;
          distance += _lowDistance;
        } else {
          final low = _low.read(bits);
          if (low == 16) {
            _lowRepeats = 15;
          } else {
            _lowDistance = low;
          }
          distance += _lowDistance;
        }
      } else if (extra > 0) {
        distance += bits.read(extra);
      }
      if (distance >= 0x2000) length++;
      if (distance >= 0x40000) length++;
      _push(distance);
      _copy(_length = length, distance);
      return true;
    }
    switch (code) {
      case 256:
        if (bits.read(1) == 1) {
          _readHeader(bits);
          return true;
        }
        _needsHeader = bits.read(1) == 1;
        return false;
      case 257:
        _addFilter(() => bits.readByte());
      case 258:
        if (_length > 0) _copy(_length, _d0);
      case < 263:
        _again(code - 259);
        final i = _lengthTable.read(bits);
        _length = _lengthBase[i] + 2;
        if (_lengthBits[i] > 0) _length += bits.read(_lengthBits[i]);
        _copy(_length, _d0);
      default:
        final i = code - 263;
        _push(_shortBase[i] + 1 + bits.read(_shortBits[i]));
        _copy(_length = 2, _d0);
    }
    return true;
  }

  void _addFilter(int Function() byte) {
    final flags = byte();
    final length = switch (flags & 7) {
      6 => byte() + 7,
      7 => byte() << 8 | byte(),
      final n => n + 1,
    };
    final code = Uint8List(length);
    for (var i = 0; i < length; i++) {
      code[i] = byte();
    }
    _filters.parse(code, flags, _at);
  }

  void _readPpmdHeader(_Bits bits) {
    final flags = bits.read(7);
    final memory = flags & 0x20 != 0 ? (bits.read(8) + 1) << 20 : 0;
    if (flags & 0x40 != 0) _escape = bits.read(8);
    final range = _range = PpmdRarRangeDecoder(bits.readByte);
    if (memory > 0) {
      var order = (flags & 0x1f) + 1;
      if (order > 16) order = 16 + (order - 16) * 3;
      _model = null; // so that two are never in memory
      final model = Ppmd7Model();
      if (order == 1 || !model.alloc(memory) || !range.init()) throw _damaged;
      model.init(order);
      if (flags & 0x40 != 0) model.initEsc = _escape;
      _model = model;
    } else if (_model == null || !range.init()) {
      throw _damaged;
    }
  }

  bool _ppmdStep(_Bits bits) {
    int next() => _model!.decodeSymbol(_range!);
    final byte = next();
    if (byte != _escape) {
      _literal(byte);
      return true;
    }
    switch (next()) {
      case 0:
        _readHeader(bits);
      case 2:
        _needsHeader = true;
        return false;
      case 3:
        _addFilter(next);
      case 4:
        final distance = (next() << 16 | next() << 8 | next()) + 2;
        _copy(next() + 32, distance);
      case 5:
        _copy(next() + 4, 1);
      default:
        _literal(_escape);
    }
    return true;
  }
}

/// RAR 5.
class _Rar5 extends _Decoder {
  _Rar5(super.window);

  static const _mainCodes = 306, _distanceCodes = 64, _lowCodes = 16;
  static const _lengthCodes = 44;

  final _lengths =
      Uint8List(_mainCodes + _distanceCodes + _lowCodes + _lengthCodes);
  final _main = _Codes(), _distance = _Codes(), _low = _Codes();
  final _lengthTable = _Codes();
  bool _hasTables = false;

  final _filters =
      <({int type, int start, int length, int channels})>[];

  @override
  void _decode(_Bits bits, bool more) {
    for (var last = false; !last;) {
      bits.align();
      bits.check();
      final flags = bits.read(8);
      final sizeBytes = ((flags >> 3) & 3) + 1;
      final sum = bits.read(8);
      if (sizeBytes == 4) throw _damaged;
      var size = 0, expected = 0x5a ^ flags;
      for (var i = 0; i < sizeBytes; i++) {
        final byte = bits.read(8);
        size |= byte << (8 * i);
        expected ^= byte;
      }
      if (sum != expected || size == 0) throw _damaged;
      final end = bits.pos + (size - 1) * 8 + (flags & 7) + 1;
      if (end > bits.end) throw _damaged;
      last = flags & 0x40 != 0;
      if (flags & 0x80 != 0) {
        _readLengths(bits, _lengths, add: false);
        var from = 0;
        _main.build(_lengths, from, _mainCodes);
        _distance.build(_lengths, from += _mainCodes, _distanceCodes);
        _low.build(_lengths, from += _distanceCodes, _lowCodes);
        _lengthTable.build(_lengths, from += _lowCodes, _lengthCodes);
        _hasTables = true;
      }
      if (!_hasTables) throw _damaged;
      while (bits.pos < end) {
        _step(bits);
      }
      if (bits.pos > end) throw _damaged;
    }
  }

  @pragma('vm:prefer-inline')
  void _step(_Bits bits) {
    final code = _main.read(bits);
    if (code < 256) {
      _literal(code);
    } else if (code >= 262) {
      _match(bits, _readLength(bits, code - 262));
    } else if (code >= 258) {
      _again(code - 258);
      _copy(_length = _readLength(bits, _lengthTable.read(bits)), _d0);
    } else if (code == 257) {
      if (_length > 0) _copy(_length, _d0);
    } else {
      _addFilter(bits);
    }
  }

  void _match(_Bits bits, int length) {
    final slot = _distance.read(bits);
    var distance = slot + 1;
    if (slot >= 4) {
      final extra = (slot >> 1) - 1;
      distance = ((2 | (slot & 1)) << extra) + 1;
      if (extra >= 4) {
        if (extra > 20) {
          distance += bits.read(extra - 20) << 20;
          distance += bits.read(16) << 4;
        } else if (extra > 4) {
          distance += bits.read(extra - 4) << 4;
        }
        distance += _low.read(bits);
      } else {
        distance += bits.read(extra);
      }
    }
    if (distance > 0x100) length++;
    if (distance > 0x2000) length++;
    if (distance > 0x40000) length++;
    _push(distance);
    _copy(_length = length, distance);
  }

  static int _readLength(_Bits bits, int slot) {
    if (slot < 8) return slot + 2;
    final extra = (slot >> 2) - 1;
    return ((4 | (slot & 3)) << extra) + bits.read(extra) + 2;
  }

  void _addFilter(_Bits bits) {
    int number() {
      final bytes = bits.read(2) + 1;
      var value = 0;
      for (var i = 0; i < bytes; i++) {
        value |= bits.read(8) << (8 * i);
      }
      return value;
    }

    final start = _at + number(), length = number(), type = bits.read(3);
    if (type > 3 || start + length > _size) throw _damaged;
    _filters.add((
      type: type,
      start: start,
      length: length,
      channels: type == 0 ? bits.read(5) + 1 : 0,
    ));
  }

  /// What the packer did to make data pack better, undone.
  @override
  void _filter() {
    for (final f in _filters) {
      final data = Uint8List.sublistView(_out, f.start, f.start + f.length);
      switch (f.type) {
        case 0:
          _delta(data, f.channels);
        case 3:
          _arm(data, f.start);
        default:
          _x86(data, f.start, jumps: f.type == 2);
      }
    }
    _filters.clear();
  }

  static void _delta(Uint8List data, int channels) {
    final from = Uint8List.fromList(data);
    var i = 0;
    for (var channel = 0; channel < channels; channel++) {
      var value = 0;
      for (var at = channel; at < data.length; at += channels) {
        value = (value - from[i++]) & 0xff;
        data[at] = value;
      }
    }
  }

  static void _x86(Uint8List data, int start, {required bool jumps}) {
    const size = 0x1000000;
    final view = ByteData.sublistView(data);
    for (var i = 0; i + 4 < data.length;) {
      final byte = data[i++];
      if (byte != 0xe8 && !(jumps && byte == 0xe9)) continue;
      final offset = (start + i) % size;
      final address = view.getInt32(i, Endian.little);
      if (address < 0) {
        if (address + offset >= 0) {
          view.setInt32(i, address + size, Endian.little);
        }
      } else if (address < size) {
        view.setInt32(i, address - offset, Endian.little);
      }
      i += 4;
    }
  }

  static void _arm(Uint8List data, int start) {
    for (var i = 0; i + 3 < data.length; i += 4) {
      if (data[i + 3] != 0xeb) continue;
      final value = (data[i] | data[i + 1] << 8 | data[i + 2] << 16) -
          (start + i) ~/ 4;
      data[i] = value;
      data[i + 1] = value >> 8;
      data[i + 2] = value >> 16;
    }
  }
}
