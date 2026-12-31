import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'ntlm.dart';
import 'share_list.dart';

/// Why a file server didn't do what was asked. [login]: it doesn't take the
/// name or password. [denied]: signed in, but this isn't theirs to see.
/// [gone]: no such share, folder or file. [lost]: no answer, or the connection
/// ended; a new one may work. [unsupported]: it wants what this client
/// doesn't do.
enum SmbProblem { login, denied, gone, lost, unsupported, other }

class SmbException implements Exception {
  final SmbProblem problem;

  /// For the log.
  final String detail;
  const SmbException(this.problem, [this.detail = '']);

  factory SmbException.status(int status, String doing) => SmbException(
      switch (status) {
        0xC000006D || // logon failure
        0xC000006E || // account restriction
        0xC000006F ||
        0xC0000070 ||
        0xC0000071 || // password expired
        0xC0000072 || // disabled
        0xC0000064 || // no such user
        0xC000006A || // wrong password
        0xC000015B || // logon type not granted
        0xC0000193 ||
        0xC0000224 ||
        0xC0000234 => // locked out
          SmbProblem.login,
        0xC0000022 || 0xC00000CA => SmbProblem.denied,
        0xC000000F ||
        0xC0000033 ||
        0xC0000034 ||
        0xC000003A ||
        0xC0000056 ||
        0xC00000CC ||
        0xC0000103 =>
          SmbProblem.gone,
        0xC00000C9 || // the share was closed under us
        0xC0000203 || // so was the session
        0xC000035C || // or it ran out
        0xC000020C ||
        0xC000020D =>
          SmbProblem.lost,
        0xC00000BB => SmbProblem.unsupported,
        _ => SmbProblem.other,
      },
      '$doing 0x${status.toRadixString(16)}');

  @override
  String toString() => 'SmbException(${problem.name}, $detail)';
}

/// A file or folder in a listing.
typedef SmbEntry = ({
  String name,
  bool isFolder,

  /// A folder that leads somewhere else: following it can go round for ever.
  bool isLink,
  int size,
  DateTime modified,
});

typedef SmbFile = ({Uint8List handle, int tree, int size});

/// A connection to one file server, read only: the shared folders of a Mac, a
/// PC or a NAS. SMB 2.0.2 and 2.1 with NTLMv2, every message signed.
///
/// ponytail: no SMB 3, so a server that insists on encryption says no. Add
/// AES-CMAC and AES-CCM here if people have such servers.
///
/// Written for this app, from Microsoft's published MS-SMB2, MS-NLMP and
/// MS-SRVS, because the packages there are carry an LGPL library or stopped.
class SmbClient {
  SmbClient._(this._socket, this.host);

  final Socket _socket;
  final String host;

  static const chunk = 65536;
  static const _maxFrame = 1024 * 1024;

  /// Messages under way at once: enough to keep a home network busy.
  static const _ahead = 16;
  static const _patience = Duration(seconds: 20);

  static final _random = Random.secure();

  bool _closed = false;
  bool get isClosed => _closed;

  int _message = 0;
  int _session = 0;
  Uint8List? _key;
  final _trees = <String, Future<int>>{};
  final _waiting = <int, Completer<Uint8List>>{};

  /// How many requests the server still lets us send.
  int _credits = 1;
  final _queue = Queue<Completer<void>>();

