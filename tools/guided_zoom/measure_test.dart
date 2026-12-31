import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader_app/services/panel_detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the app's own rules over what `run_model.py` left in $PAGES and writes
/// before.json and after.json there, for `score.py`. See README.md.
void main() {
  test('panels for every page', () {
    final dir = Directory(Platform.environment['PAGES']!);
    final before = <String, Object>{}, after = <String, Object>{};
    List<List<double>> plain(List<dynamic> a) => [for (final r in a) [r.left, r.top, r.right, r.bottom]];
    final clock = Stopwatch();
    for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.raw'))) {
      final name = f.uri.pathSegments.last.replaceAll('.raw', '');
      final all = f.readAsBytesSync().buffer.asFloat32List();
      final w = all[0].toInt(), h = all[1].toInt(), raw = Float32List.sublistView(all, 2);
      final rgba = File('${dir.path}/$name.rgba').readAsBytesSync();
      before[name] = plain(panelsFromRaw(raw, width: w, height: h));
      clock.start();
      after[name] = plain(checkedPanels(raw, rgba, width: w, height: h));
      clock.stop();
    }
    File('${dir.path}/before.json').writeAsStringSync(jsonEncode(before));
    File('${dir.path}/after.json').writeAsStringSync(jsonEncode(after));
    // ignore: avoid_print
    print('${after.length} pages, ${clock.elapsedMilliseconds / after.length} ms each');
  });
}
