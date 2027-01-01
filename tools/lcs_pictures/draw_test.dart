import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:comic_reader_app/app.dart';
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series_reading.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/remote_provider.dart';
import 'package:comic_reader_app/providers/series_reading_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../test/reader/harness.dart';
import '../../test/screens/mac_first_run_fakes.dart';
import 'comic.dart';

/// Draws what `make_pictures.py` makes GitHub's pictures from: the real LCS and
/// the real SpinRack, with a made-up library (`comic.dart`).
const fps = 20;
final _now = DateTime(2027, 1, 6, 12);

SyncResponse _library() {
  String ago(int days) =>
      _now.toUtc().subtract(Duration(days: days)).toIso8601String();
  // Read last, first.
  const lately = ['Moth Season', 'Captain Thursday', 'Velvet Comet', 'Paper Falcon', 'Easy Gravity', 'Brass Orchard'];
  final progress = [
    for (final (s, m) in shelf.indexed)
      for (var n = 1; n <= m.read + (m.read > 0 && m.read < m.comics ? 1 : 0); n++)
        {
          'comic_id': 's$s-$n',
          'current_page': n > m.read ? 9 + s % 7 : 24,
          'total_pages': 24,
          'updated_at': ago(lately.contains(m.name) ? lately.indexOf(m.name) : 30 + s),
        },
  ];
  return SyncResponse(
    serverTime: 1,
    series: [
      for (final (s, m) in shelf.indexed)
        {
          'id': 's$s', 'name': m.name, //
          'folder_path': '/Users/reader/Comics/${m.name} (${m.year})',
          'cover_url': '/library/s$s/cover',
          'issue_count': m.comics, 'publisher': m.publisher, //
          'year': m.year, 'start_year': m.year,
          'writer': m.writer, 'penciller': m.artist, 'genres': ['Adventure'],
          'description': s == zephyr
              ? 'A kid, a kite and a wind with plans of its own.'
              : 'Made up for this picture.',
          'created_at': ago(200 - s), 'updated_at': ago(40 - s),
          'issues': [
            for (var n = 1; n <= m.comics; n++)
              {
                'id': 's$s-$n', 'number': '$n', //
                'name': '${m.name} ${'$n'.padLeft(3, '0')} (${m.year}).cbz',
                'title': s == zephyr
                    ? const ['Tuesday', 'The Lamp', 'Six Already', 'North by Kite', 'Ballast', 'Home'][n - 1]
                    : '',
                'writer': m.writer, 'penciller': m.artist,
                'cover_url': '/comics/s$s-$n/cover',
                'file_size': 41000000 + n * 1300000, 'file_pages': 24, 'total_pages': 24,
                'cover_date': '${m.year}-${'${(n - 1) % 12 + 1}'.padLeft(2, '0')}',
              },
          ],
        },
    ],
    progress: progress,
    seriesIds: [for (var s = 0; s < shelf.length; s++) 's$s'],
    progressIds: [for (final p in progress) p['comic_id']! as String],
  );
}

