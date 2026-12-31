// The Mac keeps its collections and smart lists for when its server is off.
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Net extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class _Up extends Notifier<bool> {
  @override
  bool build() => true;
  void set(bool on) => state = on;
}

final _up = NotifierProvider<_Up, bool>(_Up.new);

class _Api extends ApiClient {
  _Api() : super(baseUrl: 'http://t', deviceId: 'd');
  bool off = false;
  var asked = 0;
  String name = 'Favorites';
  T _answer<T>(T it) {
    asked++;
    if (off) throw Exception('no answer');
    return it;
  }

  @override
  Future<List<Collection>> fetchCollections() async => _answer([
        Collection(
            id: 7,
            name: name,
            seriesIds: const ['a', 'b'],
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026)),
      ]);
  @override
  Future<List<SmartFilter>> fetchSmartFilters() async => _answer([
        SmartFilter(
            id: 4,
            name: 'Unread DC',
            icon: 'x',
            color: '#FF0000',
            conditions: const [
              FilterCondition(field: 'publisher', op: 'eq', value: 'DC')
            ],
            position: 2,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026)),
      ]);
}

void main() {
  tearDown(() => isMac = false);

  Future<ProviderContainer> launch(_Api api, {bool up = true}) async {
    final c = ProviderContainer(retry: (_, _) => null, overrides: [
      sharedPrefsProvider
          .overrideWithValue(await SharedPreferences.getInstance()),
      apiClientProvider.overrideWithValue(api),
      isCustomSourceProvider.overrideWithValue(true),
      connectivityProvider.overrideWith(_Net.new),
      macServerUpProvider.overrideWith((ref) => ref.watch(_up)),
    ]);
    addTearDown(c.dispose);
    c.read(_up.notifier).set(up);
    c.listen(collectionsProvider, (_, _) {});
    c.listen(smartFilterListProvider, (_, _) {});
    return c;
  }

  test('with the server off they are the last ones known, then the new ones',
      () async {
    isMac = true;
    SharedPreferences.setMockInitialValues({});
    final api = _Api();
    var c = await launch(api);
    await c.read(collectionsProvider.future);
    await c.read(smartFilterListProvider.future);

    api
      ..off = true
      ..asked = 0;
    c = await launch(api, up: false);
    final kept = (await c.read(collectionsProvider.future)).single;
    expect((kept.id, kept.name), (7, 'Favorites'));
    expect(kept.seriesIds, ['a', 'b']);
    final list = (await c.read(smartFilterListProvider.future)).single;
    expect((list.id, list.name, list.conditions.single.value),
        (4, 'Unread DC', 'DC'));
    expect(api.asked, 0);

    api
      ..off = false
      ..name = 'Best';
    c.read(_up.notifier).set(true);
    expect((await c.read(collectionsProvider.future)).single.name, 'Best');
  });

  test('a server that is up and does not answer leaves them there', () async {
    isMac = true;
    SharedPreferences.setMockInitialValues({});
    final api = _Api();
    await (await launch(api)).read(collectionsProvider.future);
    api.off = true;
    final c = await launch(api);
    expect((await c.read(collectionsProvider.future)).single.name, 'Favorites');
  });

  test('SpinRack keeps none', () async {
    SharedPreferences.setMockInitialValues({});
    final api = _Api();
    await (await launch(api)).read(collectionsProvider.future);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys().where((k) => k.startsWith('mac_')), isEmpty);
    api.off = true;
    final c = await launch(api, up: false);
    await expectLater(c.read(collectionsProvider.future), throwsException);
  });
}
