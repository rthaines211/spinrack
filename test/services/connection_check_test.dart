import 'package:comic_reader_app/services/connection_check.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _healthy = 'ok\nversion: 1.3.0\nserver_id: x\n';

void main() {
  Future<ConnectionFault?> check(
          Future<http.Response> Function(http.Request) answer,
          {String? address = 'http://192.168.1.5:8081',
          String firewall = ''}) =>
      checkConnection(MockClient(answer),
          address: address,
          username: 'spinrack',
          password: 'pw',
          firewall: () async => firewall,
          limit: const Duration(milliseconds: 50));
  Future<http.Response> fine(http.Request r) async =>
      http.Response(r.url.path == '/healthz' ? _healthy : '{}', 200);

  test('each fault has its own answer', () async {
    expect(await check(fine), isNull);
    expect(await check(fine, address: null), ConnectionFault.noNetwork);
    expect(await check((_) => throw http.ClientException('refused')),
        ConnectionFault.noAnswer);
    expect(await check((_) => Future.delayed(const Duration(seconds: 1), () => http.Response('', 200))),
        ConnectionFault.noAnswer);
    expect(
        await check((r) async => r.url.path == '/healthz'
            ? http.Response(_healthy, 200)
            : http.Response('no', 401)),
        ConnectionFault.password);
    expect(await check(fine, firewall: 'Firewall is enabled. (State = 2)'),
        ConnectionFault.firewall);
    expect({for (final f in ConnectionFault.values) f.title}.length,
        ConnectionFault.values.length);
  });

  test('another app is named, and is never sent the password', () async {
    final asked = <http.BaseRequest>[];
    expect(
        await check((r) async {
          asked.add(r);
          return http.Response('ok', 200);
        }),
        ConnectionFault.otherApp);
    expect(asked.single.url.path, '/healthz');
    expect(asked.single.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')));
  });

  test("a folder it can't read is still LCS", () async {
    expect(
        await check((r) async => r.url.path == '/healthz'
            ? http.Response('media root unreadable: /x\nserver_id: x\n', 503)
            : http.Response('{}', 200)),
        isNull);
  });

  test('the firewall is named only when it surely blocks', () {
    const on = 'Firewall is enabled. (State = 1)\n';
    expect(firewallBlocks('${on}Incoming connection to the application is blocked'), isTrue);
    for (final fine in [
      '',
      'something new',
      'Firewall is disabled. (State = 0)\nIncoming connection to the application is blocked',
      '${on}Incoming connection to the application is permitted',
      '${on}The application is not part of the firewall',
      '${on}The application is not blocked',
    ]) {
      expect(firewallBlocks(fine), isFalse, reason: fine);
    }
  });

  test('a firewall that says nothing is no fault', () async {
    expect(
        await checkConnection(MockClient(fine),
            address: 'http://a',
            username: 'u',
            password: 'p',
            firewall: () => throw StateError('no tool')),
        isNull);
  });

  test('the folder above is offered only where a library can be', () {
    String? above(String p) => MacFolder(path: p, online: true).above;
    expect(above('/Users/me/Comics/Saga'), '/Users/me/Comics');
    expect(above('/Users/me/Documents/Comics/Saga'), '/Users/me/Documents/Comics');
    expect(above('/Volumes/NAS/Comics'), '/Volumes/NAS');
    for (final no in [
      '/Users/me/Comics', '/Users/me/Downloads/Saga', '/Volumes/NAS', '/Comics', '/', //
    ]) {
      expect(above(no), isNull, reason: no);
    }
  });

  test('the networks come from the Mac, the picked one is used', () {
    final s = MacServerStatus.fromMap({
      'urls': ['http://b', 'http://a'],
      'networks': [
        {'id': 'en0', 'name': 'Wi-Fi', 'url': 'http://a', 'vpn': false, 'used': false},
        {'id': 'en7', 'name': 'Ethernet', 'url': 'http://b', 'vpn': false, 'used': true},
      ],
    });
    expect(s.address!.name, 'Ethernet');
    expect(s.networks.length, 2);
    // An older half of the app only sends addresses.
    expect(MacServerStatus.fromMap({'urls': ['http://127.0.0.1:1', 'http://a']}).address!.url, 'http://a');
    expect(MacServerStatus.fromMap({}).address, isNull);
  });
}
