import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// A comics folder the Mac app's server reads; [online] is false while its
/// share isn't mounted (the server then waits instead of starting).
class MacFolder {
  final String path;
  final bool online;
  final bool writable;

  /// Whether any comic file is in it at any depth; null while the Mac is
  /// still checking (or the folder is offline).
  final bool? hasComics;

  /// Whether it is on a network share, which LCS can connect again.
  final bool share;

  /// Whether LCS is connecting it right now.
  final bool connecting;

  /// Why it is offline, when LCS knows: 'silent' (connected, but it doesn't
  /// answer), 'login' (macOS has no login for it), 'unreachable', 'failed' or
  /// 'ejected'.
  final String? why;

  /// Comics lie in it and it has no folders: maybe one series, not a library.
  final bool loose;

  /// Who doesn't let LCS read it: 'privacy' (macOS asks the user first) or
  /// 'permissions' (the folder's own). Null when it can be read, and until the
  /// Mac has looked.
  final String? denied;

  /// While it is offline: since when, and when it last answered. Null when LCS
  /// doesn't know.
  final DateTime? offlineSince, lastSeen;
  const MacFolder({
    required this.path,
    required this.online,
    this.writable = true,
    this.hasComics,
    this.share = false,
    this.connecting = false,
    this.why,
    this.loose = false,
    this.denied,
    this.offlineSince,
    this.lastSeen,
  });

  /// The folder this one is in, or null where that is no place for a comics
  /// library: a disk's top, a home folder, or one of the Mac's own folders.
  String? get above {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    parts.removeLast();
    final least = switch (parts.firstOrNull) {
      'Users' => 3, // /Users/me/Comics
      'Volumes' => 2, // /Volumes/NAS
      _ => 1,
    };
    if (parts.length < least) return null;
    if (parts.first == 'Users' &&
        parts.length == 3 &&
        const {'Desktop', 'Documents', 'Downloads', 'Library'}
            .contains(parts[2])) {
      return null;
    }
    return '/${parts.join('/')}';
  }
}

/// One of the networks this Mac is on, with the server's address there.
class MacNetwork {
  final String id;

  /// "Wi-Fi", "Ethernet", "VPN".
  final String name;
  final String url;
  final bool vpn;

  /// The Mac's own name instead of a number: it stays right when the router
  /// gives the Mac a new number. Never the one used until it's picked.
  final bool lasting;

  /// The one the scan code uses.
  final bool used;
  const MacNetwork(
      {required this.id,
      required this.name,
      required this.url,
      this.vpn = false,
      this.lasting = false,
      this.used = false});

  /// A tunnel with one of the numbers Tailscale gives out (100.64.0.0/10). A
  /// few other VPNs use them too, so what LCS says has to be right for those.
  bool get tailscale {
    final n = [for (final p in Uri.parse(url).host.split('.')) int.tryParse(p)];
    return vpn &&
        id.startsWith('utun') &&
        n.length == 4 &&
        n[0] == 100 &&
        (n[1] ?? 0) >= 64 &&
        (n[1] ?? 0) < 128;
  }

  /// [name], or Tailscale for its tunnel: Swift calls every tunnel "VPN".
  String get shownName => tailscale ? 'Tailscale' : name;
}

/// Go's zero time means that there was no scan yet.
DateTime? _scanTime(String? text) {
  final at = DateTime.tryParse(text ?? '');
  return at == null || at.year < 2000 ? null : at;
}

DateTime? _at(Object? ms) =>
    ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;

/// The pages of System Settings that LCS sends people to: Login Items, Files &
/// Folders, the firewall, Storage and LCS's own under Notifications.
enum MacSettingsPane { login, folders, firewall, storage, notifications }

/// What LCS sends a notification about.
enum MacNotice { problems, newComics, newDevices }

/// The bundled server's state, as `ServerSupervisor.status()` reports it.
class MacServerStatus {
  final String state;
  final String detail;

  /// The port the server answers on (`activePort`; the saved one when it
  /// hasn't started).
  final int port;
  final String password;

  /// The password that only reads, for guests; null when there is none.
  final String? guestPassword;
  final List<String> urls;
  final List<MacNetwork> networks;
  final List<MacFolder> folders;
  final int scanned, total;
  final bool launchAtLogin;

  /// Whether other devices can find this Mac's LCS by name on the network.
  final bool announced;

