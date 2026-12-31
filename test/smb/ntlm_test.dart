import 'dart:convert';
import 'dart:typed_data';

import 'package:comic_reader_app/services/smb/ntlm.dart';
import 'package:flutter_test/flutter_test.dart';

String _hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('MD4, from RFC 1320', () {
    expect(_hex(md4([])), '31d6cfe0d16ae931b73c59d7e0c089c0');
    expect(_hex(md4(ascii.encode('abc'))), 'a448017aaf21d8525fc10ae87aa6729d');
    expect(
      _hex(md4(ascii.encode(
          '12345678901234567890123456789012345678901234567890123456789012345678901234567890'))),
      'e33b4ddc9c38f2199c3e7b164fcc0536',
    );
    // Around the padding's edge.
    for (var n = 54; n < 66; n++) {
      expect(md4(Uint8List(n)), hasLength(16));
    }
    // The password hash of MS-NLMP 4.2.2.1.1.
    expect(_hex(md4(utf16le('Password'))), 'a4f49c406510bdcab6824ee7c30fd852');
  });

  test('RC4', () {
    expect(_hex(rc4(ascii.encode('Key'), ascii.encode('Plaintext'))),
        'bbf316e8d940af0ad3');
  });

  test('a token with no challenge in it is refused', () {
    for (final bad in [Uint8List(0), Uint8List(200)]) {
      expect(() => Ntlm(const SmbLogin()).authenticate(bad),
          throwsFormatException);
    }
  });

  test('a login never prints its password', () {
    expect('${const SmbLogin(user: 'ryan', password: 'secret')}',
        isNot(contains('secret')));
  });
}
