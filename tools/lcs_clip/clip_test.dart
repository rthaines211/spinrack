import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/scheme.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/settings_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/reader/fake_comic_server.dart';
import '../../test/reader/harness.dart';

/// Draws the frames of LCS's clip and pictures: LCS's own reader, in a window
/// of 1280 by 800, reading the bundled Pepper&Carrot. `make_clip.py` runs this
/// and makes the video. The reader is the app's; two things stand in: a small
/// server that hands out the pages, and the panel model's answer, which needs a
/// Mac ([_found]).
const _fps = 30;
const _scale = 1.5;

/// What the model finds on pages 2 to 4, in its own 640-pixel square. Page 2 is
/// what it gave on a device (see test/reader/local_panels_test.dart); 3 and 4
/// were measured from the white between the panels.
const _found = <int, List<List<double>>>{
  1: [
    [230.7, 101.2, 409.8, 202.4],
    [229.2, 318.5, 412.1, 191.2],
    [229.2, 529.5, 412.9, 192.4],
  ],
  2: [
    [231.5, 105.1, 425.3, 198.5],
    [231.5, 310.0, 425.3, 185.8],
    [231.5, 518.4, 425.3, 205.5],
  ],
  3: [
    [231.5, 313.5, 425.3, 615.3],
  ],
};

class _Comic extends FakeComicServer {
  final pages = [
    for (var i = 0; i < 4; i++)
      File('${Platform.environment['CLIP_PAGES']}/00$i.jpg').readAsBytesSync(),
  ];
  HttpServer? _front;

  @override
  String get url => 'http://127.0.0.1:${_front!.port}';

  @override
  Future<void> start() async {
    await super.start();
    final behind = super.url;
    _front = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _front!.listen((req) async {
      final page = RegExp(r'^/comics/c1/(?:pages/(\d+)(?:/thumbnail)?|cover)$')
          .firstMatch(req.uri.path);
      if (page != null) {
        req.response.headers.contentType = ContentType('image', 'jpeg');
        req.response.add(pages[int.parse(page.group(1) ?? '0')]);
        return req.response.close();
      }
      final client = HttpClient();
      final ask = await client.openUrl(req.method, Uri.parse('$behind${req.uri}'));
      ask.headers.contentType = req.headers.contentType;
      await ask.addStream(req);
      final answer = await ask.close();
      req.response.statusCode = answer.statusCode;
      req.response.headers.contentType = answer.headers.contentType;
      await req.response.addStream(answer);
      await req.response.close();
      client.close();
    });
  }

