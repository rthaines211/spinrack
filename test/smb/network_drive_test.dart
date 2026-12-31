import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/services/cloud/cloud_drive.dart';
import 'package:comic_reader_app/services/cloud/network_drive.dart';
import 'package:comic_reader_app/services/smb/ntlm.dart';
import 'package:comic_reader_app/services/smb/share_list.dart';
import 'package:comic_reader_app/services/smb/smb_client.dart';
import 'package:comic_reader_app/widgets/network_drive_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../cloud/cloud_env.dart';
import '../cloud/fake_dropbox.dart';

/// What needs no file server; `tools/check_smb.sh` runs the rest.
void main() {
  test('addresses as people have them', () {
    String? read(String a) => NetworkLogin.parse(a)?.address;
    expect(read(' nas.local '), 'nas.local');
    expect(read('192.168.1.20/Comics/'), '192.168.1.20/Comics');
    expect(read('smb://nas.local/My%20Comics'), 'nas.local/My Comics');
    expect(read('SMB://ryan@nas.local:1445/Comics'), 'nas.local:1445/Comics');
    expect(read(r'\\NAS\Comics\Image'), 'NAS/Comics/Image');
    expect(read('nas/100% Marvel'), 'nas/100% Marvel');
    for (final bad in ['', '  ', 'http://nas.local', 'my nas', 'nas:99999']) {
      expect(read(bad), isNull, reason: bad);
    }
  });

  test('a login is kept whole, and shown without its password', () {
    final a = NetworkLogin.parse('nas/Comics',
        user: r'HOME\ryan', password: 'pä"ss')!;
    final b = NetworkLogin.decode(a.encode())!;
    expect((b.host, b.port, b.folder, b.user, b.password),
        ('nas', 445, 'Comics', r'HOME\ryan', 'pä"ss'));
    expect((b.smb.domain, b.smb.user), ('HOME', 'ryan'));
    expect(b.label, isNot(contains('pä')));
    expect(NetworkLogin.decode('nope'), isNull);
    expect(NetworkLogin.decode(null), isNull);
  });

  test('a file keeps its id, whatever its path, short enough for a file name',
      () {
    final long = '${'Very long folder name/' * 20}Saga 001.cbz';
    expect(NetworkDrive.idOf(long), NetworkDrive.idOf(long));
    expect(NetworkDrive.idOf(long), hasLength(32));
    expect(NetworkDrive.idOf('a/b.cbz'), isNot(NetworkDrive.idOf('a/c.cbz')));
  });

  test('its troubles are not told as a company\'s', () {
    for (final p in CloudProblem.values) {
      final said = cloudProblemText(p, SourceType.networkDrive.label);
      expect(said, isNot(contains('Network drive')));
      expect(cloudProblemText(p, 'Dropbox'), contains('Dropbox'));
    }
  });

  test('an answer about shares that is cut short or nonsense is refused', () {
    expect(isWholeAnswer(Uint8List(0)), isFalse);
    expect(isWholeAnswer(Uint8List(12)), isFalse);
    expect(() => isWholeAnswer(Uint8List(16)), throwsFormatException);
    expect(listShares('h', (_) async => Uint8List(10)), throwsFormatException);
  });

  for (final (name, answer, problem) in [
    ('a web server', 'HTTP/1.1 400 Bad Request\r\n\r\n'.codeUnits,
        SmbProblem.other),
    ('SMB 1', [0, 0, 0, 64, 0xff, 0x53, 0x4d, 0x42, ...List.filled(60, 0)],
        SmbProblem.unsupported),
    ('half a message', [0, 0, 0, 64, 0xfe, 0x53, 0x4d, 0x42,
        ...List.filled(60, 0)], SmbProblem.other),
    ('one that hangs up', null, SmbProblem.lost),
  ]) {
    test('$name at the address is not a file server', () async {
      final server = await ServerSocket.bind('127.0.0.1', 0);
      addTearDown(server.close);
      server.listen((s) {
        s.listen((_) {
          if (answer == null) return s.destroy();
          s.add(answer);
        }, onError: (_) {});
      });
      await expectLater(
          SmbClient.connect('127.0.0.1', const SmbLogin(), port: server.port),
          throwsA(isA<SmbException>()
              .having((e) => e.problem, 'problem', problem)));
    });
  }

  testWidgets('the sign-in page says what to change', (t) async {
    newLook = true;
    addTearDown(() => newLook = false);
    t.view.physicalSize = const Size(600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final e = (await t.runAsync(() => cloudEnv(FakeDropbox(), folder: null)))!;
    await t.pumpWidget(UncontrolledProviderScope(
      container: e.container,
      child: MaterialApp(
        theme: AppTheme.themeData(Scheme.whitePaper),
        home: NetworkLoginPage(
            sourceId: 'n', onSignedIn: (_, _) async => fail('let in')),
      ),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byType(EditableText).first, 'http://nas');
    await t.pump();
    await t.tap(find.text('Connect'));
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('nas.local or 192.168.1.20.'), findsOneWidget);
    await t.enterText(find.byType(EditableText).first, '127.0.0.1:1');
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('Connect'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Couldn\'t reach 127.0.0.1.'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });
}
