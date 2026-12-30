import 'dart:convert';

import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:comic_reader_app/services/cloud/dropbox_drive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fake_dropbox.dart';

class _Drive extends DropboxDrive {
  _Drive(FakeDropbox box, MemoryTokens tokens)
      : super(appKey: 'key123', sourceId: 's1', client: box, tokens: tokens);
  final paused = <Duration>[];
  @override
  Future<void> pause(Duration d) async => paused.add(d);
}

Matcher problem(CloudProblem p) =>
    throwsA(isA<CloudException>().having((e) => e.problem, 'problem', p));

void expectRead(({List<int> bytes, int total}) got, Object bytes, int total) {
  expect(got.bytes, bytes);
  expect(got.total, total);
}

void main() {
  late FakeDropbox box;
  late MemoryTokens tokens;
  setUp(() {
    box = FakeDropbox();
    tokens = MemoryTokens();
  });

  Future<_Drive> signedIn() async {
    final s = CloudSignIn(DropboxDrive.oauthFor('key123'));
    final t = await s.finish(box.approve(s.page), box);
    final d = _Drive(box, tokens);
    await d.use(t!);
    return d;
  }

  group('signing in', () {
    test('gives an account and keeps only the refresh token', () async {
      final d = await signedIn();
      expect(await d.account(), (id: 'dbid:1', label: 'reader@example.com'));
      expect(tokens.kept, {'s1': box.refresh});
    });

    test('a no is not an error', () async {
      final s = CloudSignIn(DropboxDrive.oauthFor('key123'));
      expect(await s.finish(box.approve(s.page, deny: true), box), isNull);
    });

    test('an answer to another sign-in is refused before anything is sent',
        () async {
      final mine = CloudSignIn(DropboxDrive.oauthFor('key123'));
      final other = CloudSignIn(DropboxDrive.oauthFor('key123'));
      await expectLater(mine.finish(box.approve(other.page), box),
          problem(CloudProblem.other));
      expect(box.requests, isEmpty);
    });

    test('two sign-ins share nothing', () {
      final a = CloudSignIn(DropboxDrive.oauthFor('k')).page.queryParameters;
      final b = CloudSignIn(DropboxDrive.oauthFor('k')).page.queryParameters;
      expect(a['state'], isNot(b['state']));
      expect(a['code_challenge'], isNot(b['code_challenge']));
      // RFC 7636: 43 characters for a SHA-256, no padding.
      expect(a['code_challenge'], hasLength(43));
    });
  });

  group('tokens', () {
    test('one that ran out is replaced and the call made again', () async {
      final d = await signedIn();
      box.expire();
      expect((await d.account()).id, 'dbid:1');
    });

    test('many calls at once refresh once', () async {
      final d = await signedIn();
      box.expire();
      box.requests.clear();
      await Future.wait([for (var i = 0; i < 6; i++) d.account()]);
      expect(
          box.requests.where((r) => r.url.path == '/oauth2/token').length, 1);
    });

    test('a new refresh token is kept', () async {
      final d = await signedIn();
      box
        ..rotate = true
        ..expire();
      await d.account();
      expect(tokens.kept['s1'], box.refresh);
      box.expire();
      await d.account();
    });

    test('permission taken back asks for a new sign-in', () async {
      final d = await signedIn();
      box
        ..refresh = null
        ..expire();
      await expectLater(d.account(), problem(CloudProblem.signIn));
      await expectLater(_Drive(box, MemoryTokens()).account(),
          problem(CloudProblem.signIn));
    });

    test('no network while refreshing is not a sign-out', () async {
      final d = await signedIn();
      final reached = <bool>[];
      d.onOutcome = reached.add;
      box.offline = true;
      await expectLater(_Drive(box, tokens).account(),
          problem(CloudProblem.network));
      await expectLater(d.account(), problem(CloudProblem.network));
      expect(reached, [false]);
      expect(tokens.kept, isNotEmpty);
    });

    test('signing out takes the permission back', () async {
      final d = await signedIn();
      await d.revoke();
      expect(box.refresh, isNull);
    });
  });

  group('listing', () {
    setUp(() {
      box
        ..add('/Comics/Saga/Saga 001.cbz', [1])
        ..add('/Comics/Saga/Saga 002.CBR', [1, 2])
        ..add('/Comics/Saga/cover.jpg', [1])
        ..add('/Comics/Image/Deep/X 1.pdf', [1])
        ..add('/Comics/._Saga 001.cbz', [1])
        ..add('/Taxes/2025.pdf', [1]);
    });

    test('a folder has its folders and its comics', () async {
      final d = await signedIn();
      final top = await d.list(d.root);
      expect([for (final f in top.folders) f.path], ['/Comics', '/Taxes']);
      expect(top.files, isEmpty);
      final comics = await d.list(top.folders.first);
      expect({for (final f in comics.folders) f.path},
          {'/Comics/Saga', '/Comics/Image'});
      final saga = await d.list(
          comics.folders.firstWhere((f) => f.name == 'Saga'));
      expect([for (final f in saga.files) f.name],
          ['Saga 001.cbz', 'Saga 002.CBR']);
    });

    for (final size in [2000, 1, 3]) {
      test('every comic below a folder, $size at a time', () async {
        box
          ..pageSize = size
          ..sloppyPaths = true;
        final d = await signedIn();
        final comics = (await d.list(d.root)).folders.first;
        final found = await d.comics(comics);
        expect({for (final f in found) '${f.folder}|${f.name}'}, {
          'Saga|Saga 001.cbz',
          'Saga|Saga 002.CBR',
          'Image/Deep|X 1.pdf',
        });
        expect((await d.comics(d.root)).length, 4);
      });
    }

    test('a folder that was deleted', () async {
      final d = await signedIn();
      final comics = (await d.list(d.root)).folders.first;
      box.files.clear();
      await expectLater(d.comics(comics), problem(CloudProblem.gone));
    });

    test('a busy Dropbox is given its break', () async {
      final d = await signedIn();
      box.next.add(http.Response('{}', 429, headers: {'retry-after': '3'}));
      await d.list(d.root);
      expect(d.paused, [const Duration(seconds: 3)]);
      box.next.add(http.Response('{}', 429, headers: {'retry-after': '300'}));
      await expectLater(d.list(d.root), problem(CloudProblem.busy));
    });

    test('an answer that is no JSON', () async {
      final d = await signedIn();
      box.next.add(http.Response('<html>', 200));
      await expectLater(d.list(d.root), problem(CloudProblem.other));
    });
  });

  group('reading', () {
    late _Drive d;
    final bytes = [for (var i = 0; i < 1000; i++) i & 255];
    setUp(() async {
      box.add('/a.cbz', bytes, id: 'id:été-漫画');
      d = await signedIn();
    });

    test('a part, the end, and past the end', () async {
      final a = await d.read('id:été-漫画', start: 10, length: 5);
      expectRead(a, bytes.sublist(10, 15), 1000);
      final end = await d.read('id:été-漫画', length: 20);
      expectRead(end, bytes.sublist(980), 1000);
      final over = await d.read('id:été-漫画', start: 995, length: 50);
      expect(over.bytes, bytes.sublist(995));
    });

    test('the end costs one request when the size is known, and is right when '
        'the file changed since', () async {
      d.sizes['id:été-漫画'] = 1000;
      await d.read('id:été-漫画', length: 20);
      expect(box.ranges, ['bytes=980-999']);
      for (final was in [5000, 400]) {
        d.sizes['id:été-漫画'] = was;
        final end = await d.read('id:été-漫画', length: 20);
        expectRead(end, bytes.sublist(980), 1000);
      }
    });

    test('an empty file', () async {
      box.add('/empty.cbz', [], id: 'id:e');
      final r = await d.read('id:e', length: 20);
      expectRead(r, isEmpty, 0);
    });

    test('a server that ignores the range', () async {
      box.ignoreRanges = true;
      final a = await d.read('id:été-漫画', start: 10, length: 5);
      expectRead(a, bytes.sublist(10, 15), 1000);
      final end = await d.read('id:été-漫画', length: 20);
      expect(end.bytes, bytes.sublist(980));
    });

    test('a token that ran out between pages', () async {
      await d.read('id:été-漫画', start: 0, length: 5);
      box.expire();
      expect((await d.read('id:été-漫画', start: 0, length: 5)).bytes,
          bytes.sublist(0, 5));
      box.expire();
      expect((await d.read('id:été-漫画', start: 5, length: 5)).bytes,
          bytes.sublist(5, 10));
    });

    test('a file that is gone', () async {
      box.files.clear();
      await expectLater(
          d.read('id:été-漫画', length: 5), problem(CloudProblem.gone));
    });
  });

  test('a folder survives being saved', () {
    const f = CloudFolder(id: 'id:1', path: '/Comics/É "x"');
    final back = CloudFolder.decode(f.encode())!;
    expect((back.id, back.path, back.name), (f.id, f.path, 'É "x"'));
    expect(CloudFolder.decode(null), isNull);
    expect(CloudFolder.decode('/dav'), isNull);
    expect(jsonDecode(f.encode()), isA<Map>());
  });
}
