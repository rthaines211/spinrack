import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../models/server_source.dart';
import '../services/connection_check.dart';
import '../services/mac_server.dart';
import '../services/mac_sleep.dart';
import 'mirror_provider.dart';
import 'providers.dart';
import 'scan_status_provider.dart';
import 'source_provider.dart';

/// The Basic username the Mac app's server is reached with (any name works;
/// the password is what the server checks).
const macServerUsername = 'spinrack';

/// The comics folders of the last scan the app knows of.
const macScannedFoldersPref = 'mac_scanned_folders';

/// [own] pointed at the running server, or null when it already is.
ServerSource? followLocalServer(ServerSource own, MacServerStatus status) {
  final next = ServerSource(
    id: own.id,
    name: own.name,
    type: SourceType.custom,
    baseUrl: status.localUrl,
    authType: AuthType.basic,
    username: macServerUsername,
    password: status.password,
    isDefault: own.isDefault,
  );
  final same = own.type == next.type &&
      own.baseUrl == next.baseUrl &&
      own.authType == next.authType &&
      own.username == next.username &&
      own.password == next.password;
  return same ? null : next;
}

/// Whether this Mac's own server is there to be asked.
final macServerUpProvider = Provider<bool>((ref) => ref.watch(macServerProvider
    .select((s) => s?.state == 'running' || s?.state == 'scanning')));

/// The one [MacServer] the app uses: a channel has a single handler, so a
/// second instance would steal the Swift updates from this one. Everything
/// (settings UI included) reads this, never `MacServer()`.
final macServerClientProvider = Provider<MacServer>((ref) {
  final server = MacServer();
  ref.onDispose(server.dispose);
  return server;
});

/// The bundled server's status on macOS (null elsewhere). LCS shows only its
/// own server: the first status selects that source, and while the server is up
/// the source follows its port and password (it has no login otherwise, see
/// [withoutLogin]). Other saved servers are never
/// changed or removed.
class MacServerNotifier extends Notifier<MacServerStatus?> {
  @override
  MacServerStatus? build() {
    if (!isMac) return null;
    final server = ref.watch(macServerClientProvider);
    final sub = server.changes.listen(_apply);
    ref.onDispose(sub.cancel);
    // Every change is pushed, so once one has come this answer is older: at launch
    // it can arrive late and leave the screen on "Starting".
    unawaited(server.status().then((s) {
      if (ref.mounted && state == null) _apply(s);
    }, onError: (Object e) {
      debugPrint('mac server status failed: $e');
    }));
    return null;
  }

  void _apply(MacServerStatus status) {
    if (!ref.mounted) return;
    final before = state;
    final scannedBefore = state?.lastScan;
    state = status;
    final own = _ownSource();
    if (!status.isUp) {
      if (own.authType != AuthType.none) {
        ref.read(sourceListProvider.notifier).edit(own.id, withoutLogin(own));
      }
      return;
    }
    final next = followLocalServer(own, status);
    if (next != null) {
      ref.read(sourceListProvider.notifier).edit(own.id, next);
    }
    unawaited(_scanChangedFolders(status));
    // A scan the server started by itself, because comics were added.
    if (status.lastScan != null && status.lastScan != scannedBefore) {
      unawaited(ref
          .read(syncEngineProvider)
          ?.sync()
          .catchError((Object e) => debugPrint('sync after a scan: $e')));
    }
    // A folder that was refused can be read now: its comics shouldn't wait for
    // the next scan.
    bool opened(MacFolder f) =>
        f.denied == null &&
        f.hasComics == true &&
        before!.folders.any((b) => b.path == f.path && b.denied != null);
    if (before != null && status.folders.any(opened)) {
      unawaited(ref.read(scanStatusProvider.notifier).startScan());
    }
  }

  bool _scanStarting = false;

  /// Scans when the comics folders aren't the ones last scanned. The server
  /// scans by itself only while its library is empty, so without this a
  /// removed folder's series stay, and an added one's don't show, until Scan
  /// Now. The list is saved, for a change made while the server was off.
  Future<void> _scanChangedFolders(MacServerStatus status) async {
    if (_scanStarting || status.folders.isEmpty) return;
    final folders = [for (final f in status.folders) f.path]..sort();
    final prefs = ref.read(sharedPrefsProvider);
    final scanned = prefs.getStringList(macScannedFoldersPref);
    if (listEquals(scanned, folders)) return;
    if (scanned != null) {
      _scanStarting = true;
      try {
        await ref.read(scanStatusProvider.notifier).startScan();
      } finally {
        _scanStarting = false;
      }
      // Try again at the next status.
      if (!ref.mounted ||
          ref.read(scanStatusProvider).phase == ScanPhase.error) {
        return;
      }
    }
    await prefs.setStringList(macScannedFoldersPref, folders);
  }

