import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../config/platform.dart';
import 'widget_snapshot.dart';

/// Whether this device has the widgets: iPhone and iPad only.
bool get hasWidgets => !isAndroid && !isMac;

/// The folder the app shares with its widgets, and the calls between them
/// (`ios/Runner/WidgetBridge.swift`).
class WidgetBridge {
  const WidgetBridge(
      {this.channel = const MethodChannel('app.comic_reader/widgets')});
  final MethodChannel channel;

  /// The shared folder; null when the build has no app group.
  Future<String?> folder() => _ask<String>('folder');

  /// Has iOS draw the widgets again.
  Future<void> reload() => _ask<void>('reload');

  /// Starts taps coming to [onTap], with the one that opened the app first.
  Future<void> start(void Function(String url) onTap) async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'open') onTap(call.arguments as String);
    });
    final waiting = await _ask<String>('start');
    if (waiting != null) onTap(waiting);
  }

  Future<T?> _ask<T>(String method) async {
    try {
      return await channel.invokeMethod<T>(method);
    } on MissingPluginException {
      return null; // tests, or a platform without it
    } on PlatformException catch (e) {
      debugPrint('widgets: $method: $e');
      return null;
    }
  }
}

/// Writes what the widgets show into the shared folder: `widgets.json`, and
/// its pictures beside it in `covers/`.
class WidgetStore {
  WidgetStore(this.folder);
  final String folder;

  File get _file => File(p.join(folder, 'widgets.json'));
  Directory get _covers => Directory(p.join(folder, 'covers'));

  /// What is there now; null for nothing, or a file that can't be read.
  Future<Map<String, Object?>?> read() async {
    try {
      return jsonDecode(await _file.readAsString()) as Map<String, Object?>;
    } catch (_) {
      return null;
    }
  }

  bool hasCover(String name) => File(p.join(_covers.path, name)).existsSync();

  /// Saves a picture under [name], whole or not at all.
  Future<void> putCover(String name, Uint8List png) async {
    await _covers.create(recursive: true);
    await _replace(File(p.join(_covers.path, name)),
        (f) => f.writeAsBytes(png, flush: true));
  }

  /// Saves [snapshot] and deletes the pictures it doesn't use: a comic that was
  /// just locked leaves nothing behind. True when it changed what was there.
  Future<bool> write(Map<String, Object?> snapshot) async {
    final json = jsonEncode(snapshot);
    String? was;
    try {
      was = await _file.readAsString();
    } catch (_) {}
    if (was != json) {
      await Directory(folder).create(recursive: true);
      await _replace(_file, (f) => f.writeAsString(json, flush: true));
    }
    final used = widgetCovers(snapshot);
    if (await _covers.exists()) {
      await for (final f in _covers.list()) {
        if (!used.contains(p.basename(f.path))) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
    return was != json;
  }

  static Future<void> _replace(
      File file, Future<void> Function(File) write) async {
    final tmp = File('${file.path}.tmp');
    await write(tmp);
    await tmp.rename(file.path);
  }
}
