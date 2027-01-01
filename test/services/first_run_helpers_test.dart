import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/services/comicvine_key.dart';
import 'package:comic_reader_app/services/mac_sample.dart';
import 'package:comic_reader_app/services/scan_time.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the key is found in whatever was pasted', () {
    const key = '0123456789abcdef0123456789abcdef01234567';
    for (final pasted in [
      key,
      '  $key\n',
      'Your API key: $key',
      'Your API key:\n\n$key\n\nCopyright 2026',
      'https://comicvine.gamespot.com/api/issues/?api_key=$key&format=json',
      '"$key"',
      '${key.substring(0, 20)} ${key.substring(20)}',
      '${key.substring(0, 20)}\n${key.substring(20)}',
      '\u200B$key\uFEFF',
    ]) {
      expect(pickVineKey(pasted), key, reason: pasted);
    }
    // Nothing like a key: ComicVine is asked about what was typed.
    expect(pickVineKey(' abc '), 'abc');
    expect(pickVineKey(''), '');
    // Longer than a key isn't one with something cut off.
    expect(pickVineKey('${key}ab'), '${key}ab');
  });

  test('time left comes with the first series and follows the pace', () {
    final t = ScanTimer();
    final start = DateTime(2026);
    String? at(int seconds, int scanned, [int total = 100]) => t.left(
        scanned: scanned,
        total: total,
        now: start.add(Duration(seconds: seconds)));
    expect(at(0, 0), isNull);
    expect(at(5, 0), isNull); // nothing to go by
    expect(at(6, 2), 'About 5 minutes left');
    expect(at(60, 50), 'About 1 minute left');
    expect(at(90, 90), 'Less than a minute left');
    expect(at(95, 100), isNull);
    t.reset();
    expect(at(300, 40), isNull);
    expect(at(310, 41), 'About 10 minutes left'); // from where it was first seen
    expect(timeLeft(const Duration(minutes: 58)), 'About 1 hour left');
    expect(timeLeft(const Duration(hours: 3)), 'About 3 hours left');
  });

  test('the sample is a folder with its series in it, whole, once', () async {
    isMac = true;
    final dir = await Directory.systemTemp.createTemp('sample');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(paths, (_) async => dir.path);
    addTearDown(() {
      isMac = false;
      m.setMockMethodCallHandler(paths, null);
      dir.deleteSync(recursive: true);
    });
    final root = await writeMacSample();
    final files = Directory(root).listSync(recursive: true).whereType<File>();
    expect(files.single.path, endsWith('/Pepper&Carrot/Pepper&Carrot 001.cbz'));
    final made = files.single.lastModifiedSync();
    expect(files.single.lengthSync(),
        File('assets/sample/pepper_carrot_001.cbz').lengthSync());
    expect(await writeMacSample(), root);
    expect(files.single.lastModifiedSync(), made);
    // One that was cut short is written again.
    files.single.writeAsBytesSync([1, 2]);
    await writeMacSample();
    expect(files.single.lengthSync(), greaterThan(1000));
  });
}
