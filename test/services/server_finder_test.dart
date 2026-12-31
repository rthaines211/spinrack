import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/services/server_finder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _feed = '<feed xmlns="http://www.w3.org/2005/Atom"><title>x</title></feed>';

void main() {
  late List<http.Request> sent;
  setUp(() => sent = []);

  /// [pages] by address; anything else is a 404 from a [hosts] origin, and no
  /// answer from any other.
  Future<ServerFind> look(String typed, Map<String, http.Response> pages,
          {List<String> hosts = const []}) =>
      findServer(typed,
          client: () => MockClient((r) async {
                sent.add(r);
                final page = pages['${r.url}'];
                if (page != null) return page;
                if (hosts.contains(r.url.origin) ||
                    pages.keys.any((k) => Uri.parse(k).origin == r.url.origin)) {
                  return http.Response('<html>', 404);
                }
                throw http.ClientException('refused');
              }));

  void check(ServerFind f, SourceType? type, String url) =>
      expect((f.type, f.url), (type, url));

  final claim = http.Response('{"isClaimed":true}', 200);

  test('each kind is known by what it answers to anyone', () async {
    check(await look('k.home', {'https://k.home/api/v1/claim': claim}),
        SourceType.komga, 'https://k.home');
    check(
        await look('10.0.0.5:5000',
            {'http://10.0.0.5:5000/api/Admin/exists': http.Response('true', 200)}),
        SourceType.kavita,
        'http://10.0.0.5:5000');
    check(
        await look('http://mac.home:8081/', {
          'http://mac.home:8081/healthz':
              http.Response('ok\nversion: 1.4\n', 200)
        }),
        SourceType.custom,
        'http://mac.home:8081');
    check(
        await look(
            'books.home', {'https://books.home/opds': http.Response(_feed, 200)}),
        SourceType.opds,
        'https://books.home/opds');
  });

  test('a catalog behind a login', () async {
    final no = http.Response('', 401, headers: {'www-authenticate': 'Basic'});
    final f = await look('https://b.home', {'https://b.home/opds': no});
    check(f, SourceType.opds, 'https://b.home/opds');
    expect(f.needsLogin, isTrue);
    // A login in front of the whole site says nothing about a catalog.
    final g = await look('https://b.home',
        {'https://b.home': no, 'https://b.home/opds': no});
    expect((g.type, g.answered), (null, true));
  });

  test('https wins, and http does not count once https answered', () async {
    check(
        await look('k.home', {
          'http://k.home/api/v1/claim': claim,
          'https://k.home/api/v1/claim': claim,
        }),
        SourceType.komga,
        'https://k.home');
    final f = await look('k.home', {'http://k.home/api/v1/claim': claim},
        hosts: ['https://k.home']);
    expect((f.type, f.answered), (null, true));
  });

  test('http that sends everyone to https is followed there', () async {
    check(
        await look('http://k.home', {
          'http://k.home/api/v1/claim': http.Response('', 301,
              headers: {'location': 'https://k.home/api/v1/claim'},
              isRedirect: true),
          'https://k.home/api/v1/claim': claim,
        }),
        SourceType.komga,
        'https://k.home');
    // Another host is not.
    final f = await look('http://k.home', {
      'http://k.home/api/v1/claim': http.Response('', 301,
          headers: {'location': 'https://evil.home/api/v1/claim'},
          isRedirect: true),
      'https://evil.home/api/v1/claim': claim,
    });
    expect(f.type, isNull);
    expect(sent.where((r) => r.url.host == 'evil.home'), isEmpty);
  });

  test('a page address finds its server, a base path is kept', () async {
    check(
        await look('https://k.home/libraries/7?x=1#top',
            {'https://k.home/api/v1/claim': claim}),
        SourceType.komga,
        'https://k.home');
    check(
        await look('https://nas.home/komga',
            {'https://nas.home/komga/api/v1/claim': claim}),
        SourceType.komga,
        'https://nas.home/komga');
  });

  test('no login is sent, not even one typed in the address', () async {
    final f = await look('https://me:made-up@k.home?key=made-up',
        {'https://k.home/api/v1/claim': claim});
    check(f, SourceType.komga, 'https://k.home');
    for (final r in sent) {
      expect(r.headers, isEmpty);
      expect('${r.url}', isNot(contains('made-up')));
      expect(r.followRedirects, isFalse);
    }
  });

  test('nothing there, or nothing an address can be: says so', () async {
    for (final typed in ['gone.home', 'http://', 'not an address', '::']) {
      final f = await look(typed, {});
      expect((f.type, f.answered), (null, false), reason: typed);
    }
  });

  test('an address with a catalog in it needs no finding', () {
    expect(isOpdsAddress('k.home/api/opds/key'), isTrue);
    expect(isOpdsAddress('k.home/OPDS'), isTrue);
    expect(isOpdsAddress('opds.home'), isFalse);
    expect(isOpdsAddress('::'), isFalse);
  });
}
