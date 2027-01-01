/// A picture of every main page of LCS, in Sepia Paper and in Ink, compared
/// with the one saved in `goldens/`. It is the whole app at the size its window
/// opens in, with a made-up library.
///
/// A page looks different on purpose? Make its pictures again, look at them,
/// and commit them:
///
///   flutter test --update-goldens test/pictures
///
/// Linux only: a Mac draws letters its own way.
@Tags(['pictures'])
@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:comic_reader_app/app.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/models/series_reading.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/remote_provider.dart';
import 'package:comic_reader_app/providers/series_reading_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/screens/mac_settings_screen.dart';
import 'package:comic_reader_app/screens/reader_screen.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/sync_queue.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../reader/harness.dart';
import '../screens/mac_first_run_fakes.dart';

/// Noon on a Wednesday, wherever the test runs.
final _now = DateTime(2026, 6, 17, 12);

/// The saved pictures. Another processor smooths the edge of a letter a shade
/// differently, so a point counts as changed only when anyone would see it.
class _Pictures extends LocalFileComparator {
  _Pictures(super.testFile);

  /// Of 255, in any of the three colours.
  static const _seen = 48;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final saved = await getGoldenBytes(golden);
    final was = img.decodePng(Uint8List.fromList(saved))!;
    final now = img.decodePng(imageBytes)!;
    var changed = 0, most = 0;
    if (was.width == now.width && was.height == now.height) {
      final a = was.getBytes(order: img.ChannelOrder.rgba);
      final b = now.getBytes(order: img.ChannelOrder.rgba);
      for (var i = 0; i < a.length; i += 4) {
        final off = [for (var c = 0; c < 3; c++) (a[i + c] - b[i + c]).abs()]
            .reduce(math.max);
        if (off > most) most = off;
        if (off > _seen) changed++;
      }
      debugPrint('PICTURE $golden $changed $most');
      if (changed == 0) return true;
    }
    final result = await GoldenFileComparator.compareLists(imageBytes, saved);
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError('$changed points changed. $error\n\n'
        'If the page is meant to look like this now: '
        'flutter test --update-goldens test/pictures');
  }
}

const _series = [
  // name, year, publisher, writer, artist, comics, read, colour
  ('Harbor Lights', 2019, 'Northwind', 'Ada Moreno', 'Emi Tanaka', 8, 8, 0xFF2F6F8F),
  ('Iron Garden', 2021, 'Northwind', 'Ben Okafor', 'Greta Holm', 12, 5, 0xFFB5483A),
  ('The Paper Kingdom', 2016, 'Lantern House', 'Chloé Marchand', 'Hugo Alvarez', 6, 0, 0xFFD9A441),
  ('Night Letters', 2023, 'Lantern House', 'Dan Whitlock', 'Emi Tanaka', 4, 0, 0xFF3B3561),
  ('Silver Riders', 1998, 'Red Kite', 'Farid Nasser', 'Greta Holm', 24, 0, 0xFF7C8B95),
  ('Winter Signal', 2020, 'Red Kite', 'Ada Moreno', 'Hugo Alvarez', 3, 1, 0xFF5BA3B0),
  ('Ghost Parade', 2024, 'Northwind', 'Ben Okafor', 'Emi Tanaka', 5, 0, 0xFF6B4C7A),
  ('Thunder Detective and the Very Long Name of a Series', 2011, 'Red Kite', //
      'Farid Nasser', 'Greta Holm', 10, 0, 0xFF44603F),
  ('Lost Machine', 2018, 'Lantern House', 'Dan Whitlock', 'Hugo Alvarez', 7, 0, 0xFFC46A2B),
];

String _comic(int s, int n) => 's$s-$n';

