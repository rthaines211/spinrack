import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/source_provider.dart';

// iOS can start the app while the device is locked, and then refuses every
// keychain read. The logins must still be there afterwards.

class _Keychain extends TestFlutterSecureStoragePlatform {
  _Keychain(super.data);
  bool locked = false;

  /// Only this source's reads fail.
  String? broken;

  @override
  Future<String?> read(
      {required String key, required Map<String, String> options}) {
    if (locked || (broken != null && key.contains(broken!))) {
      throw PlatformException(
          code: 'Unexpected security result code', details: -25308);
    }
    return super.read(key: key, options: options);
  }
}

const _lcs = ServerSource(
    id: 'default',
    name: 'My Server',
    type: SourceType.custom,
    baseUrl: 'http://lcs.local',
    authType: AuthType.basic,
    username: 'me',
    isDefault: true);
const _komga = ServerSource(
    id: 'k',
    name: 'Komga',
    type: SourceType.komga,
    baseUrl: 'https://komga.local',
    authType: AuthType.apiKey);
const _opds = ServerSource(
    id: 'o',
    name: 'OPDS',
    type: SourceType.opds,
    baseUrl: 'https://opds.local',
    authType: AuthType.none);

const _saved = {
  'source_cred_default_password': 'pw',
  'source_cred_k_apiKey': 'key',
  'source_cred_o_catalogPath': '/opds/secret',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Keychain keychain;

  setUp(() {
    keychain = _Keychain({..._saved});
    FlutterSecureStoragePlatform.instance = keychain;
    SharedPreferences.setMockInitialValues({
      'server_sources':
          jsonEncode([for (final s in [_lcs, _komga, _opds]) s.toJson()]),
    });
  });

  /// As main() starts the app.
  Future<ProviderContainer> launch({bool locked = false}) async {
    keychain.locked = locked;
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      sourceCredentialsProvider
          .overrideWithValue(await readSourceCredentials(prefs)),
    ]);
    addTearDown(c.dispose);
    c.read(sourceListProvider);
    return c;
  }

  ServerSource source(ProviderContainer c, String id) =>
      c.read(sourceListProvider).firstWhere((s) => s.id == id);

  test('a locked start, then unlocked: every login is back', () async {
    final c = await launch(locked: true);
    expect(source(c, 'default').password, isNull);
    expect(isWaitingForLogin(c.read(unreadLoginsProvider), source(c, 'o')),
        isTrue);

    keychain.locked = false;
    await c.read(sourceListProvider.notifier).readMissingLogins();
    expect(source(c, 'default').password, 'pw');
    expect(source(c, 'k').apiKey, 'key');
    expect(source(c, 'o').catalogPath, '/opds/secret');
    expect(c.read(unreadLoginsProvider), isEmpty);
    expect(keychain.data, _saved);
  });

  test('still locked: nothing changes, and the next try works', () async {
    final c = await launch(locked: true);
    await c.read(sourceListProvider.notifier).readMissingLogins();
    expect(c.read(unreadLoginsProvider), {'default', 'k', 'o'});
    keychain.locked = false;
    await c.read(sourceListProvider.notifier).readMissingLogins();
    expect(source(c, 'k').apiKey, 'key');
  });

  test('editing one server after a locked start keeps the others', () async {
    final c = await launch(locked: true);
    c.read(sourceListProvider.notifier).edit(
        'default', _lcs.copyWith(password: 'new'));
    await pumpEventQueue();
    expect(keychain.data, {..._saved, 'source_cred_default_password': 'new'});

    // And what was typed isn't replaced by what was saved.
    keychain.locked = false;
    await c.read(sourceListProvider.notifier).readMissingLogins();
    expect(source(c, 'default').password, 'new');
    expect(source(c, 'k').apiKey, 'key');
  });

  test('adding a server, or a change beside the login, keeps them all',
      () async {
    final c = await launch(locked: true);
    final list = c.read(sourceListProvider.notifier);
    list.add(const ServerSource.local(id: 'l'));
    list.edit('k', _komga.copyWith(name: 'Attic'), sameLogin: true);
    await pumpEventQueue();
    expect(keychain.data, _saved);
  });

  test('one unreadable login does not lose the ones after it', () async {
    keychain.broken = 'default';
    final c = await launch();
    expect(source(c, 'k').apiKey, 'key');
    expect(c.read(unreadLoginsProvider), {'default'});
  });

  for (final locked in [false, true]) {
    final when = locked ? 'after a locked start' : 'after a normal start';

    test('a login someone removes goes away, $when', () async {
      final c = await launch(locked: locked);
      c.read(sourceListProvider.notifier).edit('default', withoutLogin(_lcs));
      await pumpEventQueue();
      expect(keychain.data, isNot(contains('source_cred_default_password')));

      keychain.locked = false;
      await c.read(sourceListProvider.notifier).readMissingLogins();
      expect(source(c, 'default').password, isNull);
      expect(source(await launch(), 'default').password, isNull);
    });

    test('a server someone removes takes its login along, $when', () async {
      final c = await launch(locked: locked);
      c.read(sourceListProvider.notifier).remove('k');
      await pumpEventQueue();
      expect(keychain.data.keys,
          {'source_cred_default_password', 'source_cred_o_catalogPath'});
    });

    test('a password in place of an API key deletes the key, $when', () async {
      keychain.data['source_cred_default_apiKey'] = 'old';
      final c = await launch(locked: locked);
      c.read(sourceListProvider.notifier).updateDefaultBasicAuth('me', 'pw2');
      await pumpEventQueue();
      expect(keychain.data, {..._saved, 'source_cred_default_password': 'pw2'});
    });
  }
}
