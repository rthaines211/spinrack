import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../config/flavor.dart';
import '../config/platform.dart';
import '../models/server_source.dart';
import '../services/cloud/cloud_drive.dart' show CloudTokenStore;
import 'providers.dart';

const _sourcesKey = 'server_sources';
const _activeSourceKey = 'active_source_id';
const _credentialPrefix = 'source_cred_';
// The Mac app is unsandboxed with no keychain-access-groups entitlement, so
// the data protection keychain (the plugin's macOS default) fails with -34018.
const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    mOptions: MacOsOptions(
        accountName: macKeychainAccount, useDataProtectionKeyChain: false));

/// The push-registration key baked in by `make ipad` (read from the server's
/// register_secret on the build Mac), so a reinstall needs no typing. Seeds a
/// fresh install and fills in a keyless default source on an existing one;
/// a key set in Settings → API Key wins. (Clearing it there only lasts until
/// the next launch of a build that carries a built-in key.)
/// ponytail: the secret ships inside the app; fine for a sideloaded,
/// own-devices-only build.
@visibleForTesting
String builtInApiKey = const String.fromEnvironment('PUSH_API_KEY');

/// Which saved source is the server this Mac runs.
const macOwnSourcePref = 'mac_own_source_id';

/// The source for the server this Mac runs, or null when none is saved.
ServerSource? findMacOwnSource(List<ServerSource> sources, String? savedId) =>
    sources.where((s) => s.id == savedId).firstOrNull ??
    // Before the pref existed, the default source followed the server.
    sources
        .where((s) =>
            s.isDefault &&
            (s.baseUrl.isEmpty ||
                (s.type == SourceType.custom &&
                    s.baseUrl.startsWith('http://127.0.0.1:'))))
        .firstOrNull;

/// [s] with no login. The Mac's own source is like this whenever its server
/// isn't known to be up: another app can take the port, and must not be sent
/// the password.
ServerSource withoutLogin(ServerSource s) => ServerSource(
      id: s.id,
      name: s.name,
      type: s.type,
      baseUrl: s.baseUrl,
      authType: AuthType.none,
      isDefault: s.isDefault,
    );

typedef SourceCredentials = ({String? password, String? apiKey, String? catalogPath});

/// Every saved source's secrets from secure storage, keyed by source id.
/// `toJson` leaves them out of SharedPreferences, so main() reads them before
/// runApp and overrides [sourceCredentialsProvider] with the result: then
/// [SourceListNotifier.build] returns complete sources synchronously, and the
/// launch drain, download-journal restore, first cover sweep and first scan
/// poll all send real auth.
///
/// A source whose secrets couldn't be read has no entry: iOS keeps the
/// keychain shut while the device is locked, and can start the app then.
/// [SourceListNotifier] keeps what is saved for it and reads it again later.
Future<Map<String, SourceCredentials>> readSourceCredentials(
    SharedPreferences prefs) async {
  final raw = prefs.getString(_sourcesKey);
  if (raw == null) return const {};
  final creds = <String, SourceCredentials>{};
  try {
    for (final e in jsonDecode(raw) as List<dynamic>) {
      final id = (e as Map<String, dynamic>)['id'] as String;
      final read = await _readSecrets(id);
      if (read != null) creds[id] = read;
    }
  } catch (e) {
    debugPrint('readSourceCredentials failed: $e');
  }
  return creds;
}

/// One source's secrets, or null when the keychain won't give them now. (One
/// that was never saved is a null inside the record.) A locked or broken
/// keychain must not stop the app launching.
Future<SourceCredentials?> _readSecrets(String id) async {
  try {
    // All three at once: the app's first page waits for them.
    final read = await Future.wait([
      for (final part in const ['password', 'apiKey', 'catalogPath'])
        _secureStorage.read(key: '$_credentialPrefix${id}_$part')
    ]);
    return (password: read[0], apiKey: read[1], catalogPath: read[2]);
  } catch (e) {
    debugPrint('reading the login of $id failed: $e');
    return null;
  }
}

/// Overridden in main() with [readSourceCredentials]; empty by default (tests,
/// fresh installs).
final sourceCredentialsProvider =
    Provider<Map<String, SourceCredentials>>((ref) => const {});