/// LCS's server, with just enough answers.
class _Server {
  late final HttpServer _http;
  final _drawn = <String, Future<Uint8List>>{};
  int busy = 0;
  String get url => 'http://127.0.0.1:${_http.port}';
  Future<void> start() async => _http =
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0)..listen(_answer);
  Future<void> stop() => _http.close(force: true);

  static final _scanned = _now.subtract(const Duration(minutes: 12)).toUtc().toIso8601String();
  late final _json = <String, Object>{
    '/browse': {'entries': <Object>[]},
    '/settings': <String, Object>{'page_fit': 'fitHeight'},
    '/settings/starting': <String, Object>{},
    '/collections': [
      {
        'id': 1, 'name': 'Rainy Sundays', 'color': '#64B5F6', 'series_ids': ['s0', 's2', 's3', 's13'], //
        'created_at': '2026-01-01T00:00:00Z', 'updated_at': '2026-01-01T00:00:00Z',
      },
    ],
    '/smart-filters': [
      {
        'id': 1, 'name': 'From Copperleaf', 'color': '#81C784', //
        'conditions': [
          {'field': 'publisher', 'op': 'equals', 'value': 'Copperleaf'}
        ],
        'created_at': '2026-01-01T00:00:00Z', 'updated_at': '2026-01-01T00:00:00Z',
      },
    ],
    '/review': {'waiting': 0, 'items': <Object>[]},
    '/review/matched': {'items': <Object>[]},
    '/enrichment/status': <String, Object>{},
    '/library/refresh/status': {
      'scanning': false, 'scanned': shelf.length, 'total': shelf.length, //
      'last_scan': _scanned, 'last_scan_at': _scanned,
    },
    '/library/hidden': {'series': <Object>[]},
    '/admin/match/data': <String, Object>{},
    '/devices/seen': {'devices': <Object>[]},
    '/lending': {'lendings': <Object>[]},
    '/stats/history': {'sessions': <Object>[], 'total': 0},
    '/arcs': <Object>[],
    '/presets': <Object>[],
  };

  static Map<String, Object> _info(String id) {
    final [s, n] = id.substring(1).split('-').map(int.parse).toList();
    return {
      'title': s == zephyr ? 'Tuesday' : '', 'series': shelf[s].name, //
      'number': '$n', 'page_count': 24, 'chapters': <Object>[],
    };
  }

  Future<void> _answer(HttpRequest q) async {
    busy++;
    final path = q.uri.path, to = q.response;
    try {
      final picture = RegExp(
              r'^/(?:library/s(\d+)/cover|comics/s(\d+)-(\d+)/(?:cover|pages/(\d+)(?:/thumbnail)?))$')
          .firstMatch(path);
      if (picture != null) {
        final s = int.parse(picture[1] ?? picture[2]!);
        final n = int.parse(picture[3] ?? '1'), page = int.parse(picture[4] ?? '0');
        to.headers.contentType = ContentType('image', 'png');
        to.add(await _drawn.putIfAbsent(
            s == zephyr ? 'z${page == 0 ? n : '-${(page - 1) % 4}'}' : 's$s',
            () => s != zephyr
                ? coverOf(s).readAsBytes()
                : page == 0
                    ? zephyrCover(n)
                    : zephyrPage(page)));
      } else {
        final answer = switch (path.split('/')) {
          ['', 'comics', final id, 'info'] => _info(id),
          ['', 'comics', _, 'manifest'] => {
              'pages': List.filled(24, {'width': pageSize.width, 'height': pageSize.height})
            },
          _ => _json[path],
        };
        if (answer == null) {
          to.statusCode = 404;
        } else {
          to.headers.contentType = ContentType.json;
          to.write(jsonEncode(answer));
        }
      }
    } finally {
      await to.close();
      busy--;
    }
  }
}

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
  @override
  void reportOutcome(bool reachedServer) {}
}

/// The shop isn't asked for anything.
class _Pro extends ProNotifier {
  @override
  bool build() => true;
}

class _Status extends MacServerNotifier {
  @override
  MacServerStatus? build() => _status;
}

final _status = MacServerStatus.fromMap({
  'state': 'running', 'port': 8081, 'password': 'maple-otter-violin-seven', //
  'urls': ['http://192.168.1.20:8081'],
  'networks': [
    {'id': 'en0', 'name': 'Wi-Fi', 'url': 'http://192.168.1.20:8081', 'used': true},
  ],
  'folders': [
    {'path': '/Users/reader/Comics', 'online': true, 'hasComics': true},
  ],
  'launchAtLogin': true, 'lastScan': _Server._scanned,
});