  @override
  Future<void> stop() async {
    await _front?.close(force: true);
    await super.stop();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Directory(Platform.environment['CLIP_OUT']!);
  late Directory env;
  late FakeComicServer server;

  setUpAll(() async {
    env = await initReaderTestEnv();
    final sdk =
        File(Platform.resolvedExecutable).parent.path.split('/cache/').first;
    final material = '$sdk/cache/artifacts/material_fonts';
    final roboto = [
      for (final w in ['Regular', 'Medium', 'Bold']) '$material/Roboto-$w.ttf',
    ];
    for (final (family, files) in [
      ('Roboto', roboto),
      for (final f in ['.AppleSystemUIFont', 'CupertinoSystemText', 'CupertinoSystemDisplay', '.SF Mono'])
        (f, roboto),
      ('MaterialIcons', ['$material/MaterialIcons-Regular.otf']),
      ('Bangers', ['assets/fonts/Bangers-Regular.ttf']),
      ('Sora', ['assets/fonts/Sora-SemiBold.ttf']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(
            File(f).readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
  });
  useComicServer(
    () => _Comic()
      ..comics['c1'] = List.filled(4, portraitPage)
      ..manifest = [
        const Size(1200, 1731),
        for (var i = 0; i < 3; i++) const Size(1200, 1660),
      ]
      ..infoProblem = {'series': 'Pepper&Carrot', 'number': '1', 'title': 'Potion of Flight'}
      ..settings = {'page_fit': 'fitHeight'},
    (s) => server = s,
    () => server,
  );
  setUp(() {
    isMac = true;
    macOSMajor = 15; // from 14 on, a Mac finds panels
    WidgetsApp.debugAllowBannerOverride = false;
  });
  tearDown(() => isMac = false);

  testWidgets('the clip', timeout: const Timeout(Duration(minutes: 10)), (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    debugDisableShadows = false;
    t.view.physicalSize = const Size(1280, 800) * _scale;
    t.view.devicePixelRatio = _scale;
    addTearDown(t.view.reset);

    // Pages are told apart by their middle: the model's input is the page.
    final order = <int>[];
    final messenger = t.binding.defaultBinaryMessenger;
    const channel = MethodChannel('app.comic_reader/panels');
    final marks = <int, int>{};
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'detect') return null;
      final px = call.arguments as Uint8List;
      final page = _pageOf(px, marks);
      order.add(page);
      return Float32List.fromList([
        for (final b in _found[page] ?? const <List<double>>[]) ...[...b, .98, .98],
      ]);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await t.runAsync(() async {
      for (var i = 0; i < 4; i++) {
        marks[i] = await _mark((server as _Comic).pages[i]);
      }
    });

    final reader = await pumpReader(t,
        server: server,
        tempDir: env,
        seriesId: 'pc',
        seriesIssues: const [
          SeriesIssue(id: 'c1', name: 'Pepper&Carrot 001.cbz', number: '1', coverUrl: '', status: 'unread'),
        ],
        currentIssueIndex: 0,
        theme: AppTheme.themeData(Scheme.sepiaPaper));
    await settleUntil(t, () => pageReady(t));
    await settleImages(t, rounds: 30);
    // The controls go away by themselves.
    await t.pump(const Duration(seconds: 4));
    await settleImages(t, rounds: 10);

    var frame = 0;
    final scenes = <Map<String, Object>>[];
    Future<void> shoot(String name) async {
      await t.runAsync(() async {
        final view = t.binding.renderViews.first;
        final image = await (view.debugLayer! as OffsetLayer)
            .toImage(Offset.zero & (const Size(1280, 800) * _scale));
        // As it is, for ffmpeg: making a PNG of each takes most of the time.
        final px = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        File('${out.path}/$name.rgba').writeAsBytesSync(px!.buffer.asUint8List());
      });
    }

    Future<void> run(double seconds) async {
      final until = frame + (seconds * _fps).round();
      for (; frame < until; frame++) {
        await shoot('f${'$frame'.padLeft(4, '0')}');
        await t.pump(const Duration(microseconds: 1000000 ~/ _fps));
      }
    }

    Future<void> press(LogicalKeyboardKey key, {bool meta = false}) async {
      if (meta) await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await t.sendKeyEvent(key);
      if (meta) await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await t.pump();
    }

    void scene(String says) => scenes.add({'at': frame / _fps, 'says': says});

    scene('Turn the page');
    await run(.9);
    await press(LogicalKeyboardKey.arrowRight);
    await run(1.5);

    await press(LogicalKeyboardKey.digit2, meta: true);
    await settleImages(t, rounds: 10); // between two frames: the other page's picture
    scene('Two Pages');
    await run(2.2);
    await shoot('two-pages');

    // As from Aa, Zoom, Panels: every LCS has that, ⌘4 only those after 1.3.0.
    await press(LogicalKeyboardKey.digit1, meta: true);
    final c = reader.containerOf(t);
    unawaited(c.read(settingsProvider.notifier).save(c
        .read(settingsProvider)
        .value!
        .copyWith(zoomMode: 'panels')));
    await settleImages(t, rounds: 20);
    scene('Panel by panel');
    await run(.7);
    for (var i = 0; i < 5; i++) {
      await press(LogicalKeyboardKey.arrowRight);
      await run(i == 4 ? 1.1 : .9);
      if (i == 1) await shoot('guided-view');
    }
    // What the model was asked about, to see that no page got another's panels.
    File('${out.path}/scenes.json').writeAsStringSync(
        jsonEncode({'fps': _fps, 'frames': frame, 'scenes': scenes, 'asked': order}));

    debugDisableShadows = true;
    await disposeReader(t);
    debugDefaultTargetPlatformOverride = null;
  });
}

/// A page's own fingerprint: the average of its middle, as the model gets it.
int _average(Uint8List rgba) {
  var sum = 0, n = 0;
  for (var y = 60; y < 600; y += 7) {
    for (var x = 60; x < 400; x += 7) {
      final i = (y * 640 + x) * 4;
      sum += rgba[i] * 3 + rgba[i + 1] * 5 + rgba[i + 2] * 7;
      n++;
    }
  }
  return sum * 100 ~/ n;
}

int _pageOf(Uint8List px, Map<int, int> marks) {
  final a = _average(px);
  return (marks.entries.toList()
        ..sort((x, y) => (x.value - a).abs().compareTo((y.value - a).abs())))
      .first
      .key;
}

Future<int> _mark(Uint8List jpeg) async {
  final codec = await ui.instantiateImageCodec(jpeg);
  final image = (await codec.getNextFrame()).image;
  final r = 640 / image.height;
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(0, 0, image.width * r, 640),
      Paint()..filterQuality = FilterQuality.medium);
  final small = await rec.endRecording().toImage(640, 640);
  return _average((await small.toByteData())!.buffer.asUint8List());
}