  /// LCS keeps this Mac awake while it serves and is plugged in.
  final bool keepAwake;

  /// Whether LCS stays in the Dock when its window is closed.
  final bool keepDockIcon;

  final bool notifyProblems, notifyNewComics, notifyNewDevices;

  /// What this Mac is called; empty when macOS doesn't say.
  final String macName;

  /// Why the server is still starting after a minute: 'silent' (no answer yet)
  /// or 'preparing' (it says so itself, as after an update). Else null.
  final String? slowStart;

  /// macOS doesn't show LCS's notifications: turned off in System Settings, or
  /// refused when it asked.
  final bool notificationsDenied;

  /// When the server last finished a scan; null until it has.
  final DateTime? lastScan;

  /// Starting at login was asked for, and macOS waits for the user to allow it
  /// in System Settings.
  final bool loginNeedsApproval;

  /// What the settings file is called now that LCS put it aside because it
  /// couldn't be read; null once the user has seen that.
  final String? settingsAside;
  final int? suggestedPort;

  /// Who has the port, when that is another LCS on this Mac: the person in
  /// whose account it runs, or '' when that isn't known.
  final String? portHolder;

  /// The other app that has it, when macOS says which.
  final String? portApp;

  /// Why comics can't be served: 'offline', 'port', 'crash',
  /// 'password' (the keychain won't give it), 'missing' (a part of LCS isn't in
  /// the app) or 'other'; null
  /// when they can, or when the user stopped the server.
  final String? problem;

  /// The server failed to start five times in a row, and LCS stopped trying by
  /// itself.
  final bool gaveUp;

  /// The matching data file's path; null when matching is off.
  final String? matchingData;

  /// When LCS last restarted a server that had stopped answering; null once
  /// that has been read.
  final DateTime? frozeAt;

  /// The keychain has a ComicVine key and won't give it, so nothing is looked up.
  final bool keyBlocked;

  /// How much is free on the disk the library is on, in words, while that is
  /// too little; null when there is room.
  final String? lowSpace;

  /// The version of LCS that is waiting to be installed.
  final String? update;

  /// Start Over has left a copy of what was here before.
  final bool startedOver;

  /// After [MacServer.addFolder]: the picked folders LCS had already.
  final List<({String path, bool online})> listed;

  /// After [MacServer.addFolder]: what to say when some couldn't be added. The
  /// others were.
  final ({String title, String text})? refused;

  const MacServerStatus({
    required this.state,
    required this.detail,
    required this.port,
    required this.password,
    this.guestPassword,
    required this.urls,
    this.networks = const [],
    required this.folders,
    required this.scanned,
    required this.total,
    required this.launchAtLogin,
    this.announced = false,
    this.keepAwake = false,
    this.keepDockIcon = false,
    this.notifyProblems = true,
    this.notifyNewComics = true,
    this.notifyNewDevices = true,
    this.macName = '',
    this.slowStart,
    this.notificationsDenied = false,
    this.lastScan,
    this.loginNeedsApproval = false,
    this.settingsAside,
    required this.suggestedPort,
    this.portHolder,
    this.portApp,
    this.problem,
    this.gaveUp = false,
    this.matchingData,
    this.frozeAt,
    this.keyBlocked = false,
    this.lowSpace,
    this.update,
    this.startedOver = false,
    this.listed = const [],
    this.refused,
  });

