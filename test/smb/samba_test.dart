@TestOn('vm')
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:comic_reader_app/config/source_urls.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/server_actions.dart';
import 'package:comic_reader_app/services/cloud/cloud_client.dart';
import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:comic_reader_app/services/cloud/clouds.dart';
import 'package:comic_reader_app/services/cloud/network_drive.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/services/source_auth_client.dart';
import 'package:http/http.dart' as http;
import 'package:comic_reader_app/services/smb/ntlm.dart';
import 'package:comic_reader_app/services/smb/smb_client.dart';
import 'package:flutter_test/flutter_test.dart';

import '../cloud/cloud_env.dart';
import '../cloud/fake_dropbox.dart';

/// The way to the server, to cut.
class _Cable {
  _Cable(this._to);
  final int _to;
  late int port;
  ServerSocket? _in;
  final _ends = <Socket>[];

  static Future<_Cable> to(int port) async {
    final c = _Cable(port)..port = 0;
    await c.plug();
    return c;
  }

  Future<void> plug() async {
    final s = _in = await ServerSocket.bind('127.0.0.1', port);
    port = s.port;
    s.listen((a) async {
      final b = await Socket.connect('127.0.0.1', _to);
      _ends.addAll([a, b]);
      a.listen(b.add, onDone: b.destroy, onError: (_) => b.destroy());
      b.listen(a.add, onDone: a.destroy, onError: (_) => a.destroy());
    });
  }

  void cut() {
    for (final s in _ends) {
      s.destroy();
    }
    _ends.clear();
  }

  Future<void> pull() async {
    await _in?.close();
    cut();
  }
}

/// No internet is ever asked.
class NoNet extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) =>
      throw StateError('asked the internet: ${r.url}');
}

