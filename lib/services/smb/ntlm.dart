import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Who signs in to a file server. [user] empty: as a guest.
class SmbLogin {
  final String user;
  final String password;
  final String domain;
  const SmbLogin({this.user = '', this.password = '', this.domain = ''});

  bool get isGuest => user.isEmpty;

  /// Never the password.
  @override
  String toString() => 'SmbLogin(${isGuest ? 'guest' : 'user'})';
}

/// One NTLMv2 sign-in (MS-NLMP): [negotiate] goes out, the server's challenge
/// comes back, [authenticate] answers it. The password itself is never sent.
class Ntlm {
  Ntlm(this.login, {Random? random, DateTime Function()? now})
      : _random = random ?? Random.secure(),
        _now = now ?? DateTime.now;

  final SmbLogin login;
  final Random _random;
  final DateTime Function() _now;

  static const _flags = 0x00000001 | // Unicode
      0x00000004 | // ask for the target
      0x00000010 | // sign
      0x00000200 | // NTLM
      0x00008000 | // always sign
      0x00080000 | // extended session security
      0x00800000 | // target info
      0x20000000 | // 128 bit
      0x40000000; // a session key of our own

  /// What signs the session's messages, once [authenticate] ran.
  late final Uint8List sessionKey;

  late final Uint8List negotiate = () {
    final b = Uint8List(32);
    b.setAll(0, _signature);
    ByteData.sublistView(b)
      ..setUint32(8, 1, Endian.little)
      ..setUint32(12, _flags, Endian.little);
    return b;
  }();

  static final _signature = ascii.encode('NTLMSSP\u0000');

  Uint8List _bytes(int n) =>
      Uint8List.fromList([for (var i = 0; i < n; i++) _random.nextInt(256)]);

  /// The NTLM message inside [token], whatever it is wrapped in.
  static Uint8List? _find(Uint8List token) {
    for (var i = 0; i + 32 <= token.length; i++) {
      var j = 0;
      while (j < 8 && token[i + j] == _signature[j]) {
        j++;
      }
      if (j == 8) return Uint8List.sublistView(token, i);
    }
    return null;
  }