  factory MacServerStatus.fromMap(Map<Object?, Object?> m) => MacServerStatus(
        state: m['state'] as String? ?? 'stopped',
        detail: m['detail'] as String? ?? '',
        port: (m['activePort'] ?? m['port']) as int? ?? 8081,
        password: m['password'] as String? ?? '',
        guestPassword: switch (m['guestPassword']) {
          final String p when p.isNotEmpty => p,
          _ => null,
        },
        urls: [for (final u in m['urls'] as List? ?? const []) u as String],
        networks: [
          for (final n in m['networks'] as List? ?? const [])
            MacNetwork(
              id: (n as Map)['id'] as String,
              name: n['name'] as String,
              url: n['url'] as String,
              vpn: n['vpn'] as bool? ?? false,
              lasting: n['lasting'] as bool? ?? false,
              used: n['used'] as bool? ?? false,
            ),
        ],
        folders: [
          for (final f in m['folders'] as List? ?? const [])
            MacFolder(
              path: (f as Map)['path'] as String,
              online: f['online'] as bool? ?? false,
              writable: f['writable'] as bool? ?? true,
              hasComics: f['hasComics'] as bool?,
              share: f['share'] as bool? ?? false,
              connecting: f['connecting'] as bool? ?? false,
              why: f['why'] as String?,
              loose: f['loose'] as bool? ?? false,
              denied: f['denied'] as String?,
              offlineSince: _at(f['offlineSince']),
              lastSeen: _at(f['lastSeen']),
            ),
        ],
        scanned: m['scanned'] as int? ?? 0,
        total: m['total'] as int? ?? 0,
        launchAtLogin: m['launchAtLogin'] as bool? ?? false,
        announced: m['announced'] as bool? ?? false,
        keepAwake: m['keepAwake'] as bool? ?? false,
        keepDockIcon: m['keepDockIcon'] as bool? ?? false,
        notifyProblems: m['notifyProblems'] as bool? ?? true,
        notifyNewComics: m['notifyNewComics'] as bool? ?? true,
        notifyNewDevices: m['notifyNewDevices'] as bool? ?? true,
        macName: m['macName'] as String? ?? '',
        slowStart: m['slowStart'] as String?,
        notificationsDenied: m['notificationsDenied'] as bool? ?? false,
        lastScan: _scanTime(m['lastScan'] as String?),
        loginNeedsApproval: m['loginNeedsApproval'] as bool? ?? false,
        settingsAside: m['settingsAside'] as String?,
        suggestedPort: m['suggestedPort'] as int?,
        portHolder: m['portHolder'] as String?,
        portApp: m['portApp'] as String?,
        problem: m['problem'] as String?,
        gaveUp: m['gaveUp'] as bool? ?? false,
        matchingData: m['matchingData'] as String?,
        frozeAt: m['frozeAt'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch((m['frozeAt'] as num).toInt()),
        keyBlocked: m['keyBlocked'] as bool? ?? false,
        lowSpace: m['lowSpace'] as String?,
        update: m['update'] as String?,
        startedOver: m['startedOver'] as bool? ?? false,
        refused: switch (m['refused']) {
          {'title': final String title, 'text': final String text} => (
              title: title,
              text: text
            ),
          _ => null,
        },
        listed: [
          for (final f in m['listed'] as List? ?? const [])
            (
              path: (f as Map)['path'] as String,
              online: f['online'] as bool? ?? false
            ),
        ],
      );

  String get localUrl => 'http://127.0.0.1:$port';

  /// The address other devices use; null while the Mac is on no network.
  MacNetwork? get address {
    for (final n in networks) {
      if (n.used) return n;
    }
    if (networks.isNotEmpty) return networks.first;
    for (final u in urls) {
      if (!u.contains('//127.0.0.1')) return MacNetwork(id: '', name: '', url: u);
    }
    return null;
  }

  /// [address] as a number, for this Mac to try itself: macOS asks about the
  /// local network when an app looks up a name on it.
  MacNetwork? get numericAddress {
    final used = address;
    if (used == null || !used.lasting) return used;
    for (final n in networks) {
      if (!n.lasting && !n.vpn) return n;
    }
    return used;
  }

  /// The address for a device that isn't at home; null without Tailscale.
  MacNetwork? get awayAddress {
    for (final n in networks) {
      if (n.tailscale) return n;
    }
    return null;
  }

  bool get isUp => state == 'running' || state == 'scanning';
}

/// What the Mac has saved of the comic server Claude reads from; the
/// password stays in the keychain. All null when none is saved.
class MacReadingServer {
  final String? url;
  final int? issuesRead;

  /// When Claude last used it.
  final DateTime? lastUsed;

  /// False when an address is saved but the keychain won't give its password.
  final bool passwordReadable;

  /// Whether Claude may add series to queues on it.
  final bool queuesAllowed;

  /// Whether Claude may save matches on it.
  final bool matchesAllowed;

  /// Whether Claude may be shown comic pages, which then go to Anthropic.
  final bool pagesAllowed;

  /// It is this Mac's own server. The Mac then keeps the saved address and
  /// password right when they change.
  final bool own;

  /// When Connect… last had Claude open LCS's extension.
  final DateTime? connectedAt;

  /// LCS isn't where it was then, so Claude can't start it.
  final bool moved;

