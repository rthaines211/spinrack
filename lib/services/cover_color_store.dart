import 'dart:convert';
import 'dart:io';

import 'cover_color.dart';

/// Cover colors already worked out, in one small JSON file per source
/// (`cache/<sourceId>/cover_colors.json`), so a cover is read once. Keyed by a
/// hash of the cover's URL: the URL changes when the server's cover does, and
/// some carry an API key, which must not land in a plain file.
class CoverColorStore {
  CoverColorStore(this.path, {this.maxEntries = 3000});

  final String path;
  final int maxEntries;

  late final Map<String, CoverColor> _colors = _load();
  Future<void> _writes = Future.value();

  CoverColor? operator [](String url) => _colors[_key(url)];

  /// Saves [color]; the returned future completes once it is on disk.
  Future<void> put(String url, CoverColor color) {
    final key = _key(url);
    // Re-added at the end, so the oldest entries go first.
    _colors
      ..remove(key)
      ..[key] = color;
    while (_colors.length > maxEntries) {
      _colors.remove(_colors.keys.first);
    }
    return _writes = _writes.then((_) => _write());
  }

  Map<String, CoverColor> _load() {
    try {
      final json = jsonDecode(File(path).readAsStringSync()) as Map;
      return {
        for (final e in json.entries)
          '${e.key}': ?CoverColor.fromJson(e.value),
      };
    } catch (_) {
      return {}; // none yet, or unreadable: the covers are read again
    }
  }

  Future<void> _write() async {
    try {
      final tmp = File('$path.tmp');
      await tmp.parent.create(recursive: true);
      await tmp.writeAsString(jsonEncode(_colors));
      await tmp.rename(path);
    } catch (_) {
      // Best effort: the color is worked out again next launch.
    }
  }

  /// FNV-1a, 64 bit.
  static String _key(String url) {
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode(url)) {
      h = (h ^ b) * 0x100000001b3;
    }
    return h.toRadixString(16);
  }
}