SyncResponse _library() {
  final at = _now.toUtc();
  String ago(int days) => at.subtract(Duration(days: days)).toIso8601String();
  final progress = [
    for (final (s, row) in _series.indexed)
      for (var n = 1; n <= row.$7 + (row.$7 > 0 && row.$7 < row.$6 ? 1 : 0); n++)
        {
          'comic_id': _comic(s, n),
          'current_page': n > row.$7 ? 9 : 24,
          'total_pages': 24,
          'updated_at': ago(s + 1),
        },
  ];
  return SyncResponse(
    serverTime: 1,
    series: [
      for (final (s, (name, year, publisher, writer, artist, count, _, _))
          in _series.indexed)
        {
          'id': 's$s',
          'name': name,
          'folder_path': '/Volumes/Shelf/Comics/$name ($year)',
          'cover_url': '/library/s$s/cover',
          'issue_count': count,
          'publisher': publisher,
          'year': year,
          'start_year': year,
          'writer': writer,
          'penciller': artist,
          'genres': ['Adventure'],
          'description': 'A lighthouse keeper finds a map in a bottle, and '
              'the town below starts to change street by street.',
          'created_at': ago(200 - s),
          'updated_at': ago(20 - s),
          'issues': [
            for (var n = 1; n <= count; n++)
              {
                'id': _comic(s, n),
                'name': '$name ${'$n'.padLeft(3, '0')} ($year).cbz',
                'number': '$n',
                'title': n.isEven ? 'The Quiet Hour' : 'Tide Tables',
                'writer': writer,
                'penciller': artist,
                'cover_url': '/comics/${_comic(s, n)}/cover',
                'file_size': 41000000 + n * 1300000,
                'file_pages': 24,
                'total_pages': 24,
                'cover_date': '$year-${'${(n - 1) % 12 + 1}'.padLeft(2, '0')}',
                if (n == count && s.isOdd) 'added_at': ago(s),
              },
          ],
        },
    ],
    progress: progress,
    seriesIds: [for (var s = 0; s < _series.length; s++) 's$s'],
    progressIds: [for (final p in progress) p['comic_id']! as String],
  );
}

/// LCS's server: made-up answers, and covers and pages of flat colours.
class _Server {
  late final HttpServer _http;
  final _drawn = <String, Uint8List>{};
  String get url => 'http://127.0.0.1:${_http.port}';

  Future<void> start() async {
    _http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..listen(_answer);
  }

  Future<void> stop() => _http.close(force: true);

  Map<String, dynamic> _hit(String id, String name, String year,
          String publisher, int count, int fits, {bool likely = false}) =>
      {
        'source': 'comicvine', 'volume_id': id, 'name': name, 'year': year, //
        'publisher': publisher, 'issue_count': count, 'likely': likely,
        'url': 'https://comicvine.gamespot.com/x/4050-$id/',
        'cover_url': '$url/library/s$id/cover', 'fits': fits, 'of': 4,
        'description': 'Letters arrive at a house that burned down in 1911.',
      };

  late final _json = <String, Object>{
    '/browse': {'entries': <Object>[]},
    '/settings': <String, Object>{},
    '/settings/starting': {'reading_direction': 'rtl'},
    '/collections': [
      {
        'id': 1, 'name': 'Rainy Sundays', 'color': '#64B5F6', //
        'series_ids': ['s0', 's2', 's3'],
        'created_at': '2026-01-01T00:00:00Z', 'updated_at': '2026-01-01T00:00:00Z',
      },
    ],
    '/smart-filters': [
      {
        'id': 1, 'name': 'From Northwind', 'color': '#81C784', //
        'conditions': [
          {'field': 'publisher', 'op': 'equals', 'value': 'Northwind'}
        ],
        'created_at': '2026-01-01T00:00:00Z', 'updated_at': '2026-01-01T00:00:00Z',
      },
    ],
    '/review': {
      'waiting': 0,
      'items': [
        {
          'series_id': 's3', 'name': 'Night Letters', 'state': 'unmatched', //
          'local_cover_url': '/library/s3/cover', 'likely': true,
          'candidates': [
            _hit('3', 'Night Letters', '2023', 'Lantern House', 4, 4, likely: true),
            _hit('6', 'Night Letters: Encore', '2024', 'Lantern House', 5, 4),
            _hit('8', 'The Night Letters', '1987', 'Red Kite', 40, 4),
          ],
        },
        {
          'series_id': 's8', 'name': 'Lost Machine', 'state': 'unmatched', //
          'local_cover_url': '/library/s8/cover',
          'candidates': [_hit('8', 'Lost Machines', '2017', 'Lantern House', 6, 3)],
        },
        {
          'series_id': 's6', 'name': 'Ghost Parade', 'state': 'unmatched', //
          'local_cover_url': '/library/s6/cover',
        },
      ],
    },
    '/review/matched': {'items': <Object>[]},
    '/enrichment/status': <String, Object>{},
    '/library/refresh/status': {
      'scanning': false, 'scanned': 9, 'total': 9, 'last_scan': _scanned, //
      'last_scan_at': _scanned,
    },
    '/library/storage': {
      'covers': 3 << 20, 'pages': 800 << 20, 'reading': 0, 'limit_gb': 2, //
    },
    '/library/copies': {
      'dir': '/Volumes/Spare', 'folder': 'LCS copies 4f1c22a9', //
      'last': _scanned,
    },
    '/library/hidden': {'series': <Object>[]},
    '/admin/scan/schedule': {'interval': '1h0m0s', 'quiet_hours': '22:00-07:00'},
    '/admin/match/data': <String, Object>{},
    '/admin/writeback': {
      'enabled': false, 'writable': true, 'keep_originals': true, //
      'counts': <String, int>{}, 'waiting': {'comics': 0, 'series': 0},
    },
    '/admin/writeback/originals': {
      'comics': 0, 'bytes': 0, 'folders': <String>[], //
    },
    '/devices/seen': {'devices': <Object>[]},
    '/lending': {
      'lendings': [
        {
          'id': 'a', 'collection_id': 1, 'collection': 'Rainy Sundays', //
          'used': true, 'device': "Sam's iPad",
          'ends_at': _now.add(const Duration(days: 5)).toUtc().toIso8601String(),
        },
      ],
    },
    '/stats/history': {'sessions': <Object>[], 'total': 0},
    '/series/s1/details': {
      'url': 'https://comicvine.gamespot.com/x/4050-1/', //
      'missing': <int>[], 'typed': <String>[],
    },
  };
  static final _scanned =
      _now.subtract(const Duration(minutes: 40)).toUtc().toIso8601String();