  /// What Claude has of LCS is from before an update, and a newer one is ready.
  final bool outdated;
  const MacReadingServer(
      {this.own = false,
      this.outdated = false,
      this.connectedAt,
      this.moved = false,
      this.url,
      this.issuesRead,
      this.lastUsed,
      this.passwordReadable = true,
      this.queuesAllowed = false,
      this.matchesAllowed = false,
      this.pagesAllowed = false});

  factory MacReadingServer.fromMap(Map map) => MacReadingServer(
        url: map['url'] as String?,
        issuesRead: map['issuesRead'] as int?,
        lastUsed: map['lastUsed'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(map['lastUsed'] as int),
        passwordReadable: map['passwordReadable'] as bool? ?? true,
        queuesAllowed: map['queuesAllowed'] as bool? ?? false,
        matchesAllowed: map['matchesAllowed'] as bool? ?? false,
        pagesAllowed: map['pagesAllowed'] as bool? ?? false,
        own: map['own'] as bool? ?? false,
        connectedAt: map['connectedAt'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(map['connectedAt'] as int),
        moved: map['moved'] as bool? ?? false,
        outdated: map['outdated'] as bool? ?? false,
      );
}

/// A place in the window that the menu bar panel asks for: `settings`, `about`,
/// `inbox`, `series` with its [id], or `scan`, a scan started there; or
/// `comic`, a file opened with LCS, whose path is the [id].
typedef MacPlaceAsked = ({String place, String? id});

/// Something dragged from Finder: [over] the window now, or, with [folders] or
/// [files], dropped on it.
typedef MacDrag = ({bool over, List<String> folders, List<String> files});

/// What [MacServer.chooseFile] asks for.
enum MacFileFor { cover, places, list }

/// The `app.spinrack/server` channel to `ServerChannel.swift`.
class MacServer {
  MacServer([this._channel = const MethodChannel('app.spinrack/server')]) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'status') {
        _changes.add(MacServerStatus.fromMap(call.arguments as Map));
      } else if (call.method == 'open') {
        final m = call.arguments as Map;
        final a = (place: m['place'] as String, id: m['id'] as String?);
        _asked.hasListener ? _asked.add(a) : _early = a;
      } else if (call.method == 'dragging') {
        _drags.add((over: call.arguments as bool, folders: const [], files: const []));
      } else if (call.method == 'dropped') {
        final m = call.arguments as Map;
        List<String> paths(String key) =>
            [for (final p in m[key] as List? ?? const []) p as String];
        _drags.add(
            (over: false, folders: paths('folders'), files: paths('files')));
      } else if (call.method == 'pictureOver') {
        final m = call.arguments as Map?;
        return pictureOver?.call(m == null ? null : _spot(m)) ?? false;
      } else if (call.method == 'pictureDropped') {
        final m = call.arguments as Map;
        pictureDropped?.call(_spot(m),
            path: m['path'] as String?, bytes: m['bytes'] as Uint8List?);
      } else if (call.method == 'unpacked') {
        final m = call.arguments as Map;
        _unpacked.add((m['done'] as int) / (m['total'] as int));
      }
    });
  }

  final MethodChannel _channel;

  static Offset _spot(Map m) => Offset(m['x'] as double, m['y'] as double);

  /// A picture is dragged over the window, here; null: it left. Answers
  /// whether something here takes it.
  bool Function(Offset? at)? pictureOver;

  /// A picture was dropped: a file, or the picture itself from a browser.
  void Function(Offset at, {String? path, Uint8List? bytes})? pictureDropped;

  /// Whether the page in front has covers that take a dropped picture.
  Future<void> takePictures(bool on) =>
      _channel.invokeMethod('takePictures', {'on': on});

  /// Opens a file picker; the path, null when it's cancelled.
  Future<String?> chooseFile(MacFileFor what) =>
      _channel.invokeMethod<String>('chooseFile', {'for': what.name});
  final _changes = StreamController<MacServerStatus>.broadcast();

  late final StreamController<MacPlaceAsked> _asked =
      StreamController<MacPlaceAsked>.broadcast(onListen: () {
    if (_early case final a?) _asked.add(a);
    _early = null;
  });

  final _unpacked = StreamController<double>.broadcast();

  /// How far [unpackComic] is, up to 1.
  Stream<double> get unpacked => _unpacked.stream;

  /// Asked for before the window's first page was there to listen.
  MacPlaceAsked? _early;

  /// What the menu bar panel opens in the window.
  Stream<MacPlaceAsked> get asked => _asked.stream;

  final _drags = StreamController<MacDrag>.broadcast();

  /// Files and folders dragged over the window, and dropped on it, while
  /// [takeDrops] is on.
  Stream<MacDrag> get drags => _drags.stream;

  /// Whether the page in front does something with a dropped folder; Finder
  /// shows it beside the pointer.
  Future<void> takeDrops(bool on) => _channel.invokeMethod('takeDrops', {'on': on});

  /// Every status the Swift side pushes (state, folders, scan progress).
  Stream<MacServerStatus> get changes => _changes.stream;

  /// Releases the channel's one handler; the instance is unusable after.
  void dispose() {
    _channel.setMethodCallHandler(null);
    _changes.close();
    _asked.close();
    _drags.close();
    _unpacked.close();
  }

  Future<MacServerStatus> status() async =>
      MacServerStatus.fromMap(await _channel.invokeMethod('status') as Map);

  /// Opens the folder picker; null when it's cancelled.
  Future<MacServerStatus?> addFolder() async {
    final m = await _channel.invokeMethod('addFolder');
    return m == null ? null : MacServerStatus.fromMap(m as Map);
  }

  /// Adds folders without a picker, as [addFolder] does with the picked ones:
  /// dropped ones, or the sample's.
  Future<MacServerStatus?> addFolders(List<String> paths) async {
    final m = await _channel.invokeMethod('addFolders', {'paths': paths});
    return m == null ? null : MacServerStatus.fromMap(m as Map);
  }

  /// Opens Finder's Network window, where a NAS and other computers are listed.
  /// False when macOS has none; Finder is in front then.
  Future<bool> showNetwork() async =>
      await _channel.invokeMethod<bool>('showNetwork') ?? false;

  Future<void> start() => _channel.invokeMethod('start');
  Future<void> stop() => _channel.invokeMethod('stop');
  Future<void> restart() => _channel.invokeMethod('restart');

  /// Looks for every offline folder again, and connects their shares.
  Future<void> retry() => _channel.invokeMethod('retry');

  /// Connects the share [path] is on, with the login macOS has saved for it.
  Future<void> reconnect(String path) =>
      _channel.invokeMethod('reconnect', {'path': path});

  /// Has Finder connect that share: it can ask for the login.
  Future<void> connectInFinder(String path) =>
      _channel.invokeMethod('connectInFinder', {'path': path});

  /// [MacServerStatus.frozeAt] has been read.
  Future<void> dismissFroze() => _channel.invokeMethod('dismissFroze');
  Future<void> removeFolder(String path) =>
      _channel.invokeMethod('removeFolder', {'path': path});

  /// Serves the folder that [path] is in instead of [path]. Throws a
  /// [PlatformException] that says why it can't.
  Future<void> useFolderAbove(String path) =>
      _channel.invokeMethod('useFolderAbove', {'path': path});

  /// Which of the Mac's networks the scan code uses, by [MacNetwork.id].
  Future<void> useNetwork(String id) =>
      _channel.invokeMethod('useNetwork', {'id': id});

  /// What macOS's own tool says about its firewall and LCS; see
  /// `firewallBlocks`.
  Future<String> firewall() async =>
      await _channel.invokeMethod<String>('firewall') ?? '';

  /// What macOS says about when this Mac sleeps; see `macSleepOf`.
  Future<String> sleepSettings() async =>
      await _channel.invokeMethod<String>('sleepSettings') ?? '';
  /// Throws, with the reason, when another app has it; the server then goes on
  /// where it is.
  Future<void> setPort(int port) =>
      _channel.invokeMethod('setPort', {'port': port});
  /// Throws a [PlatformException] if the keychain refused; the old one stays.
  Future<void> setPassword(String password) =>
      _channel.invokeMethod('setPassword', {'password': password});

  /// A password that is easy to type and hard to guess. Nothing is saved.
  Future<String> suggestPassword() async =>
      (await _channel.invokeMethod<String>('suggestPassword'))!;

  /// The password that only reads; empty turns it off. Throws when it couldn't
  /// be saved.
  Future<void> setGuestPassword(String password) =>
      _channel.invokeMethod('setGuestPassword', {'password': password});

  /// Asks where in a file panel and saves a backup of the library there. What
  /// happened, in words; null on Cancel. Throws a [PlatformException] with the
  /// reason in words.
  Future<String?> backUp() => _channel.invokeMethod<String>('backUp');

  /// Asks which backup in a file panel and puts it in the library's place, which
  /// the server keeps. [keepPlaces]: reading places newer than the backup's
  /// stay. Answers as [backUp] does.
  Future<String?> restoreBackup({required bool keepPlaces}) => _channel
      .invokeMethod<String>('restoreBackup', {'keepPlaces': keepPlaces});

  /// Makes a new password in place of one the keychain won't give, and starts
  /// the server. Throws a [PlatformException] if the keychain refused.
  Future<void> replacePassword() => _channel.invokeMethod('replacePassword');

  /// The user has seen [MacServerStatus.settingsAside]. The file stays.
  Future<void> forgetSettingsAside() =>
      _channel.invokeMethod('forgetSettingsAside');

  /// Opens a page of macOS's System Settings.
  Future<void> openSettings(MacSettingsPane pane) =>
      _channel.invokeMethod('openSettings', {'pane': pane.name});

  Future<void> setLaunchAtLogin(bool on) =>
      _channel.invokeMethod('setLaunchAtLogin', {'on': on});

  /// Lets other devices find LCS by name on the network. macOS may ask.
  Future<void> setAnnounced(bool on) =>
      _channel.invokeMethod('setAnnounced', {'on': on});
  Future<void> setKeepAwake(bool on) =>
      _channel.invokeMethod('setKeepAwake', {'on': on});
  Future<void> showLogs() => _channel.invokeMethod('showLogs');

  /// Opens a file picker for the matching data; cancelling changes nothing.
  Future<void> chooseMatchingData() =>
      _channel.invokeMethod('chooseMatchingData');
  Future<void> clearMatchingData() =>
      _channel.invokeMethod('clearMatchingData');

  /// Puts a report on the clipboard, without the password or ComicVine key.
  /// [series] and [issues]: how many the library has, which the Mac's side
  /// can't tell while the server is down. [window]: what went wrong in the
  /// window. Use `copyReport`, which fills them in.
  Future<void> copyDiagnostics(
          {int? series, int? issues, List<String> window = const []}) =>
      _channel.invokeMethod('copyDiagnostics',
          {'series': series, 'issues': issues, 'window': window});

  /// Clears LCS's library and settings, keeps a copy of them, and opens LCS
  /// again.
  Future<void> startOver() => _channel.invokeMethod('startOver');

  /// Opens the folder with those copies in Finder.
  Future<void> showStartOverCopies() =>
      _channel.invokeMethod('showStartOverCopies');

  /// Closes a file panel that is open over the window.
  Future<void> cancelFilePanel() => _channel.invokeMethod('cancelFilePanel');

  /// A PNG QR code of [text].
  Future<Uint8List> qrCode(String text) async =>
      (await _channel.invokeMethod<Uint8List>('qrCode', {'text': text}))!;

  /// Writes the pages of the comic file at [path] into the folder [dir], and
  /// says what the comic is. Throws a [PlatformException] with the reason in
  /// words. One at a time.
  Future<Map<String, dynamic>> unpackComic(String path, String dir) async =>
      jsonDecode((await _channel.invokeMethod<String>(
          'unpackComic', {'path': path, 'dir': dir}))!) as Map<String, dynamic>;

  Future<void> setKeepDockIcon(bool on) =>
      _channel.invokeMethod('setKeepDockIcon', {'on': on});

  Future<void> setNotify(MacNotice about, bool on) =>
      _channel.invokeMethod('setNotify', {'about': about.name, 'on': on});

  Future<void> stopUnpacking() => _channel.invokeMethod('stopUnpacking');

  /// The path of a comic or folder picked in a file panel; null on Cancel.
  Future<String?> chooseComic() => _channel.invokeMethod<String>('chooseComic');

  /// The path of a folder picked for the nightly copies; null on Cancel.
  Future<String?> chooseCopiesFolder() =>
      _channel.invokeMethod<String>('chooseCopiesFolder');

  /// Selects [path] in Finder, or opens its folder when the file is gone.
  Future<void> revealInFinder(String path) => revealAllInFinder([path]);

  /// Selects every one of [paths] in Finder, a window for each folder.
  Future<void> revealAllInFinder(List<String> paths) =>
      _channel.invokeMethod('revealInFinder', {'paths': paths});

  /// Saved in the keychain; empty deletes it. Restarts a running server.
  Future<void> setComicVineKey(String key) =>
      _channel.invokeMethod('setComicVineKey', {'key': key});
  Future<bool> hasComicVineKey() async =>
      await _channel.invokeMethod<bool>('hasComicVineKey') ?? false;

  Future<MacReadingServer> readingServer() async => MacReadingServer.fromMap(
      await _channel.invokeMethod('readingServer') as Map);

  /// [url] comes from `normalizeReadingUrl`. Throws a [PlatformException] if the
  /// keychain or the folder refused. After a failure the old server can still be
  /// listed without a working password; save again. [own]: see
  /// [MacReadingServer.own].
  Future<void> setReadingServer(String url, String password, int issuesRead,
          {bool own = false}) =>
      _channel.invokeMethod('setReadingServer', {
        'url': url,
        'password': password,
        'issuesRead': issuesRead,
        'own': own,
      });

  /// Throws a [PlatformException] if it couldn't all be removed; try again.
  Future<void> removeReadingServer() =>
      _channel.invokeMethod('removeReadingServer');

  /// Works at once, also for a Claude that is already open. A new address or
  /// [removeReadingServer] turns it off.
  Future<void> setQueuesAllowed(bool on) =>
      _channel.invokeMethod('setQueuesAllowed', {'on': on});

  /// Like [setQueuesAllowed], for saving matches.
  Future<void> setMatchesAllowed(bool on) =>
      _channel.invokeMethod('setMatchesAllowed', {'on': on});

  /// Like [setQueuesAllowed], for looking at comic pages. Off until someone who
  /// was told where the pages go turns it on.
  Future<void> setPagesAllowed(bool on) =>
      _channel.invokeMethod('setPagesAllowed', {'on': on});

  /// Has Claude open the extension that lets it ask LCS. Throws a [PlatformException] if Claude
  /// can't be set up (codes `noClaude`, `moveLCS`, `extension`).
  Future<void> connectClaude() => _channel.invokeMethod('connectClaude');

  /// Starts LCS as Claude does and asks it what Claude asks first: the answer, as
  /// JSON, or when not `ok` the sentence Claude would get. Null when none came.
  Future<({bool ok, String text})?> tryClaude() async {
    final m = await _channel.invokeMethod('tryClaude') as Map?;
    return m == null ? null : (ok: m['ok'] as bool, text: m['text'] as String);
  }

  /// Checks for a newer LCS, or shows the update already found.
  Future<void> checkForUpdates() => _channel.invokeMethod('checkForUpdates');

  /// Whether LCS looks for updates by itself, and when it last looked; null in
  /// a copy that doesn't update itself.
  Future<({bool automatic, DateTime? lastCheck})?> updates() async {
    final m = await _channel.invokeMethod('updates') as Map?;
    if (m == null) return null;
    final last = m['lastCheck'] as int?;
    return (
      automatic: m['automatic'] as bool? ?? false,
      lastCheck:
          last == null ? null : DateTime.fromMillisecondsSinceEpoch(last)
    );
  }

  Future<void> setUpdatesAutomatic(bool on) =>
      _channel.invokeMethod('setUpdatesAutomatic', {'on': on});

  /// The Mac's share menu for [url], under the button at [from] (in the
  /// window's own coordinates).
  Future<void> share(String url, Rect from) => _channel.invokeMethod('share', {
        'url': url,
        'rect': [from.left, from.top, from.width, from.height],
      });

  /// Opens AirDrop with [link] (`lcs://connect?…`), for one's own iPad. False
  /// when this Mac can't send by AirDrop now.
  Future<bool> airDrop(String link) async =>
      await _channel.invokeMethod<bool>('airDrop', {'link': link}) ?? false;

  /// Closes the window; the server keeps running.
  Future<void> closeWindow() => _channel.invokeMethod('closeWindow');

  /// Brings the window back, and LCS to the front.
  Future<void> showWindow() => _channel.invokeMethod('showWindow');

  /// Quits LCS, which stops the server. While it serves, the Mac asks first.
  Future<void> quit() => _channel.invokeMethod('quit');

  /// Opens an https URL in the browser, or a mailto one in the mail app (others
  /// are ignored).
  Future<void> openUrl(String url) =>
      _channel.invokeMethod('openUrl', {'url': url});
}