/// The ids of sources whose saved secrets couldn't be read yet. Kept by
/// [SourceListNotifier].
final unreadLoginsProvider = Provider<Set<String>>((ref) => {});

/// [s] has a login or a catalog path that is saved but not read yet, so its
/// server can't be asked for anything.
bool isWaitingForLogin(Set<String> unread, ServerSource s) =>
    unread.contains(s.id) &&
    (s.authType != AuthType.none ||
        s.type == SourceType.opds ||
        s.type.isCloud);

class SourceListNotifier extends Notifier<List<ServerSource>> {
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  /// A secret these lack here may still be in the keychain, so [_persist]
  /// doesn't delete it.
  Set<String> get _unread => ref.read(unreadLoginsProvider);

  /// Reads what the keychain refused at launch. Called at launch and whenever
  /// the app comes to the front, because the device is unlocked then.
  Future<void> readMissingLogins() async {
    for (final id in _unread.toList()) {
      final read = await _readSecrets(id);
      // Someone can have signed in, or removed it, while this was reading.
      if (!ref.mounted) return;
      if (read == null || !_unread.remove(id)) continue;
      state = [
        for (final s in state)
          s.id == id
              ? s.copyWith(
                  password: s.password ?? read.password,
                  apiKey: s.apiKey ?? read.apiKey,
                  catalogPath: s.catalogPath ?? read.catalogPath,
                )
              : s,
      ];
    }
  }

