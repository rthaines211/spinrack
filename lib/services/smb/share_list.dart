import 'dart:typed_data';

import 'ntlm.dart' show fromUtf16le, utf16le;

/// Asks a file server which folders it shares: NetrShareEnum (MS-SRVS) over
/// DCE/RPC. [ask] sends one message through the `srvsvc` pipe and gives the
/// whole answer. Throws [FormatException] for an answer that isn't one.
Future<List<String>> listShares(
    String host, Future<Uint8List> Function(Uint8List message) ask) async {
  final hello = await ask(_bind());
  if (hello.length < 24 || hello[2] != 12) {
    throw const FormatException('bind refused');
  }
  return _shares(_stub(await ask(_enumerate(host))));
}

/// Whether [b] holds every fragment of an answer.
bool isWholeAnswer(Uint8List b) {
  var at = 0;
  while (at + 16 <= b.length) {
    final length = ByteData.sublistView(b).getUint16(at + 8, Endian.little);
    if (length < 16) throw const FormatException('bad fragment');
    if (at + length > b.length) return false;
    if (b[at + 3] & 2 != 0) return true; // the last one
    at += length;
  }
  return false;
}

class _Writer {
  final _out = BytesBuilder();
  void u8(int v) => _out.addByte(v);
  void u16(int v) => _out.add([v & 255, v >> 8 & 255]);
  void u32(int v) {
    u16(v & 0xffff);
    u16(v >> 16 & 0xffff);
  }

  void bytes(List<int> b) => _out.add(b);
  void align() {
    while (_out.length % 4 != 0) {
      _out.addByte(0);
    }
  }

  Uint8List take() => _out.takeBytes();
}

Uint8List _message(int type, int call, List<int> body) => (_Writer()
      ..bytes([5, 0, type, 3, 0x10, 0, 0, 0])
      ..u16(16 + body.length)
      ..u16(0)
      ..u32(call)
      ..bytes(body))
    .take();

Uint8List _bind() => _message(
    11,
    1,
    (_Writer()
          ..u16(4280)
          ..u16(4280)
          ..u32(0)
          ..u32(1) // one interface
          ..u16(0)
          ..u16(1) // written one way
          // srvsvc 4b324fc8-1670-01d3-1278-5a47bf6ee188, version 3
          ..bytes(const [0xc8, 0x4f, 0x32, 0x4b, 0x70, 0x16, 0xd3, 0x01])
          ..bytes(const [0x12, 0x78, 0x5a, 0x47, 0xbf, 0x6e, 0xe1, 0x88])
          ..u32(3)
          // NDR 8a885d04-1ceb-11c9-9fe8-08002b104860, version 2
          ..bytes(const [0x04, 0x5d, 0x88, 0x8a, 0xeb, 0x1c, 0xc9, 0x11])
          ..bytes(const [0x9f, 0xe8, 0x08, 0x00, 0x2b, 0x10, 0x48, 0x60])
          ..u32(2))
        .take());

Uint8List _enumerate(String host) {
  final name = '\\\\$host\u0000';
  final stub = (_Writer()
        ..u32(0x20000)
        ..u32(name.length)
        ..u32(0)
        ..u32(name.length)
        ..bytes(utf16le(name))
        ..align()
        ..u32(1) // names, kinds and remarks
        ..u32(1)
        ..u32(0x20004)
        ..u32(0)
        ..u32(0)
        ..u32(0xffffffff)
        ..u32(0))
      .take();
  return _message(
      0,
      2,
      (_Writer()
            ..u32(stub.length)
            ..u16(0)
            ..u16(15)
            ..bytes(stub))
          .take());
}

/// What an answer says, its fragments put together.
Uint8List _stub(Uint8List b) {
  final out = BytesBuilder();
  for (var at = 0; at + 24 <= b.length;) {
    if (b[at + 2] != 2) throw FormatException('answer ${b[at + 2]}');
    final length = ByteData.sublistView(b).getUint16(at + 8, Endian.little);
    if (length < 24 || at + length > b.length) {
      throw const FormatException('bad fragment');
    }
    out.add(Uint8List.sublistView(b, at + 24, at + length));
    at += length;
  }
  return out.takeBytes();
}

List<String> _shares(Uint8List b) {
  final d = ByteData.sublistView(b);
  var at = 8;
  int u32() {
    if (at + 4 > b.length) throw const FormatException('cut short');
    at += 4;
    return d.getUint32(at - 4, Endian.little);
  }

  String text() {
    u32();
    u32();
    final length = u32();
    if (length > 4096 || at + length * 2 > b.length) {
      throw const FormatException('bad name');
    }
    final s = fromUtf16le(Uint8List.sublistView(b, at, at + length * 2));
    at = (at + length * 2 + 3) & ~3;
    return s.replaceAll('\u0000', '');
  }

  if (u32() == 0) {
    throw FormatException(
        'refused ${b.length >= 4 ? d.getUint32(b.length - 4, Endian.little) : ''}');
  }
  final count = u32();
  if (u32() == 0 || count == 0) return const [];
  u32();
  if (count > 10000) throw const FormatException('too many');
  final kinds = <(bool, int, bool)>[];
  for (var i = 0; i < count; i++) {
    kinds.add((u32() != 0, u32(), u32() != 0));
  }
  final out = <String>[];
  for (final (named, kind, remarked) in kinds) {
    final name = named ? text() : '';
    if (remarked) text();
    // Kind 0 is a folder; the top bit is Windows' own hidden ones.
    if (kind == 0 && name.isNotEmpty && !name.endsWith(r'$')) out.add(name);
  }
  return out;
}
