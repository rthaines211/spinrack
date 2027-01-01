import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/lending.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/connect_device.dart';
import 'package:comic_reader_app/widgets/lend_collection.dart';
import 'package:image/image.dart' as img;

import '../screens/mac_first_run_fakes.dart';

final _png = img.encodePng(img.Image(width: 1, height: 1));
final _ends = DateTime(2027, 1, 8, 12);

class _Mac extends FakeMacServer {
  _Mac(super.current);
  final codes = <String>[];
  @override
  Future<Uint8List> qrCode(String text) async {
    codes.add(text);
    return _png;
  }
}

class _Status extends MacServerNotifier {
  _Status(this.value);
  final MacServerStatus value;
  @override
  MacServerStatus? build() => value;
}

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://x', deviceId: 'me');
  final asks = <String>[];
  var lendings = <Lending>[];
  bool old = false, fails = false;

  @override
  Future<({String id, String key, DateTime endsAt})?> lend(int id) async {
    if (old) return null;
    asks.add('lend $id');
    final n = 'k${asks.length}';
    lendings = [...lendings, _lending(n)];
    return (id: n, key: 'guest-$n', endsAt: _ends);
  }

  @override
  Future<List<Lending>> fetchLendings() async => lendings;

  @override
  Future<void> endLending(String id) async {
    if (fails) throw ApiException(500, '');
    asks.add('end $id');
    lendings = [for (final l in lendings) if (l.id != id) l];
  }
}

Lending _lending(String id, {bool used = false, String device = '', int of = 1}) =>
    Lending(
        id: id,
        collectionId: of,
        collection: 'Rainy Sundays',
        endsAt: _ends,
        used: used,
        device: device);

Collection _list([List<String> series = const ['s1']]) => Collection(
    id: 1,
    name: 'Rainy Sundays',
    seriesIds: series,
    createdAt: clock.now(),
    updatedAt: clock.now());

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  Future<_Mac> pump(WidgetTester t, _Api api,
      {MacServerStatus? status, Collection? list}) async {
    final now = status ??
        macStatus(state: 'running', urls: ['http://192.168.1.20:18081']);
    final mac = _Mac(now);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          apiClientProvider.overrideWithValue(api),
          macServerClientProvider.overrideWithValue(mac),
          macServerProvider.overrideWith(() => _Status(now)),
        ],
        child: MaterialApp(
            home: Scaffold(body: LendCollection(list ?? _list())))));
    await t.pump();
    return mac;
  }

  Future<void> leave(WidgetTester t) => t.pumpWidget(const SizedBox());

  testWidgets('the code shows after Show Code, hides by itself, and stays the '
      'same until a device has it', (t) async {
    final api = _Api();
    final mac = await pump(t, api);
    expect(api.asks, isEmpty, reason: 'looking makes no code');
    await t.tap(find.text('Show Code'));
    await t.pump();
    await t.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(mac.codes.single, contains('password=guest-k1'));
    expect(mac.codes.single, isNot(contains('secret-pw')));
    expect(find.text('Not scanned yet'), findsOneWidget);

    await t.pump(ConnectDevice.showFor);
    await t.pump();
    expect(find.byType(Image), findsNothing);
    await t.tap(find.text('Show Code'));
    await t.pump();
    await t.pump();
    expect(api.asks, ['lend 1']);

    api.lendings = [_lending('k1', used: true, device: "Sam's iPad")];
    await t.pump(ConnectDevice.askEvery);
    await t.pump();
    expect(find.byType(Image), findsNothing, reason: 'it has done its work');
    expect(find.text("Sam's iPad is in, until Friday, January 8."), findsOneWidget);

    await t.tap(find.text('Show Code'));
    await t.pump();
    await t.pump();
    expect(api.asks, ['lend 1', 'lend 1'], reason: 'the next visitor needs another');
    await leave(t);
  });

  testWidgets('who has this collection, and End Now', (t) async {
    final api = _Api()
      ..lendings = [
        _lending('a', used: true, device: "Sam's iPad"),
        _lending('b', used: true, device: 'Another', of: 2),
      ];
    await pump(t, api);
    expect(find.text("Sam's iPad"), findsOneWidget);
    expect(find.text('Ends Friday, January 8'), findsOneWidget);
    expect(find.text('Another'), findsNothing);

    api.fails = true;
    await t.tap(find.text('End Now'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('The visitor can still read.'), findsOneWidget);
    expect(find.text("Sam's iPad"), findsOneWidget);

    api.fails = false;
    await t.tap(find.text('End Now'));
    await t.pump();
    await t.pump();
    expect(api.asks, ['end a']);
    expect(find.text("Sam's iPad"), findsNothing);
    expect(find.textContaining('The visitor can still read.'), findsNothing);
    await leave(t);
  });

  testWidgets('says what is missing when it cannot lend', (t) async {
    Future<void> says(String what, {MacServerStatus? status, Collection? list}) async {
      await pump(t, _Api(), status: status, list: list);
      expect(find.textContaining(what), findsOneWidget);
      expect(find.text('Show Code'), findsNothing);
      await leave(t);
    }

    await says('This collection is empty.', list: _list(const []));
    await says('Start the server first.', status: macStatus());
    await says("isn't on a network", status: macStatus(state: 'running'));
    await says('needs its password',
        status: macStatus(state: 'running', urls: ['http://a:1'], password: ''));

    await pump(t, _Api()..old = true);
    await t.tap(find.text('Show Code'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('This LCS is too old to lend.'), findsOneWidget);
    await leave(t);
  });
}