  /// The answer to the server's [token]. Throws [FormatException] when there
  /// is no challenge in it.
  Uint8List authenticate(Uint8List token) {
    final challenge = _find(token);
    if (challenge == null || challenge.length < 48) {
      throw const FormatException('no NTLM challenge');
    }
    final d = ByteData.sublistView(challenge);
    if (d.getUint32(8, Endian.little) != 2) {
      throw const FormatException('not a challenge');
    }
    final infoLength = d.getUint16(40, Endian.little);
    final infoAt = d.getUint32(44, Endian.little);
    if (infoAt + infoLength > challenge.length) {
      throw const FormatException('bad challenge');
    }
    // The message ends where its last field does: what wraps it can go on.
    final nameEnd =
        d.getUint16(12, Endian.little) + d.getUint32(16, Endian.little);
    final whole = Uint8List.sublistView(
        challenge, 0, min(challenge.length, max(nameEnd, infoAt + infoLength)));
    final serverChallenge = Uint8List.sublistView(challenge, 24, 32);

    // The server's facts about itself, and its clock when it says it.
    final info = BytesBuilder();
    Uint8List? stamp;
    for (var at = infoAt; at + 4 <= infoAt + infoLength;) {
      final id = d.getUint16(at, Endian.little);
      final length = d.getUint16(at + 2, Endian.little);
      if (id == 0 || at + 4 + length > infoAt + infoLength) break;
      if (id == 7 && length == 8) {
        stamp = Uint8List.sublistView(challenge, at + 4, at + 12);
      }
      if (id != 6) {
        info.add(Uint8List.sublistView(challenge, at, at + 4 + length));
      }
      at += 4 + length;
    }
    // A server that says its time wants the three messages signed together.
    final signed = stamp != null;
    if (signed) info.add(const [6, 0, 4, 0, 2, 0, 0, 0]);
    info.add(const [0, 0, 0, 0]);

    final user = login.isGuest ? 'guest' : login.user;
    final key = _hmacMd5(
        md4(_utf16(login.password)), _utf16(user.toUpperCase() + login.domain));
    final mine = _bytes(8);
    final temp = (BytesBuilder()
          ..add(const [1, 1, 0, 0, 0, 0, 0, 0])
          ..add(stamp ?? _fileTime(_now()))
          ..add(mine)
          ..add(const [0, 0, 0, 0])
          ..add(info.takeBytes())
          ..add(const [0, 0, 0, 0]))
        .takeBytes();
    final proof = _hmacMd5(key, [...serverChallenge, ...temp]);
    final lm = signed
        ? Uint8List(24)
        : Uint8List.fromList(
            [..._hmacMd5(key, [...serverChallenge, ...mine]), ...mine]);
    sessionKey = _bytes(16);
    final sealed = rc4(_hmacMd5(key, proof), sessionKey);

    const header = 88;
    final fields = [
      lm,
      Uint8List.fromList([...proof, ...temp]),
      _utf16(login.domain),
      _utf16(user),
      Uint8List(0),
      sealed,
    ];
    final out =
        Uint8List(header + fields.fold<int>(0, (n, f) => n + f.length));
    out.setAll(0, _signature);
    final o = ByteData.sublistView(out)
      ..setUint32(8, 3, Endian.little)
      ..setUint32(60, _flags & d.getUint32(20, Endian.little), Endian.little);
    var at = header;
    for (final (i, f) in fields.indexed) {
      o
        ..setUint16(12 + i * 8, f.length, Endian.little)
        ..setUint16(14 + i * 8, f.length, Endian.little)
        ..setUint32(16 + i * 8, at, Endian.little);
      out.setAll(at, f);
      at += f.length;
    }
    if (signed) {
      out.setAll(72, _hmacMd5(sessionKey, [...negotiate, ...whole, ...out]));
    }
    return out;
  }

  /// The session's first signature, over [message] (MS-NLMP 3.4.4.2).
  Uint8List seal(Uint8List message) {
    Uint8List made(String use) => Uint8List.fromList(md5.convert([
          ...sessionKey,
          ...ascii.encode('session key to client-to-server $use key magic '
              'constant\u0000'),
        ]).bytes);
    final mac = _hmacMd5(made('signing'), [0, 0, 0, 0, ...message]);
    return Uint8List.fromList([
      1, 0, 0, 0,
      ...rc4(made('sealing'), mac.sublist(0, 8)),
      0, 0, 0, 0, //
    ]);
  }

  static Uint8List _hmacMd5(List<int> key, List<int> data) =>
      Uint8List.fromList(Hmac(md5, key).convert(data).bytes);

  static Uint8List _fileTime(DateTime t) => Uint8List(8)
    ..buffer.asByteData().setUint64(0,
        (t.microsecondsSinceEpoch + 11644473600000000) * 10, Endian.little);
}

Uint8List _utf16(String s) => utf16le(s);

/// [s] as Windows writes text.
Uint8List utf16le(String s) {
  final out = Uint8List(s.length * 2);
  final d = ByteData.sublistView(out);
  for (var i = 0; i < s.length; i++) {
    d.setUint16(i * 2, s.codeUnitAt(i), Endian.little);
  }
  return out;
}

String fromUtf16le(Uint8List b) {
  final d = ByteData.sublistView(b);
  return String.fromCharCodes([
    for (var i = 0; i + 1 < b.length; i += 2) d.getUint16(i, Endian.little),
  ]);
}

