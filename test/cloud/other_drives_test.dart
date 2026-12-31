import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:comic_reader_app/services/cloud/google_drive.dart';
import 'package:comic_reader_app/services/cloud/onedrive_drive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fake_cloud.dart';
import 'fake_google.dart';
import 'fake_onedrive.dart';

class _One extends OneDriveDrive {
  _One(FakeOneDrive box, MemoryTokens tokens)
    : super(clientId: box.key, sourceId: 's1', client: box, tokens: tokens);
  final paused = <Duration>[];
  @override
  Future<void> pause(Duration d) async => paused.add(d);
}

class _Google extends GoogleDrive {
  _Google(FakeGoogle box, MemoryTokens tokens)
    : super(clientId: box.key, sourceId: 's1', client: box, tokens: tokens);
  final paused = <Duration>[];
  @override
  Future<void> pause(Duration d) async => paused.add(d);
}

Matcher _problem(CloudProblem p) =>
    throwsA(isA<CloudException>().having((e) => e.problem, 'problem', p));

Future<T> _signIn<T extends CloudDrive>(FakeCloud box, T drive) async {
  final s = CloudSignIn(drive.oauth);
  await drive.use((await s.finish(box.approve(s.page), box))!);
  return drive;
}

void main() {
  final bytes = [for (var i = 0; i < 1000; i++) i & 255];

  group('OneDrive', () {
    late FakeOneDrive box;
    late _One d;
    setUp(() async {
      box = FakeOneDrive()
        ..add('/Comics/Saga/Saga 001.cbz', bytes, id: 'ABC!123')
        ..add('/Comics/Saga/Deep/Saga 002.cbr', [1, 2])
        ..add('/Comics/notes.txt', [1])
        ..add('/Taxes/a.pdf', [1]);
      d = await _signIn(box, _One(box, MemoryTokens()));
    });

    test('says whose it is', () async {
      expect((await d.account()).label, 'reader@example.com');
    });

    for (final size in [200, 1]) {
      test('every comic below a folder, $size at a time', () async {
        box.pageSize = size;
        final top = await d.list(d.root);
        expect([for (final f in top.folders) f.path], ['/Comics', '/Taxes']);
        final found = await d.comics(top.folders.first);
        expect({for (final f in found) '${f.folder}|${f.name}'}, {
          'Saga|Saga 001.cbz',
          'Saga/Deep|Saga 002.cbr',
        });
        expect(await d.comics(d.root), hasLength(3));
      });
    }

    test('a locked folder is passed by; the chosen one is not', () async {
      box.locked.add(box.folderId('/Taxes'));
      expect(await d.comics(d.root), hasLength(2));
      final taxes = (await d.list(d.root)).folders.last;
      await expectLater(d.comics(taxes), _problem(CloudProblem.gone));
    });

    test('trouble half way ends it: the rest is not taken for deleted',
        () async {
      final top = (await d.list(d.root)).folders.first;
      box.requests.clear();
      box.next.addAll([
        // The folder itself, then a refusal for what is in it.
        FakeCloud.reply({
          'value': [
            {'id': 'x', 'name': 'X', 'folder': {}},
          ],
        }),
        http.Response('{}', 500),
      ]);
      await expectLater(d.comics(top), _problem(CloudProblem.other));
    });

    test('a next page on another host is not asked with the token', () async {
      box.next.add(FakeCloud.reply({
        'value': [],
        '@odata.nextLink': 'https://graph.example.com/v1.0/me',
      }));
      box.requests.clear();
      await expectLater(d.list(d.root), _problem(CloudProblem.other));
      expect(box.requests, hasLength(1));
    });

    test('one address serves many pages, and a dead one is replaced', () async {
      expect((await d.read('ABC!123', start: 0, length: 5)).bytes, [0, 1, 2, 3, 4]);
      await d.read('ABC!123', start: 5, length: 5);
      expect((await d.read('ABC!123', length: 10)).bytes, bytes.sublist(990));
      expect(box.addresses, hasLength(1));
      box.addresses.clear();
      expect((await d.read('ABC!123', start: 5, length: 2)).bytes, [5, 6]);
      expect(box.addresses, hasLength(1));
    });

    test('the day Microsoft sends the bytes itself', () async {
      box.direct = true;
      expect((await d.read('ABC!123', length: 10)).bytes, bytes.sublist(990));
      box.expire();
      expect((await d.read('ABC!123', start: 3, length: 2)).bytes, [3, 4]);
      final a = await d.address('ABC!123');
      expect(a.url.host, 'graph.microsoft.com');
    });

    test('a file that is gone', () async {
      await expectLater(
          d.read('nope', length: 5), _problem(CloudProblem.gone));
    });
  });

  group('Google Drive', () {
    late FakeGoogle box;
    late _Google d;
    setUp(() async {
      box = FakeGoogle()
        ..ticks = {'g1', 'g2', 'g4'}
        ..add('/Comics/Saga/Saga 001.cbz', bytes, id: 'g1')
        ..add('/Comics/Saga/Deep/Saga 002.cbr', [1, 2], id: 'g2')
        ..add('/Shared/Moth 1.cbz', [1], id: 'g3')
        ..add('/Notes/list.txt', [1], id: 'g4');
      d = await _signIn(box, _Google(box, MemoryTokens()));
    });

    for (final size in [1000, 1]) {
      test('the comics that were picked, $size at a time', () async {
        box.pageSize = size;
        final found = await d.comics(d.root);
        expect({for (final f in found) '${f.folder}|${f.name}'}, {
          '|Saga 001.cbz',
          '|Saga 002.cbr',
        });
        expect(found.first.size, 1000);
      });
    }

    test('a file that was not picked can not be read', () async {
      await expectLater(d.read('g3', length: 5), _problem(CloudProblem.gone));
    });

    test('a picked folder or shortcut is no comic, whatever its name',
        () async {
      box.others
        ..add((name: 'Saga.cbz', kind: 'folder'))
        ..add((name: 'Moth 1.cbz', kind: 'shortcut'));
      expect(await d.comics(d.root), hasLength(2));
    });

    test('signing in again asks for that account, and picks nothing', () {
      final q = CloudSignIn(GoogleDrive.oauthFor(box.key,
              pick: false, account: 'reader@example.com'))
          .page
          .queryParameters;
      expect(q['login_hint'], 'reader@example.com');
      expect(q, isNot(contains('trigger_onepick')));
      expect(q['scope'], box.scope);
    });

    test('asked too often is a wait, though it says 403', () async {
      box.next.add(FakeGoogle.tooOften());
      await d.list(d.root);
      expect(d.paused, hasLength(1));
      box.next.add(FakeGoogle.tooOften());
      expect((await d.read('g1', start: 0, length: 2)).bytes, [0, 1]);
      box.next.addAll([for (var i = 0; i < 6; i++) FakeGoogle.tooOften()]);
      await expectLater(d.list(d.root), _problem(CloudProblem.busy));
    });

    test('a permission that was not given asks for a new sign-in',
        () async {
      box.unticked = true;
      await expectLater(d.account(), _problem(CloudProblem.signIn));
    });

    test('reads parts, with a new token when one ran out', () async {
      expect((await d.read('g1', length: 10)).bytes, bytes.sublist(990));
      box.expire();
      expect((await d.read('g1', start: 3, length: 2)).bytes, [3, 4]);
    });

    test('signing out takes the permission back', () async {
      await d.revoke();
      expect(box.refresh, isNull);
    });
  });
}
