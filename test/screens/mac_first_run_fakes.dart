import 'dart:async';

import 'package:flutter/services.dart';
import 'package:comic_reader_app/services/mac_server.dart';

MacServerStatus macStatus({
  String state = 'stopped',
  List<MacFolder> folders = const [],
  List<String> urls = const [],
  int scanned = 0,
  int total = 0,
  String password = 'secret-pw',
  int port = 18081,
  String detail = '',
  String? problem,
  int? suggestedPort,
  bool loginNeedsApproval = false,
}) =>
    MacServerStatus(
      state: state,
      detail: detail,
      port: port,
      password: password,
      urls: urls,
      folders: folders,
      scanned: scanned,
      total: total,
      launchAtLogin: false,
      loginNeedsApproval: loginNeedsApproval,
      suggestedPort: suggestedPort,
      problem: problem,
    );

/// A [MacServer] with no channel behind it: [push] stands in for Swift.
class FakeMacServer extends MacServer {
  FakeMacServer(this.current);

  MacServerStatus current;
  final _ctrl = StreamController<MacServerStatus>.broadcast();
  final removed = <String>[];
  final keys = <String>[];
  final launchAtLogin = <bool>[];

  /// Makes [setLaunchAtLogin] throw, as when macOS refuses the login item.
  bool refuseLogin = false;

  /// Why Add Folder… fails, when it does.
  String? refuseFolder;

  /// The next Add Folder… result.
  MacFolder? nextFolder;

  void push(MacServerStatus s) {
    current = s;
    _ctrl.add(s);
  }

  @override
  Stream<MacServerStatus> get changes => _ctrl.stream;

  @override
  void dispose() => _ctrl.close();

  @override
  Future<MacServerStatus> status() async => current;

  @override
  Future<MacServerStatus?> addFolder() async {
    if (refuseFolder case final why?) {
      throw PlatformException(code: 'addFolder', message: why);
    }
    final f = nextFolder;
    if (f == null) return null;
    push(macStatus(folders: [...current.folders, f]));
    return current;
  }

  @override
  Future<MacServerStatus?> addFolders(List<String> paths) async {
    calls.add('add ${paths.join(', ')}');
    push(macStatus(state: current.state, urls: current.urls, folders: [
      ...current.folders,
      for (final p in paths) MacFolder(path: p, online: true, hasComics: true),
    ]));
    return current;
  }

  /// Drags from Finder, and whether the page in front takes them.
  final dragging = StreamController<MacDrag>.broadcast();
  bool takesDrops = false;

  @override
  Stream<MacDrag> get drags => dragging.stream;

  @override
  Future<void> takeDrops(bool on) async => takesDrops = on;

  /// Whether the page in front has covers that take a picture.
  bool takesPictures = false;

  @override
  Future<void> takePictures(bool on) async => takesPictures = on;

  /// What is picked in the next file picker; null is Cancel.
  String? nextFile;

  @override
  Future<String?> chooseFile(MacFileFor what) async {
    calls.add('choose ${what.name}');
    return nextFile;
  }

  /// Whether this macOS has a Network window.
  bool network = true;

  @override
  Future<bool> showNetwork() async {
    calls.add('network');
    return network;
  }

  @override
  Future<void> removeFolder(String path) async {
    removed.add(path);
    push(macStatus(
        folders: [for (final f in current.folders) if (f.path != path) f]));
  }

  /// The buttons pressed, in order.
  final calls = <String>[];

  @override
  Future<void> start() async => calls.add('start');

  @override
  Future<void> useFolderAbove(String path) async => calls.add('above $path');

  /// What opening a backup says; null is Cancel.
  String? backupSays;
  bool refuseBackup = false;

  @override
  Future<String?> restoreBackup({required bool keepPlaces}) async {
    calls.add('restore $keepPlaces');
    if (refuseBackup) {
      throw PlatformException(code: 'restoreBackup', message: 'No library in it.');
    }
    return backupSays;
  }

  @override
  Future<void> restart() async => calls.add('restart');

  @override
  Future<void> retry() async => calls.add('retry');

  @override
  Future<void> showLogs() async => calls.add('showLogs');

  @override
  Future<void> setPort(int port) async => calls.add('setPort $port');

  @override
  Future<void> openSettings(MacSettingsPane pane) async =>
      calls.add('settings ${pane.name}');

  @override
  Future<void> revealInFinder(String path) async => calls.add('reveal $path');

  @override
  Future<void> closeWindow() async => calls.add('close');

  @override
  Future<void> showWindow() async => calls.add('show');

  @override
  Future<Uint8List> qrCode(String text) async => Uint8List.fromList(_png);

  @override
  Future<void> setComicVineKey(String key) async => keys.add(key);

  @override
  Future<void> setLaunchAtLogin(bool on) async {
    launchAtLogin.add(on);
    if (refuseLogin) throw PlatformException(code: 'setLaunchAtLogin');
  }

  @override
  Future<bool> hasComicVineKey() async => keys.isNotEmpty;

  @override
  Future<void> openUrl(String url) async {}
}

/// A 1×1 transparent PNG.
const _png = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0xDA, 0x63, 0x60, 0x00, 0x02, 0x00,
  0x00, 0x05, 0x00, 0x01, 0xE9, 0xFA, 0xDC, 0xD8, 0x00, 0x00, 0x00, 0x00,
  0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];
