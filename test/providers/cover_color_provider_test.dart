import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/cover_color_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/cover_color.dart';
import 'package:comic_reader_app/services/cover_color_store.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Net extends ConnectivityNotifier {
  @override
  bool build() => false;
  void online() => state = true;
}

/// A solid red cover, 300×450.
Future<Uint8List> _redCover() async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 300, 450),
      Paint()..color = const Color(0xFFC02020));
  final image = await rec.endRecording().toImage(300, 450);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _Net net;
  setUp(() => dir = Directory.systemTemp.createTempSync('cover_color'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<ProviderContainer> container(
      Map<String, ImageProvider Function()> images,
      {Map<String, String> paths = const {}}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    net = _Net();
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      docsDirProvider.overrideWith((ref) => dir.path),
      connectivityProvider.overrideWith(() => net),
      issueCoverPathsProvider.overrideWith((ref) => Stream.value(paths)),
      coverColorImageProvider.overrideWith((ref, url) => images[url]!()),
    ]);
    addTearDown(c.dispose);
    c.listen(connectivityProvider, (_, _) {});
    return c;
  }

  Future<CoverColor> read(ProviderContainer c, String id) async {
    final sub = c.listen(coverColorProvider(id), (_, _) {});
    addTearDown(sub.close);
    final end = DateTime.now().add(const Duration(seconds: 20));
    while (sub.read().value == null) {
      if (DateTime.now().isAfter(end)) fail('no color for $id');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return sub.read().value!;
  }

  test('reads the cover once, then answers from disk', () async {
    final png = await _redCover();
    var loads = 0;
    final images = {
      'http://s/c?v=1': () {
        loads++;
        return MemoryImage(png) as ImageProvider;
      },
      'http://s/c?v=2': () {
        loads++;
        return MemoryImage(png) as ImageProvider;
      },
    };
    final first =
        await container(images, paths: {'a': 'http://s/c?v=1'});
    final red = await read(first, 'a');
    expect(red.onLight, 0xFFFFFFFF, reason: 'a strong red stays deep');
    expect(red, isNot(CoverColor.none));
    expect(loads, 1);
    await first
        .read(coverColorStoreProvider)!
        .put('http://other', CoverColor.none); // waits for the first save

    final second =
        await container(images, paths: {'a': 'http://s/c?v=1'});
    expect(await read(second, 'a'), red);
    expect(loads, 1, reason: 'saved');

    final changed =
        await container(images, paths: {'a': 'http://s/c?v=2'});
    expect(await read(changed, 'a'), red);
    expect(loads, 2, reason: 'a new version is a new cover');
  });

  test('a saved color is there without waiting', () async {
    final c = await container(const {}, paths: {'a': 'http://s/a'});
    await c.read(docsDirProvider.future);
    final paths = c.listen(issueCoverPathsProvider, (_, _) {});
    await c.read(issueCoverPathsProvider.future);
    await c.read(coverColorStoreProvider)!.put(
        'http://s/a',
        const CoverColor(light: 1, onLight: 2, dark: 3, onDark: 4));
    final sub = c.listen(coverColorProvider('a'), (_, _) {});
    expect(sub.read().value?.dark, 3);
    sub.close();
    paths.close();
  });

  test('a cover that will not load is yellow, and tried again online',
    () async {
    final png = await _redCover();
    var broken = true;
    final c = await container({
      'http://s/a': () => broken
          ? MemoryImage(Uint8List.fromList([1, 2, 3]))
          : MemoryImage(png),
    }, paths: {'a': 'http://s/a'});
    expect(await read(c, 'a'), CoverColor.none);
    expect(c.read(coverColorStoreProvider)!['http://s/a'], isNull);

    broken = false;
    c.invalidate(coverColorImageProvider);
    net.online();
    final end = DateTime.now().add(const Duration(seconds: 20));
    while (c.read(coverColorProvider('a')).value == CoverColor.none &&
        DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(c.read(coverColorProvider('a')).value, isNot(CoverColor.none));
  });

  group('the store', () {
    test('keeps no URL on disk (they can carry a key)', () async {
      final store = CoverColorStore('${dir.path}/x/c.json');
      await store.put('http://s/cover?apiKey=secret', CoverColor.none);
      final text = File(store.path).readAsStringSync();
      expect(text, isNot(contains('secret')));
      expect(CoverColorStore(store.path)['http://s/cover?apiKey=secret'],
          CoverColor.none);
    });

    test('drops the oldest past its limit, and survives a broken file',
        () async {
      final store = CoverColorStore('${dir.path}/c.json', maxEntries: 2);
      await store.put('a', CoverColor.none);
      await store.put('b', CoverColor.none);
      await store.put('c', CoverColor.none);
      expect(store['a'], isNull);
      expect(store['c'], CoverColor.none);
      File(store.path).writeAsStringSync('{broken');
      expect(CoverColorStore(store.path)['c'], isNull);
    });
  });
}