  /// Being answered now.
  int busy = 0;

  Future<void> _answer(HttpRequest q) async {
    busy++;
    try {
      await _reply(q);
    } finally {
      busy--;
    }
  }

  Future<void> _reply(HttpRequest q) async {
    final path = q.uri.path;
    final to = q.response;
    final picture = RegExp(
            r'^/(?:library/s(\d+)/cover|comics/s(\d+)-(\d+)/(?:cover|pages/(\d+)(/thumbnail)?))$')
        .firstMatch(path);
    if (picture != null) {
      final s = int.parse(picture.group(1) ?? picture.group(2)!);
      final page = int.tryParse(picture.group(4) ?? '');
      to.headers.contentType = ContentType('image', 'png');
      to.add(_drawn.putIfAbsent(
          path, () => _draw(s, int.parse(picture.group(3) ?? '1'), page)));
    } else if (RegExp(r'^/comics/[^/]+/info$').hasMatch(path)) {
      to.headers.contentType = ContentType.json;
      to.write(jsonEncode(
          {'title': 'Tide Tables', 'page_count': 24, 'chapters': <Object>[]}));
    } else if (RegExp(r'^/comics/[^/]+/manifest$').hasMatch(path)) {
      to.headers.contentType = ContentType.json;
      to.write(jsonEncode({
        'pages': List.filled(24, {'width': 660, 'height': 1000})
      }));
    } else if (_json[path] case final answer?) {
      to.headers.contentType = ContentType.json;
      to.write(jsonEncode(answer));
    } else {
      to.statusCode = 404;
    }
    await to.close();
  }

  /// A cover (a disc on the series' colour, bands for its number), or a page
  /// of six panels.
  static Uint8List _draw(int s, int n, int? page) {
    final c = Color(_series[s % _series.length].$8);
    img.Color tone(double k) => img.ColorRgb8((c.r * 255 * k).round(),
        (c.g * 255 * k).round(), (c.b * 255 * k).round());
    final im = img.Image(width: 660, height: 1000);
    if (page == null) {
      img.fill(im, color: tone(1));
      img.fillCircle(im,
          x: 330, y: 620, radius: 210, color: tone(0.55));
      img.fillRect(im, x1: 0, y1: 0, x2: 660, y2: 170, color: tone(0.75));
      for (var b = 0; b < n % 8; b++) {
        img.fillRect(im,
            x1: 40 + b * 70, y1: 60, x2: 80 + b * 70, y2: 120, color: tone(0.3));
      }
    } else {
      img.fill(im, color: img.ColorRgb8(250, 248, 240));
      for (var i = 0; i < 6; i++) {
        final x = 30 + (i % 2) * 305, y = 30 + (i ~/ 2) * 316;
        img.fillRect(im,
            x1: x, y1: y, x2: x + 295, y2: y + 306, color: tone(0.4 + ((i + page) % 6) / 10));
      }
    }
    return img.encodePng(im, level: 1);
  }
}

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
  @override
  void reportOutcome(bool reachedServer) {}
}

class _Status extends MacServerNotifier {
  _Status(this.value);
  final MacServerStatus value;
  @override
  MacServerStatus? build() => value;
}