void main() {
  final out = Directory(Platform.environment['PICTURES_OUT']!);
  final server = _Server();
  final databases = <sql.Database>[];
  late Directory temp;

  setUpAll(() async {
    temp = await initReaderTestEnv();
    await server.start();
    final sdk = File(Platform.resolvedExecutable).parent.path.split('/cache/').first;
    final material = '$sdk/cache/artifacts/material_fonts';
    final roboto = [
      for (final w in ['Regular', 'Medium', 'Bold', 'Black']) '$material/Roboto-$w.ttf',
    ];
    for (final (family, files) in [
      for (final f in ['Roboto', '.AppleSystemUIFont', 'CupertinoSystemText', 'CupertinoSystemDisplay', '.SF Mono'])
        (f, roboto),
      ('MaterialIcons', ['$material/MaterialIcons-Regular.otf']),
      ('Bangers', ['assets/fonts/Bangers-Regular.ttf']),
      ('Sora', ['assets/fonts/Sora-SemiBold.ttf']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(File(f).readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
  });
  tearDownAll(() async {
    for (final d in databases) {
      d.close();
    }
    await server.stop();
  });
  setUp(() {
    seriesReadingInLcs = true;
    isStore = true;
    resetImageCaches();
  });
  tearDown(() {
    isMac = newLook = isStore = false;
  });

  Future<void> loaded(WidgetTester t) async {
    for (var i = 0, quiet = 0; quiet < 12; i++) {
      if (i == 400) fail('something never loaded');
      await settleImages(t, rounds: 1);
      quiet = server.busy > 0 ? 0 : quiet + 1;
    }
  }

  Future<void> shoot(WidgetTester t, String name) => t.runAsync(() async {
        final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
        final image = await layer.toImage(Offset.zero & t.view.physicalSize);
        final px = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        File('${out.path}/$name.${image.width}x${image.height}.rgba')
            .writeAsBytesSync(px!.buffer.asUint8List());
        image.dispose();
      });

  void scene(String name, Size size, double scale, Future<void> Function(WidgetTester t, ProviderContainer c) go,
      {required bool mac, String theme = ''}) {
    testWidgets(name, timeout: const Timeout(Duration(minutes: 5)), (t) => withClock(Clock.fixed(_now), () async {
      isMac = mac;
      newLook = !mac;
      debugDefaultTargetPlatformOverride = mac ? TargetPlatform.macOS : TargetPlatform.iOS;
      debugDisableShadows = false;
      t.view.physicalSize = size * scale;
      t.view.devicePixelRatio = scale;
      if (!mac) t.view.padding = FakeViewPadding(top: 24 * scale, bottom: 20 * scale);
      addTearDown(t.view.reset);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        macFirstRunDonePref: true,
        'theme_scheme': theme,
        'tap_zone_onboarding_v2_shown': true,
        'reader_page_layout': 'double',
      });
      final prefs = await SharedPreferences.getInstance();
      databases.add(sql.sqlite3.openInMemory());
      final db = MirrorDatabase(NativeDatabase.opened(databases.last));
      addTearDown(db.close);
      await t.runAsync(() async {
        await db.applySync(_library());
        await db.saveSeriesReading({'s6': const SeriesReading(stars: 5), 's13': const SeriesReading(stars: 4)});
      });
      await t.pumpWidget(ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          connectivityProvider.overrideWith(_Online.new),
          if (mac) macServerClientProvider.overrideWithValue(FakeMacServer(_status)),
          if (mac) macServerProvider.overrideWith(_Status.new),
          activeSourceProvider.overrideWithValue(ServerSource(
              id: 'lcs', name: 'LCS', type: SourceType.custom, baseUrl: server.url, authType: AuthType.none)),
          proProvider.overrideWith(_Pro.new),
          mirrorDbProvider.overrideWithValue(db),
          coversDirProvider.overrideWithValue(null),
          syncEngineProvider.overrideWithValue(null),
          syncQueueProvider.overrideWithValue(SyncQueue(queuePath: '${temp.path}/queue_$name.json')),
          remoteCommandsProvider.overrideWithValue(() => const Stream<Map<String, dynamic>>.empty()),
        ],
        child: const ComicReaderApp(),
      ));
      await settleImages(t, rounds: 40);
      await go(t, ProviderScope.containerOf(t.element(find.byType(ComicReaderApp))));
      debugDisableShadows = true;
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
      debugDefaultTargetPlatformOverride = null;
    }));
  }

  for (final (look, theme) in [('light', 'sepiaPaper'), ('dark', 'oledBlack')]) {
    scene('mac-$look', const Size(1280, 772), 2, mac: true, theme: theme, (t, c) async {
      c.read(navigationProvider.notifier).go(NavDestination.library);
      await loaded(t);
      await shoot(t, 'mac-$look');
    });
  }

  scene('ipad', const Size(1180, 820), 2, mac: false, (t, c) async {
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100)); // the rack turns first
    }
    await loaded(t);
    await shoot(t, 'ipad');
  });

  // The moving picture: the shelves, a series, its first comic, two turns.
  scene('moves', const Size(1280, 772), 1, mac: true, theme: 'sepiaPaper', (t, c) async {
    c.read(navigationProvider.notifier).go(NavDestination.library);
    await loaded(t);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    var at = const Offset(700, 690);
    await mouse.addPointer(location: at);
    addTearDown(mouse.removePointer);
    final track = <List<double>>[];
    Future<void> run(double seconds, {Offset? to}) async {
      final from = at, frames = (seconds * fps).round();
      for (var i = 1; i <= frames; i++) {
        if (to != null) {
          at = Offset.lerp(from, to, Curves.easeInOut.transform(i / frames))!;
          await mouse.moveTo(at);
        }
        await t.pump(const Duration(milliseconds: 1000 ~/ fps));
        await shoot(t, 'f${'${track.length}'.padLeft(3, '0')}');
        track.add([at.dx, at.dy, 1]);
      }
    }

    Future<void> click() async {
      await mouse.down(at);
      await mouse.up();
      await t.pump();
    }

    await run(1.2);
    final tile = find.text('Zephyr Kid').last;
    await run(.9, to: t.getCenter(tile) - const Offset(0, 110));
    await click();
    await settleImages(t, rounds: 6);
    await loaded(t);
    await run(.7);
    await run(.7, to: t.getCenter(find.text('Read #1')));
    await click();
    for (var i = 0; i < 20; i++) {
      await settleImages(t, rounds: 1);
    }
    final reading = track.length;
    await t.pump(const Duration(seconds: 4)); // its bars go away
    await loaded(t);
    await run(1);
    for (var i = 0; i < 2; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await run(1.7);
      if (i == 0) await shoot(t, 'two-pages');
    }
    File('${out.path}/moves.json').writeAsStringSync(
        jsonEncode({'fps': fps, 'track': track, 'reading': reading}));
  });
}