/// A sign-in message in the envelope SMB wants (SPNEGO). [seal] is for the
/// second one: it proves nobody took a better way to sign in off the first
/// one's list ([Ntlm.seal]).
Uint8List spnego(Uint8List ntlm, {Uint8List Function(Uint8List list)? seal}) {
  List<int> tlv(int tag, List<int> body) => [
        tag,
        if (body.length < 0x80)
          body.length
        else ...[0x82, body.length >> 8, body.length & 0xff],
        ...body,
      ];
  const ntlmId = [0x06, 10, 0x2b, 6, 1, 4, 1, 0x82, 0x37, 2, 2, 10];
  final ways = Uint8List.fromList(tlv(0x30, ntlmId));
  if (seal != null) {
    return Uint8List.fromList(tlv(
        0xa1,
        tlv(0x30, [
          ...tlv(0xa2, tlv(0x04, ntlm)),
          ...tlv(0xa3, tlv(0x04, seal(ways))),
        ])));
  }
  const spnegoId = [0x06, 6, 0x2b, 6, 1, 5, 5, 2];
  return Uint8List.fromList(tlv(0x60, [
    ...spnegoId,
    ...tlv(
        0xa0,
        tlv(0x30, [
          ...tlv(0xa0, ways),
          ...tlv(0xa2, tlv(0x04, ntlm)),
        ])),
  ]));
}

/// MD4 (RFC 1320). Old and broken as a hash; NTLM is defined with it, and
/// `package:crypto` leaves it out.
Uint8List md4(List<int> data) {
  final padded = Uint8List(((data.length + 8) ~/ 64 + 1) * 64)
    ..setAll(0, data)
    ..[data.length] = 0x80;
  final d = ByteData.sublistView(padded)
    ..setUint64(padded.length - 8, data.length * 8, Endian.little);
  const m = 0xffffffff;
  int rol(int x, int n) => ((x << n) | ((x & m) >> (32 - n))) & m;
  var a = 0x67452301, b = 0xefcdab89, c = 0x98badcfe, e = 0x10325476;
  const orders = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
    [0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15],
    [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15],
  ];
  const turns = [
    [3, 7, 11, 19],
    [3, 5, 9, 13],
    [3, 9, 11, 15],
  ];
  const adds = [0, 0x5a827999, 0x6ed9eba1];
  for (var at = 0; at < padded.length; at += 64) {
    final (a0, b0, c0, e0) = (a, b, c, e);
    for (var r = 0; r < 3; r++) {
      for (var i = 0; i < 16; i++) {
        final f = switch (r) {
          0 => (b & c) | (~b & m & e),
          1 => (b & c) | (b & e) | (c & e),
          _ => b ^ c ^ e,
        };
        final x = d.getUint32(at + orders[r][i] * 4, Endian.little);
        final t = rol((a + f + x + adds[r]) & m, turns[r][i % 4]);
        (a, e, c, b) = (e, c, b, t);
      }
    }
    a = (a + a0) & m;
    b = (b + b0) & m;
    c = (c + c0) & m;
    e = (e + e0) & m;
  }
  final out = Uint8List(16);
  ByteData.sublistView(out)
    ..setUint32(0, a, Endian.little)
    ..setUint32(4, b, Endian.little)
    ..setUint32(8, c, Endian.little)
    ..setUint32(12, e, Endian.little);
  return out;
}

/// RC4, which NTLM wraps its session key in.
Uint8List rc4(List<int> key, List<int> data) {
  final s = [for (var i = 0; i < 256; i++) i];
  void swap(int i, int j) {
    final t = s[i];
    s[i] = s[j];
    s[j] = t;
  }

  for (var i = 0, j = 0; i < 256; i++) {
    j = (j + s[i] + key[i % key.length]) & 255;
    swap(i, j);
  }
  final out = Uint8List(data.length);
  for (var n = 0, i = 0, j = 0; n < data.length; n++) {
    i = (i + 1) & 255;
    j = (j + s[i]) & 255;
    swap(i, j);
    out[n] = data[n] ^ s[(s[i] + s[j]) & 255];
  }
  return out;
}