class _Mac extends FakeMacServer {
  _Mac(super.current);
  @override
  Future<String> firewall() async => '';
  @override
  Future<String> sleepSettings() async => current.problem == null
      ? 'AC Power:\n sleep 0\n'
      : 'Battery Power:\n sleep 1\nAC Power:\n sleep 1\n';
  @override
  Future<MacReadingServer> readingServer() async => MacReadingServer(
      url: 'http://shelf.example:8081',
      issuesRead: 412,
      lastUsed: _now.subtract(const Duration(days: 2)));
}

MacServerStatus _status([Map<String, Object?> more = const {}]) =>
    MacServerStatus.fromMap({
      'state': 'running',
      'port': 18081,
      'password': 'maple-otter-violin-seven',
      'urls': ['http://192.168.1.20:18081'],
      'networks': [
        {'id': 'en0', 'name': 'Wi-Fi', 'url': 'http://192.168.1.20:18081', 'used': true},
      ],
      'folders': [
        {'path': '/Volumes/Shelf/Comics', 'online': true, 'hasComics': true},
      ],
      'launchAtLogin': true,
      'matchingData': '/Users/reader/Documents/localcv.db',
      'lastScan': _Server._scanned,
      ...more,
    });

void main() {
  final testFile = (goldenFileComparator as LocalFileComparator).basedir;
  final server = _Server();
  late Directory temp;

  setUpAll(() async {
    seriesReadingInLcs = true;
    goldenFileComparator = _Pictures(testFile.resolve('lcs_pages_test.dart'));
    temp = await initReaderTestEnv();
    await server.start();
    final sdk = File(Platform.resolvedExecutable).parent.path.split('/cache/').first;
    final material = '$sdk/cache/artifacts/material_fonts';
    // Roboto stands in for the Mac's own letters.
    final roboto = [
      for (final w in ['Regular', 'Medium', 'Bold', 'Black']) '$material/Roboto-$w.ttf',
    ];
    for (final (family, files) in [
      ('Roboto', roboto),
      ('.AppleSystemUIFont', roboto),
      ('.SF Mono', roboto),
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
  // Closed by hand and at the end. Left to Dart's own cleaning up, SQLite calls
  // back into it at a moment when that ends the whole test run.
  final databases = <sql.Database>[];
  tearDownAll(() async {
    for (final d in databases) {
      d.close();
    }
    await server.stop();
  });

  setUp(() {
    isMac = true;
    resetImageCaches();
  });
  tearDown(() => isMac = false);

  bool drawn(Element image) {
    var found = false;
    void look(Element e) {
      if (e.widget case RawImage(:final image?)) found = image.width > 0;
      if (!found) e.visitChildren(look);
    }

    look(image);
    return found;
  }

  /// Until every cover and page on screen is drawn and nothing is asked for.
  Future<void> loaded(WidgetTester t) async {
    var quiet = 0;
    for (var i = 0; quiet < 8; i++) {
      if (i == 400) fail('something never loaded');
      await settleImages(t, rounds: 1);
      // A blank stands in for a picture that isn't there yet.
      final waiting = server.busy > 0 ||
          find.byType(Image).evaluate().any((e) => !drawn(e));
      quiet = waiting ? 0 : quiet + 1;
    }
  }

  /// The app on [open]'s page, in both themes, against `goldens/<name>_*.png`.
  void page(
    String name,
    Future<void> Function(WidgetTester t, ProviderContainer c) open, {
    Map<String, Object?> status = const {},
    Map<String, Object> saved = const {},
    bool empty = false,
    Size size = const Size(1280, 800),
  }) {
    for (final (theme, scheme) in [('light', 'sepiaPaper'), ('dark', 'oledBlack')]) {
      testWidgets('$name, $theme', (t) => withClock(Clock.fixed(_now), () async {
            debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
            // Shadows as they are, not the black boxes of a test.
            debugDisableShadows = false;
            t.view.physicalSize = size;
            t.view.devicePixelRatio = 1;
            t.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(disableAnimations: true);
            addTearDown(t.view.reset);
            addTearDown(t.platformDispatcher.clearAllTestValues);

            SharedPreferences.setMockInitialValues({
              if (!empty) macFirstRunDonePref: true,
              'theme_scheme': scheme,
              'tap_zone_onboarding_v2_shown': true,
              ...saved,
            });
            final prefs = await SharedPreferences.getInstance();
            databases.add(sql.sqlite3.openInMemory());
            final db = MirrorDatabase(NativeDatabase.opened(databases.last));
            addTearDown(db.close);
            if (!empty) {
              await t.runAsync(() async {
                await db.applySync(_library());
                await db.saveSeriesReading(const {
                  's0': SeriesReading(stars: 5),
                  's1': SeriesReading(stars: 4),
                });
              });
            }
            await t.pumpWidget(ProviderScope(
              retry: (_, _) => null,
              overrides: [
                sharedPrefsProvider.overrideWithValue(prefs),
                connectivityProvider.overrideWith(_Online.new),
                macServerClientProvider.overrideWithValue(_Mac(_status(status))),
                macServerProvider.overrideWith(() => _Status(_status(status))),
                // Settings, Claude asks whether the other server answers. Asked
                // for real, a slow "no such name" leaves it at "Checking".
                readingHttpProvider.overrideWithValue(() =>
                    MockClient((_) async => throw http.ClientException('no such name'))),
                activeSourceProvider.overrideWithValue(ServerSource(
                  id: 'mac',
                  name: 'This Mac',
                  type: SourceType.custom,
                  baseUrl: server.url,
                  authType: AuthType.none,
                )),
                mirrorDbProvider.overrideWithValue(db),
                coversDirProvider.overrideWithValue(null),
                syncEngineProvider.overrideWithValue(null),
                syncQueueProvider.overrideWithValue(
                    SyncQueue(queuePath: '${temp.path}/queue_${name}_$theme.json')),
                remoteCommandsProvider.overrideWithValue(
                    () => const Stream<Map<String, dynamic>>.empty()),
              ],
              child: const ComicReaderApp(),
            ));
            await settleImages(t, rounds: 10);
            final c =
                ProviderScope.containerOf(t.element(find.byType(ComicReaderApp)));
            await open(t, c);
            await loaded(t);
            await expectLater(
                find.byType(ComicReaderApp), matchesGoldenFile('goldens/${name}_$theme.png'));

            debugDisableShadows = true;
            await t.pumpWidget(const SizedBox());
            await t.pump(const Duration(minutes: 1));
            debugDefaultTargetPlatformOverride = null;
          }));
    }
  }

  Future<void> go(ProviderContainer c, NavDestination to) async =>
      c.read(navigationProvider.notifier).go(to);

  page('server', (t, c) async {});
  page('server_needs_attention', (t, c) async {}, status: {
    'state': 'running',
    'problem': 'offline',
    'folders': [
      {'path': '/Volumes/Shelf/Comics', 'online': true, 'hasComics': true},
      {'path': '/Volumes/Attic/Comics', 'online': false, 'share': true, 'why': 'login'},
    ],
  });
  page('away_from_home', (t, c) async {
    await t.ensureVisible(find.text('Away from Home'));
    await t.pump();
    await t.tap(find.text('Away from Home'));
  }, status: {
    'networks': [
      {'id': 'en0', 'name': 'Wi-Fi', 'url': 'http://192.168.1.20:18081', 'used': true},
      {'id': 'utun4', 'name': 'VPN', 'url': 'http://100.101.2.3:18081', 'vpn': true},
    ],
  });
  page('inbox', (t, c) => go(c, NavDestination.review));
  page('series', (t, c) => go(c, NavDestination.library));
  page('series_small_window', (t, c) => go(c, NavDestination.library),
      size: const Size(960, 640));

  Future<void> openSeries(WidgetTester t, ProviderContainer c) async {
    await go(c, NavDestination.library);
    await settleImages(t, rounds: 5);
    c.read(desktopSeriesProvider.notifier).open('s1');
  }

  page('lend', (t, c) async {
    await go(c, NavDestination.library);
    await settleImages(t, rounds: 5);
    await t.tap(find.text('Rainy Sundays').first, buttons: kSecondaryButton);
    await settleImages(t, rounds: 3);
    await t.tap(find.text('Lend for a Week…'));
  });

  page('series_list', (t, c) => go(c, NavDestination.library), saved: {'mac_series_list': true});
  page('one_series', openSeries);
  page('one_series_files', openSeries, saved: {'mac_series_files': true});

  for (final section in SettingsSection.values) {
    page('settings_${section.name}', (t, c) async {
      navigatorKey.currentState!.push(macSettingsRoute());
      await settleImages(t, rounds: 5);
      await t.tap(find
          .descendant(
              of: find.byType(MacSettingsScreen), matching: find.text(section.title))
          .first);
    });
  }

  page('reader', (t, c) async {
    navigatorKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const ReaderScreen(
            comicId: 's1-6', comicPath: 'Iron Garden 006.cbz', seriesId: 's1')));
    await settlePage(t);
    // Its bars, which stay while the mouse is on them.
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 400));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(640, 16));
  });
  page('first_run', (t, c) async {},
      empty: true, status: {'state': 'stopped', 'folders': <Object>[], 'urls': <String>[]});
}