  /// This Mac's own source, selected; added (with no address yet) when the
  /// saved ones are all other servers.
  ServerSource _ownSource() {
    final prefs = ref.read(sharedPrefsProvider);
    final sources = ref.read(sourceListProvider);
    final savedId = prefs.getString(macOwnSourcePref);
    var own = findMacOwnSource(sources, savedId);
    if (own == null) {
      own = ServerSource(
        id: generateSourceId(),
        name: 'This Mac',
        type: SourceType.custom,
        baseUrl: '',
        authType: AuthType.none,
      );
      ref.read(sourceListProvider.notifier).add(own);
    }
    if (savedId != own.id) prefs.setString(macOwnSourcePref, own.id);
    if (ref.read(activeSourceProvider).id != own.id) {
      ref.read(activeSourceIdProvider.notifier).select(own.id);
    }
    return own;
  }
}

final macServerProvider =
    NotifierProvider<MacServerNotifier, MacServerStatus?>(MacServerNotifier.new);

/// Whether macOS's firewall keeps other devices from the server. Looked at when
/// the server starts, and on coming back from System Settings. False when macOS
/// doesn't say.
final macFirewallBlocksProvider = FutureProvider<bool>((ref) async {
  final up = ref.watch(macServerProvider.select((s) => s?.isUp ?? false));
  if (!up) return false;
  final back = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(back.dispose);
  try {
    return firewallBlocks(await ref.watch(macServerClientProvider).firewall());
  } catch (e) {
    debugPrint('firewall not read: $e');
    return false;
  }
}, retry: (_, _) => null);

/// Whether this Mac goes to sleep while plugged in, looked at as the firewall is.
/// Not while LCS keeps it awake.
final macSleepProvider = FutureProvider<MacSleep>((ref) async {
  const fine = (sleeps: false, laptop: false);
  final up = ref.watch(macServerProvider.select((s) => s?.isUp ?? false));
  final kept = ref.watch(macServerProvider.select((s) => s?.keepAwake ?? false));
  if (!up || kept) return fine;
  final back = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(back.dispose);
  try {
    final report = await ref.watch(macServerClientProvider).sleepSettings();
    final sleep = macSleepOf(report);
    // Changed since: if it ever sleeps again, that is news.
    if (report.isNotEmpty && !sleep.sleeps) ref.read(sleepIsFineProvider.notifier).set(false);
    return sleep;
  } catch (e) {
    debugPrint('sleep settings not read: $e');
    return fine;
  }
}, retry: (_, _) => null);

/// The user knows that this Mac sleeps, and wants it to.
class SleepIsFineNotifier extends Notifier<bool> {
  static const _pref = 'mac_sleep_is_fine';

  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_pref) ?? false;

  void set(bool on) {
    if (on == state) return;
    state = on;
    ref.read(sharedPrefsProvider).setBool(_pref, on);
  }
}

final sleepIsFineProvider =
    NotifierProvider<SleepIsFineNotifier, bool>(SleepIsFineNotifier.new);

/// Whether a ComicVine API key is saved. Invalidate it after changing the key.
final macHasKeyProvider = FutureProvider<bool>(
    (ref) => ref.watch(macServerClientProvider).hasComicVineKey(),
    retry: (_, _) => null);

/// Whether LCS can look up what a series is: it needs a ComicVine key or a
/// matching data file.
final macMatchingProvider = Provider<bool>((ref) =>
    ref.watch(macServerProvider.select((s) => s?.matchingData != null)) ||
    (ref.watch(macServerProvider.select((s) => s != null)) &&
        (ref.watch(macHasKeyProvider).value ?? false)));

/// The Mac's server has no comics folders. It stops when the last one is
/// removed, so it can't tell the app that the series are gone: this does.
/// False until the first status.
final macNoFoldersProvider = Provider<bool>((ref) =>
    isMac &&
    ref.watch(macServerProvider
        .select((s) => s != null && s.folders.isEmpty)));