/// Against a real Samba: run by `tools/check_smb.sh`, skipped otherwise.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  final env = Platform.environment;
  final dir = env['SMB_TEST_DIR'];
  if (dir == null) {
    test('needs tools/check_smb.sh', () {}, skip: 'no file server here');
    return;
  }
  final plain = int.parse(env['SMB_TEST_PORT']!);
  final me = SmbLogin(user: env['SMB_TEST_USER']!, password: 'pässword 1');
  Matcher fails(SmbProblem p) =>
      throwsA(isA<SmbException>().having((e) => e.problem, 'problem', p));

  for (final (name, port) in [('as it comes', plain), ('signed only', plain + 1)]) {
    group('Samba $name', () {
      late SmbClient smb;
      setUp(() async {
        smb = await SmbClient.connect('127.0.0.1', me, port: port);
        addTearDown(() => smb.close());
      });

      test('its shares, without the hidden ones', () async {
        expect(await smb.shares(), unorderedEquals(['Comics', 'Open', 'Private']));
      });

      test('folders and files, more than one answer holds', () async {
        final top = Directory('$dir/comics/Île & Co/$port')
          ..createSync(recursive: true);
        for (var i = 0; i < 1500; i++) {
          File('${top.path}/Saga ${'$i'.padLeft(4, '0')} (2012) (Digital).cbz')
              .writeAsStringSync('x' * (i % 7));
        }
        final up = await smb.list('Comics', 'Île & Co');
        expect(up.where((e) => e.isFolder).map((e) => e.name), contains('$port'));
        final all = await smb.list('comics', 'Île & Co/$port');
        expect(all, hasLength(1500));
        final e = all.singleWhere((e) => e.name.startsWith('Saga 0006'));
        expect((e.size, e.isFolder), (6, false));
        expect(DateTime.now().difference(e.modified).inMinutes.abs(), lessThan(5));
      });

      test('any part of a file', () async {
        final r = Random(7);
        final bytes = Uint8List.fromList(
            [for (var i = 0; i < 3 * 1024 * 1024 + 123; i++) r.nextInt(256)]);
        File('$dir/comics/big$port.cbz').writeAsBytesSync(bytes);
        final f = await smb.open('Comics', 'big$port.cbz');
        expect(f.size, bytes.length);
        final clock = Stopwatch()..start();
        expect(await smb.read(f, 0, bytes.length + 99), bytes);
        printOnFailure('3 MB in ${clock.elapsedMilliseconds} ms');
        expect(await smb.read(f, 65530, 70000), bytes.sublist(65530, 135530));
        expect(await smb.read(f, bytes.length - 5, 50),
            bytes.sublist(bytes.length - 5));
        expect(await smb.read(f, bytes.length, 5), isEmpty);
        final parts = await Future.wait([
          for (var i = 0; i < 40; i++) smb.read(f, i * 70000, 70000),
        ]);
        for (final (i, p) in parts.indexed) {
          expect(p, bytes.sublist(i * 70000, min(bytes.length, (i + 1) * 70000)));
        }
        smb.closeFile(f);
        await smb.echo();
      });

      test('what is not there, or not theirs', () async {
        await expectLater(smb.list('Nope', ''), fails(SmbProblem.gone));
        await expectLater(smb.list('Comics', 'Nope'), fails(SmbProblem.gone));
        await expectLater(smb.open('Comics', 'no.cbz'), fails(SmbProblem.gone));
        await expectLater(smb.list('Private', ''), fails(SmbProblem.denied));
        // And it still works after all that.
        expect(await smb.list('Open', ''), isEmpty);
      });

      test('the wrong password, and a name it does not know', () async {
        for (final login in [
          SmbLogin(user: me.user, password: 'wrong'),
          const SmbLogin(user: 'stranger', password: 'x'),
        ]) {
          await expectLater(SmbClient.connect('127.0.0.1', login, port: port),
              fails(SmbProblem.login));
        }
      });

      test('a guest sees what guests may', () async {
        final guest = await SmbClient.connect('127.0.0.1', const SmbLogin(),
            port: port);
        addTearDown(guest.close);
        expect(await guest.shares(), contains('Open'));
        expect(await guest.list('Open', ''), isEmpty);
        await expectLater(guest.list('Comics', ''), fails(SmbProblem.denied));
      });
    });
  }

  group('as a library', () {
    late _Cable cable;
    late CloudEnv e;
    late NetworkDrive drive;
    setUp(() async {
      final top = Directory('$dir/comics/Shelf')..createSync(recursive: true);
      void put(String path, List<int> bytes) =>
          File('${top.path}/$path')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes);
      put('Saga/Saga 001.cbz', comic(3));
      put('Saga/Saga 002.cbz', comic(2, shade: 60));
      put('Saga/._Saga 002.cbz', [1]);
      put('Mixed/Moth 1.cbr',
          File('test/fixtures/rar/synthetic_comic.cbr').readAsBytesSync());
      put('@eaDir/Ghost 1.cbz', comic(1));
      put('notes.txt', [1]);
      // Leads back up.
      final loop = Link('${top.path}/Saga/up');
      if (!loop.existsSync()) loop.createSync('..');
      cable = await _Cable.to(plain);
      e = await cloudEnv(FakeDropbox(), folder: null);
      final login = NetworkLogin(
          host: '127.0.0.1',
          port: cable.port,
          user: me.user,
          password: me.password);
      final actions = e.container.read(serverActionsProvider);
      await actions.addCloud(
          id: actions.nextCloudId(),
          type: SourceType.networkDrive,
          account: (id: 'x', label: login.label),
          folder: const CloudFolder(id: 'Comics/Shelf', path: '/Comics/Shelf'),
          tokens: login.tokens);
      e.container.read(sourceAuthSyncProvider);
      drive = Clouds.of(e.source).drive as NetworkDrive;
      addTearDown(cable.pull);
    });
    CloudClient client() => e.container.read(apiClientProvider) as CloudClient;
    Future<void> sync() =>
        e.container.read(syncEngineProvider)!.sync(force: true);

    test('the shelf, a page, a cover and a whole file', () async {
      await sync();
      final files = await client().files();
      expect(files.map((f) => f.name).toSet(),
          {'Saga 001.cbz', 'Saga 002.cbz', 'Moth 1.cbr'});
      final shelf = await e.db.watchLibrary().first;
      expect(shelf, hasLength(2)); // Saga and Moth
      final one = files.firstWhere(
          (f) => f.name == 'Saga 001.cbz' && f.folder == 'Saga');
      final id = cloudComicId(one);
      expect((await client().getComicInfo(id)).pageCount, 3);
      final http = SourceAuthClient(NoNet());
      final page = await http.get(Uri.parse(e.source.page(id, 1)));
      expect(page.statusCode, 200);
      expect(page.bodyBytes, pagePng(9));
      expect((await http.get(Uri.parse(e.source.comicCover(id)))).statusCode, 200);

      final moth = files.firstWhere((f) => f.name == 'Moth 1.cbr');
      final manager = DownloadManager(
          baseDir: e.docs.path,
          httpClient: NetworkFileClient(NoNet()),
          cloudFile: (_, id, {bool fresh = false}) =>
              drive.address(cloudFileId(id), fresh: fresh));
      addTearDown(manager.dispose);
      await manager.fetchToRead(
          comicId: cloudComicId(moth),
          sourceId: e.source.id,
          seriesId: 's',
          seriesName: '',
          comicName: moth.name,
          comicUrl: e.source.comicDownload(cloudComicId(moth)),
          headers: const {});
      expect(
          isDownloadComplete('${e.docs.path}/downloads/${e.source.id}/'
              '${cloudComicId(moth)}'),
          isTrue);
    });

    test('reads on after the connection was cut, as when iOS sleeps', () async {
      await sync();
      final f = (await client().files()).firstWhere((f) => f.name == 'Saga 001.cbz');
      final before = await drive.read(f.id, start: 0, length: 1000);
      cable.cut();
      final after = await drive.read(f.id, start: 0, length: 1000);
      expect(after.bytes, before.bytes);
      cable.cut();
      expect(await client().probeStatus(), 200);
    });

    test('a drive that is off keeps the shelf, and comes back', () async {
      await sync();
      final many = (await e.db.watchLibrary().first).length;
      await cable.pull();
      await expectLater(drive.list(drive.root), throwsA(isA<CloudException>()
          .having((x) => x.problem, 'problem', CloudProblem.network)));
      try {
        await sync();
      } catch (_) {}
      expect(await e.db.watchLibrary().first, hasLength(many));
      expect(await client().probeStatus(), isNull);
      await cable.plug();
      expect(await client().probeStatus(), 200);
    });

    test('a cold start finds a file by the last listing', () async {
      await sync();
      final f = (await client().files()).first;
      final fresh = NetworkDrive(
          sourceId: e.source.id, client: NoNet(), tokens: e.tokens);
      addTearDown(fresh.close);
      await expectLater(fresh.read(f.id, start: 0, length: 9),
          throwsA(isA<CloudException>()));
      fresh.recall = () async {
        final last = await CloudClient.savedListing(
            '${e.docs.path}/cache/${e.source.id}/cloud.json');
        fresh.learn(client().folder, last.files);
        return last.files;
      };
      expect((await fresh.read(f.id, start: 0, length: 9)).bytes, hasLength(9));
    });

    test('the password is in the keychain only', () async {
      await sync();
      final prefs = e.container.read(sharedPrefsProvider);
      for (final k in prefs.getKeys()) {
        expect('${prefs.get(k)}', isNot(contains(me.password)));
      }
      for (final f in e.docs.listSync(recursive: true).whereType<File>()) {
        expect(String.fromCharCodes(f.readAsBytesSync()),
            isNot(contains('ssword 1')));
      }
      expect(e.tokens.kept.values.single, contains(me.password));
    });

    test('an address that names the folder', () async {
      final d = Clouds.drive(SourceType.networkDrive, 'z',
          signedIn: NetworkLogin.parse('smb://127.0.0.1:$plain/Comics/Shelf',
                  user: me.user, password: me.password)!
              .tokens);
      addTearDown(d.close);
      expect((await d.list(d.root)).folders.map((f) => f.id), ['Comics/Shelf']);
    });
  });

  test('nobody there', () async {
    await expectLater(SmbClient.connect('127.0.0.1', me, port: 1),
        fails(SmbProblem.lost));
  });
}