  static Future<SmbClient> connect(String host, SmbLogin login,
      {int port = 445, Duration timeout = const Duration(seconds: 10)}) async {
    final Socket socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
    } catch (e) {
      throw SmbException(SmbProblem.lost, 'connect ${e.runtimeType}');
    }
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Slower, not wrong.
    }
    final client = SmbClient._(socket, host);
    client._listen();
    try {
      await client._negotiate();
      await client._signIn(login);
      return client;
    } catch (_) {
      client.close();
      rethrow;
    }
  }

  void close([SmbException? why]) {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
    final e = why ?? const SmbException(SmbProblem.lost, 'closed');
    final waiting = [..._waiting.values];
    _waiting.clear();
    for (final c in waiting) {
      c.completeError(e);
    }
    while (_queue.isNotEmpty) {
      _queue.removeFirst().completeError(e);
    }
  }

  // ---- What the app asks ----

  /// The names of the shared folders. Not printers, nor the hidden ones
  /// Windows makes ("C$").
  Future<List<String>> shares() async {
    final pipe = await _create(await _tree(r'IPC$'), 'srvsvc',
        access: 0x0012019F, options: 0);
    try {
      return await listShares(host, (message) => _transceive(pipe, message));
    } on FormatException catch (e) {
      throw SmbException(SmbProblem.other, 'shares: ${e.message}');
    } finally {
      _close(pipe);
    }
  }

  /// What is directly in [path] ("Comics/Saga", empty for the top) of [share].
  Future<List<SmbEntry>> list(String share, String path) async {
    final dir =
        await _create(await _tree(share), path, access: 0x81, options: 1);
    try {
      final out = <SmbEntry>[];
      final pattern = utf16le('*');
      while (true) {
        final r = await _send(
            14,
            (Uint8List(32 + pattern.length)
              ..buffer.asByteData().setUint16(0, 33, Endian.little)
              ..[2] = 37 // names, sizes, times and attributes
              ..setAll(8, dir.handle)
              ..buffer.asByteData().setUint16(24, 96, Endian.little)
              ..buffer.asByteData().setUint16(26, pattern.length, Endian.little)
              ..buffer.asByteData().setUint32(28, chunk, Endian.little)
              ..setAll(32, pattern)),
            tree: dir.tree,
            fine: const {0x80000006, 0xC000000F});
        if (_status(r) != 0) return out;
        final d = ByteData.sublistView(r);
        out.addAll(_entries(_part(r, d.getUint16(66, Endian.little),
            d.getUint32(68, Endian.little))));
      }
    } finally {
      _close(dir);
    }
  }

  Future<SmbFile> open(String share, String path) async =>
      _create(await _tree(share), path, access: 0x81, options: 0x40);

  void closeFile(SmbFile file) => _close(file);

  /// [length] bytes of [file] from [start]; fewer at its end.
  Future<Uint8List> read(SmbFile file, int start, int length) async {
    final end = min(file.size, start + length);
    if (start >= end) return Uint8List(0);
    final out = Uint8List(end - start);
    var next = start;
    int? short;
    Future<void> worker() async {
      while (next < end && short == null) {
        final at = next;
        final want = min(chunk, end - at);
        next += want;
        var got = 0;
        while (got < want) {
          final part = await _read(file, at + got, want - got);
          if (part.isEmpty) {
            // It got shorter since it was opened.
            short = min(short ?? end, at + got);
            return;
          }
          out.setAll(at + got - start, part);
          got += part.length;
        }
      }
    }

    await Future.wait([for (var i = 0; i < _ahead; i++) worker()],
        eagerError: true);
    return short == null
        ? out
        : Uint8List.sublistView(out, 0, max(0, short! - start));
  }

  /// Asks for nothing, to see whether the server is still there.
  Future<void> echo() => _send(13, Uint8List.fromList([4, 0, 0, 0]));

  // ---- Commands ----

  Future<void> _negotiate() async {
    final body = Uint8List(40);
    final d = ByteData.sublistView(body)
      ..setUint16(0, 36, Endian.little)
      ..setUint16(2, 2, Endian.little)
      ..setUint16(4, 1, Endian.little) // can sign
      ..setUint16(36, 0x0202, Endian.little)
      ..setUint16(38, 0x0210, Endian.little);
    for (var i = 12; i < 28; i++) {
      d.setUint8(i, _random.nextInt(256));
    }
    final r = await _send(0, body);
    final dialect = ByteData.sublistView(r).getUint16(68, Endian.little);
    if (dialect != 0x0202 && dialect != 0x0210) {
      throw SmbException(SmbProblem.unsupported, 'dialect $dialect');
    }
  }

  Future<void> _signIn(SmbLogin login) async {
    final ntlm = Ntlm(login);
    var r = await _setup(spnego(ntlm.negotiate));
    if (_status(r) != 0xC0000016) {
      throw const SmbException(SmbProblem.other, 'no challenge');
    }
    _session = ByteData.sublistView(r).getUint64(40, Endian.little);
    final d = ByteData.sublistView(r);
    final Uint8List answer;
    try {
      answer = ntlm.authenticate(_part(
          r, d.getUint16(68, Endian.little), d.getUint16(70, Endian.little)));
    } on FormatException catch (e) {
      // Kerberos only, or none of ours.
      throw SmbException(SmbProblem.unsupported, e.message);
    }
    r = await _setup(spnego(answer, seal: ntlm.seal));
    final status = _status(r);
    if (status != 0) throw SmbException.status(status, 'sign in');
    final flags = ByteData.sublistView(r).getUint16(66, Endian.little);
    if (flags & 4 != 0) {
      throw const SmbException(SmbProblem.unsupported, 'encryption');
    }
    if (flags & 3 != 0) {
      // Many servers make a guest of a name they don't know.
      if (!login.isGuest) {
        throw const SmbException(SmbProblem.login, 'taken for a guest');
      }
      return; // Nobody to sign as.
    }
    _key = ntlm.sessionKey;
    _check(r);
  }

  Future<Uint8List> _setup(Uint8List token) {
    final body = Uint8List(24 + token.length)..setAll(24, token);
    ByteData.sublistView(body)
      ..setUint16(0, 25, Endian.little)
      ..setUint8(3, 1)
      ..setUint16(12, 88, Endian.little)
      ..setUint16(14, token.length, Endian.little);
    return _send(1, body, anyStatus: true);
  }

  Future<int> _tree(String share) {
    final key = share.toLowerCase();
    final known = _trees[key];
    if (known != null) return known;
    final tree = () async {
      final path = utf16le('\\\\$host\\$share');
      final body = Uint8List(8 + path.length)..setAll(8, path);
      ByteData.sublistView(body)
        ..setUint16(0, 9, Endian.little)
        ..setUint16(4, 72, Endian.little)
        ..setUint16(6, path.length, Endian.little);
      final r = await _send(3, body);
      return ByteData.sublistView(r).getUint32(36, Endian.little);
    }();
    _trees[key] = tree;
    tree.then((_) {}, onError: (_) {
      _trees.remove(key);
    });
    return tree;
  }

  Future<SmbFile> _create(int tree, String path,
      {required int access, required int options}) async {
    final name = utf16le(path.replaceAll('/', r'\'));
    final body = Uint8List(56 + max(1, name.length))..setAll(56, name);
    ByteData.sublistView(body)
      ..setUint16(0, 57, Endian.little)
      ..setUint32(4, 2, Endian.little) // act as the person
      ..setUint32(24, access, Endian.little)
      ..setUint32(32, 7, Endian.little) // others may do as they like with it
      ..setUint32(36, 1, Endian.little) // only if it is there
      ..setUint32(40, options, Endian.little)
      ..setUint16(44, 120, Endian.little)
      ..setUint16(46, name.length, Endian.little);
    final r = await _send(5, body, tree: tree);
    if (r.length < 144) throw const SmbException(SmbProblem.other, 'open');
    return (
      handle: Uint8List.fromList(Uint8List.sublistView(r, 128, 144)),
      tree: tree,
      size: ByteData.sublistView(r).getUint64(112, Endian.little),
    );
  }

  /// Nothing waits for it, and nothing is lost when it fails.
  void _close(SmbFile f) {
    if (_closed) return;
    _send(
            6,
            Uint8List(24)
              ..[0] = 24
              ..setAll(8, f.handle),
            tree: f.tree)
        .ignore();
  }

  Future<Uint8List> _read(SmbFile f, int at, int length) async {
    final body = Uint8List(49)
      ..[0] = 49
      ..[2] = 0x50
      ..setAll(16, f.handle);
    ByteData.sublistView(body)
      ..setUint32(4, length, Endian.little)
      ..setUint64(8, at, Endian.little);
    final r = await _send(8, body,
        tree: f.tree, fine: const {0xC0000011, 0x80000005});
    if (_status(r) == 0xC0000011) return Uint8List(0); // past the end
    final got = _part(r, r[66], ByteData.sublistView(r).getUint32(68, Endian.little));
    if (got.length > length) {
      throw const SmbException(SmbProblem.other, 'read too much');
    }
    return got;
  }

  /// One question and its answer through a named pipe.
  Future<Uint8List> _transceive(SmbFile pipe, Uint8List message) async {
    final body = Uint8List(56 + message.length)
      ..[0] = 57
      ..setAll(8, pipe.handle)
      ..setAll(56, message);
    ByteData.sublistView(body)
      ..setUint32(4, 0x0011C017, Endian.little)
      ..setUint32(24, 120, Endian.little)
      ..setUint32(28, message.length, Endian.little)
      ..setUint32(44, chunk, Endian.little)
      ..setUint32(48, 1, Endian.little);
    final r = await _send(11, body, tree: pipe.tree, fine: const {0x80000005});
    final d = ByteData.sublistView(r);
    final out = BytesBuilder()
      ..add(_part(
          r, d.getUint32(96, Endian.little), d.getUint32(100, Endian.little)));
    // A long answer comes in pieces.
    while (!isWholeAnswer(out.toBytes())) {
      final more = await _read(pipe, 0, chunk);
      if (more.isEmpty || out.length > _maxFrame) {
        throw const SmbException(SmbProblem.other, 'pipe');
      }
      out.add(more);
    }
    return out.takeBytes();
  }

  // ---- Messages ----

  static int _status(Uint8List r) =>
      ByteData.sublistView(r).getUint32(8, Endian.little);

  static Uint8List _part(Uint8List r, int at, int length) {
    if (length == 0) return Uint8List(0);
    if (at < 64 || at + length > r.length) {
      throw const SmbException(SmbProblem.other, 'bad message');
    }
    return Uint8List.sublistView(r, at, at + length);
  }

  /// Sends one request and gives its answer. A status that is not 0 and not in
  /// [fine] is thrown.
  Future<Uint8List> _send(int command, Uint8List body,
      {int tree = 0,
      Set<int> fine = const {},
      bool anyStatus = false}) async {
    if (_closed) throw const SmbException(SmbProblem.lost, 'closed');
    if (_credits > 0) {
      _credits--;
    } else {
      final turn = Completer<void>();
      _queue.add(turn);
      await turn.future;
    }
    final id = _message++;
    final message = Uint8List(68 + body.length)..setAll(68, body);
    final smb = Uint8List.sublistView(message, 4);
    ByteData.sublistView(message).setUint32(0, smb.length); // big endian
    smb.setAll(0, const [0xfe, 0x53, 0x4d, 0x42, 64]);
    ByteData.sublistView(smb)
      ..setUint16(12, command, Endian.little)
      ..setUint16(14, 32, Endian.little) // room for more, please
      ..setUint64(24, id, Endian.little)
      ..setUint32(36, tree, Endian.little)
      ..setUint64(40, _session, Endian.little);
    final key = _key;
    if (key != null) {
      smb[16] |= 8;
      smb.setAll(48, _sign(key, smb));
    }
    final answer = _waiting[id] = Completer<Uint8List>();
    _socket.add(message);
    final Uint8List r;
    try {
      r = await answer.future.timeout(_patience);
    } on TimeoutException {
      // Asleep, or gone from the network. What else waits won't come either.
      const e = SmbException(SmbProblem.lost, 'no answer');
      close(e);
      throw e;
    }
    if (key != null) _check(r);
    final status = _status(r);
    if (status != 0 && !anyStatus && !fine.contains(status)) {
      throw SmbException.status(status, 'command $command');
    }
    // Every answer but an echo's says something after its header.
    if (r.length < (command == 11 ? 112 : command == 13 ? 68 : 72)) {
      throw const SmbException(SmbProblem.other, 'short');
    }
    return r;
  }

  static List<int> _sign(Uint8List key, Uint8List smb) =>
      Hmac(sha256, key).convert(smb).bytes.sublist(0, 16);

  /// Whether the server really wrote [r]: anybody on the network could have.
  void _check(Uint8List r) {
    final said = Uint8List.fromList(Uint8List.sublistView(r, 48, 64));
    r.fillRange(48, 64, 0);
    final right = _sign(_key!, r);
    var off = r[16] & 8 == 0 ? 1 : 0;
    for (var i = 0; i < 16; i++) {
      off |= said[i] ^ right[i];
    }
    if (off == 0) return;
    // A session the server forgot is answered without a signature.
    final e = SmbException(
        _status(r) == 0xC0000203 ? SmbProblem.lost : SmbProblem.other,
        'signature');
    close(e);
    throw e;
  }

  void _listen() {
    final head = Uint8List(4);
    var headed = 0;
    Uint8List? frame;
    var filled = 0;
    _socket.listen((data) {
      var at = 0;
      while (at < data.length && !_closed) {
        final into = frame;
        if (into == null) {
          head[headed++] = data[at++];
          if (headed < 4) continue;
          headed = 0;
          final length = ByteData.sublistView(head).getUint32(0);
          if (length < 64 || length > _maxFrame) {
            return close(
                const SmbException(SmbProblem.other, 'not a file server'));
          }
          frame = Uint8List(length);
          filled = 0;
          continue;
        }
        final n = min(data.length - at, into.length - filled);
        into.setRange(filled, filled + n, data, at);
        at += n;
        filled += n;
        if (filled == into.length) {
          frame = null;
          _got(into);
        }
      }
    },
        onError: (Object e) => close(
            SmbException(SmbProblem.lost, 'socket ${e.runtimeType}')),
        onDone: () =>
            close(const SmbException(SmbProblem.lost, 'closed by server')));
    // A write to a dead socket fails here; the listener says the rest.
    _socket.done.then((_) {}, onError: (_) {
      close(const SmbException(SmbProblem.lost, 'write'));
    });
  }

  void _got(Uint8List r) {
    if (r[0] != 0xfe || r[1] != 0x53 || r[2] != 0x4d || r[3] != 0x42) {
      return close(const SmbException(SmbProblem.unsupported, 'not SMB 2'));
    }
    final d = ByteData.sublistView(r);
    _credits += d.getUint16(14, Endian.little);
    while (_credits > 0 && _queue.isNotEmpty) {
      _credits--;
      _queue.removeFirst().complete();
    }
    // "Working on it": the answer comes under the same number.
    if (_status(r) == 0x00000103) return;
    _waiting.remove(d.getUint64(24, Endian.little))?.complete(r);
  }

  static List<SmbEntry> _entries(Uint8List b) {
    final d = ByteData.sublistView(b);
    final out = <SmbEntry>[];
    var at = 0;
    while (true) {
      if (at + 104 > b.length) {
        throw const SmbException(SmbProblem.other, 'bad listing');
      }
      final next = d.getUint32(at, Endian.little);
      final attributes = d.getUint32(at + 56, Endian.little);
      final nameLength = d.getUint32(at + 60, Endian.little);
      if (at + 104 + nameLength > b.length) {
        throw const SmbException(SmbProblem.other, 'bad listing');
      }
      final name = fromUtf16le(
          Uint8List.sublistView(b, at + 104, at + 104 + nameLength));
      if (name != '.' && name != '..') {
        final folder = attributes & 0x10 != 0;
        final tag = d.getUint32(at + 64, Endian.little);
        out.add((
          name: name,
          isFolder: folder,
          isLink: attributes & 0x400 != 0 &&
              (tag == 0xA0000003 || tag == 0xA000000C),
          size: d.getUint64(at + 40, Endian.little),
          modified: DateTime.fromMicrosecondsSinceEpoch(
              d.getInt64(at + 24, Endian.little) ~/ 10 - 11644473600000000,
              isUtc: true),
        ));
      }
      if (next == 0) return out;
      at += next;
    }
  }
}