  @override
  List<ServerSource> build() {
    final raw = _prefs.getString(_sourcesKey);
    if (raw != null) {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => ServerSource.fromJson(e as Map<String, dynamic>))
          .toList();
      if (list.isNotEmpty) {
        final own = isMac
            ? findMacOwnSource(list, _prefs.getString(macOwnSourcePref))
            : null;
        final creds = ref.read(sourceCredentialsProvider);
        // Not the Mac's own source: its login comes from the server.
        _unread.addAll([
          for (final s in list)
            if (!creds.containsKey(s.id) && s.id != own?.id) s.id,
        ]);
        final sources = _withCredentials(list);
        // MacServerNotifier fills its login in once the server is up.
        return own == null
            ? sources
            : [for (final s in sources) s.id == own.id ? withoutLogin(s) : s];
      }
    }
    // Seed with default custom backend source
    final config = ref.read(serverConfigProvider);
    var defaultSource = ServerSource.createDefault(url: config.serverUrl);
    if (builtInApiKey.isNotEmpty) {
      defaultSource = defaultSource.copyWith(
          authType: AuthType.apiKey, apiKey: builtInApiKey);
    }
    _persist([defaultSource]);
    return [defaultSource];
  }

  List<ServerSource> _withCredentials(List<ServerSource> sources) {
    final creds = ref.read(sourceCredentialsProvider);
    final updated = [
      for (final s in sources)
        s.copyWith(
          password: creds[s.id]?.password ?? s.password,
          apiKey: creds[s.id]?.apiKey ?? s.apiKey,
          catalogPath: creds[s.id]?.catalogPath ?? s.catalogPath,
        ),
    ];
    // An install over an older build keeps its saved sources, so the seed
    // above never runs: give a keyless default source the built-in key too.
    var seeded = false;
    if (builtInApiKey.isNotEmpty) {
      for (var i = 0; i < updated.length; i++) {
        final s = updated[i];
        // Only a keyless Gutter default: never over a login the user typed.
        if (s.isDefault &&
            s.type == SourceType.custom &&
            s.authType == AuthType.none &&
            (s.apiKey ?? '').isEmpty) {
          updated[i] =
              s.copyWith(authType: AuthType.apiKey, apiKey: builtInApiKey);
          seeded = true;
        }
      }
    }
    if (seeded) _persist(updated);
    return updated;
  }

  void add(ServerSource source) {
    state = [...state, source];
    _persist(state);
  }

  /// [updated] is the whole source: a secret it lacks is removed. With
  /// [sameLogin], for a change that isn't about the login, one that couldn't be
  /// read stays saved.
  void edit(String id, ServerSource updated, {bool sameLogin = false}) {
    if (!sameLogin) _unread.remove(id);
    state = [
      for (final s in state)
        if (s.id == id) updated else s,
    ];
    _persist(state);
  }

  void remove(String id) {
    _unread.remove(id);
    state = state.where((s) => s.id != id).toList();
    _persist(state);
    _secureStorage.delete(key: '$_credentialPrefix${id}_password');
    _secureStorage.delete(key: '$_credentialPrefix${id}_apiKey');
    _secureStorage.delete(key: '$_credentialPrefix${id}_catalogPath');
    const CloudTokenStore().delete(id).ignore();
  }

  /// Makes [server] (type, URL, credentials) the default source, keeping its
  /// id so the mirror and downloads stay put. Used by onboarding.
  void setDefaultServer(ServerSource server) {
    _defaultLoginIsNew();
    state = [
      for (final s in state)
        if (s.isDefault)
          ServerSource(
            id: s.id,
            name: server.type != SourceType.custom
                ? server.type.label
                : server.name == 'My Server'
                    ? s.name
                    : server.name, // the Mac's, from a scanned code
            type: server.type,
            baseUrl: server.baseUrl,
            authType: server.authType,
            username: server.username,
            password: server.password,
            apiKey: server.apiKey,
            catalogPath: server.catalogPath,
            isDefault: true,
          )
        else
          s,
    ];
    _persist(state);
  }

  /// Sets (or, when empty, clears) the default server's API key. The server
  /// requires it to register this device for push notifications.
  void updateDefaultApiKey(String key) {
    _defaultLoginIsNew();
    state = [
      for (final s in state)
        if (s.isDefault)
          ServerSource(
            id: s.id,
            name: s.name,
            type: s.type,
            baseUrl: s.baseUrl,
            authType: key.isEmpty ? AuthType.none : AuthType.apiKey,
            apiKey: key.isEmpty ? null : key,
            isDefault: true,
          )
        else
          s,
    ];
    _persist(state);
  }

  /// Sets the default server's Basic credentials (the password goes to secure
  /// storage via [_persist]).
  void updateDefaultBasicAuth(String username, String password) {
    _defaultLoginIsNew();
    state = [
      for (final s in state)
        if (s.isDefault)
          ServerSource(
            id: s.id,
            name: s.name,
            type: s.type,
            baseUrl: s.baseUrl,
            authType: AuthType.basic,
            username: username,
            password: password,
            isDefault: true,
          )
        else
          s,
    ];
    _persist(state);
  }

  void _defaultLoginIsNew() => _unread
      .removeAll([for (final s in state) if (s.isDefault) s.id]);

  void _persist(List<ServerSource> sources) {
    _prefs.setString(
      _sourcesKey,
      jsonEncode(sources.map((s) => s.toJson()).toList()),
    );
    // Persist credentials in secure storage
    for (final s in sources) {
      final secrets = {
        'password': s.password,
        'apiKey': s.apiKey,
        'catalogPath': s.catalogPath,
      };
      for (final MapEntry(key: name, :value) in secrets.entries) {
        final key = '$_credentialPrefix${s.id}_$name';
        if (value != null) {
          _secureStorage.write(key: key, value: value);
        } else if (!_unread.contains(s.id)) {
          _secureStorage.delete(key: key);
        }
      }
    }
  }
}

final sourceListProvider =
    NotifierProvider<SourceListNotifier, List<ServerSource>>(
        SourceListNotifier.new);

class ActiveSourceNotifier extends Notifier<String> {
  @override
  String build() {
    final prefs = ref.read(sharedPrefsProvider);
    return prefs.getString(_activeSourceKey) ?? 'default';
  }

  void select(String sourceId) {
    state = sourceId;
    ref.read(sharedPrefsProvider).setString(_activeSourceKey, sourceId);
  }
}

final activeSourceIdProvider =
    NotifierProvider<ActiveSourceNotifier, String>(ActiveSourceNotifier.new);

/// Derived provider: the currently active ServerSource object.
final activeSourceProvider = Provider<ServerSource>((ref) {
  final sources = ref.watch(sourceListProvider);
  final activeId = ref.watch(activeSourceIdProvider);
  return sources.firstWhere(
    (s) => s.id == activeId,
    orElse: () => sources.first,
  );
});

/// Helper to generate a UUID for new sources.
String generateSourceId() => const Uuid().v4();
