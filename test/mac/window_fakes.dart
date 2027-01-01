import 'dart:io';

import 'package:comic_reader_app/app.dart' show navigatorKey;
import 'package:comic_reader_app/config/app_theme.dart';
import 'package:comic_reader_app/config/layout_breakpoint.dart';
import 'package:comic_reader_app/config/shop_colors.dart';
import 'package:comic_reader_app/config/shop_theme.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mac_sizes.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/scan_status_provider.dart';
import 'package:comic_reader_app/providers/scheme_provider.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/providers/source_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/widgets/app_shell.dart';
import 'package:comic_reader_app/widgets/connectivity_overlay.dart';
import 'package:comic_reader_app/widgets/mac_menus.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

import '../screens/mac_first_run_fakes.dart';

/// LCS's whole window, over a library in memory and a server that is made up.

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class FakeScan extends ScanStatusNotifier {
  @override
  ScanStatusState build() => const ScanStatusState();
  void become(ScanPhase phase) => state = ScanStatusState(phase: phase);
}

class _Lists extends CollectionsNotifier {
  @override
  Future<List<Collection>> build() async => [
        Collection.fromJson(const {
          'id': 7, 'name': 'Bedtime', 'color': '#336699', 'series_ids': ['s1'],
        }),
      ];
}

/// Answers what [answers] has for a method and path; else 404. [asked] is every
/// change it was told of.
class FakeLcs extends ApiClient {
  FakeLcs() : super(baseUrl: 'http://127.0.0.1:18081', deviceId: 't');
  final answers = <String, Object?>{};
  final asked = <String>[];
  String? joined, cover;
  ApiException? refuses;

  @override
  Future<void> setJoinedTo(String seriesId, String? into) async {
    if (refuses case final e?) throw e;
    asked.add('join $seriesId $into');
  }

  @override
  Future<String?> setSeriesCover(String seriesId, String? comicId) async {
    if (refuses case final e?) throw e;
    asked.add('cover $seriesId $comicId');
    final was = cover;
    cover = comicId;
    return was;
  }

  /// The covers that are someone's own.
  final pictures = <String, Uint8List>{};

  @override
  Future<Uint8List?> setCoverPicture(String id, Uint8List? picture,
      {required bool series}) async {
    if (refuses case final e?) throw e;
    asked.add('picture $id ${series ? 'series' : 'comic'} ${picture?.length}');
    final was = pictures.remove(id);
    if (picture != null) pictures[id] = picture;
    return was;
  }

  @override
  Future<Map<String, dynamic>> sendFile(
      String method, String path, Uint8List file) async {
    if (refuses case final e?) throw e;
    asked.add('$method $path ${file.length}');
    return await requestJson(method, path) as Map<String, dynamic>;
  }

  @override
  Future<dynamic> requestJson(String method, String path,
          {Object? body, Duration timeout = Duration.zero}) async =>
      answers['$method $path'] ?? (throw ApiException(404, '404 page not found'));
}

Map<String, dynamic> issueJson(String id, String name,
        {String? number, Map<String, dynamic> more = const {}}) =>
    {
      'id': id,
      'name': name,
      'number': ?number,
      'cover_url': '',
      'status': 'unread',
      'file_pages': 24,
      ...more,
    };

Map<String, dynamic> seriesJson(String id, String name,
        List<Map<String, dynamic>> issues,
        {Map<String, dynamic> more = const {}}) =>
    {
      'id': id,
      'name': name,
      'folder_path': '/Users/me/Comics/$name',
      'cover_url': '',
      'issue_count': issues.length,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
      'issues': issues,
      ...more,
    };

/// A few issues of each.
List<Map<String, dynamic>> run(String id, String name, int n) => [
      for (var i = 1; i <= n; i++)
        issueJson('$id-$i', '$name ${'$i'.padLeft(3, '0')}.cbz', number: '$i'),
    ];

Future<void> fill(MirrorDatabase db, List<Map<String, dynamic>> series,
        {Map<String, String> read = const {}}) async {
  await db.applySync(SyncResponse(
    serverTime: 1,
    series: series,
    progress: [
      for (final MapEntry(key: id, value: at) in read.entries)
        {'comic_id': id, 'current_page': 24, 'total_pages': 24, 'updated_at': at},
    ],
    seriesIds: [for (final s in series) s['id'] as String],
    progressIds: [...read.keys],
  ));
  await db.setSyncState('last_server_time', '1');
}

typedef Window = ({
  ProviderContainer c,
  FakeMacServer mac,
  FakeLcs lcs,
  SharedPreferences prefs,
  MacMenuActions Function() menus,
});

Future<Window> pumpWindow(WidgetTester t, MirrorDatabase db,
    {Size size = const Size(1280, 800),
    Map<String, Object> saved = const {},
    List<Object> extra = const []}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(() => atRootRoute.value = true);
  final disk = Directory.systemTemp.createTempSync('lcs_window');
  addTearDown(() => disk.deleteSync(recursive: true));
  await t.runAsync(() => AppLogger.init(logDirFactory: () async => null));
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  t.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(paths, (_) async => disk.path);
  addTearDown(() =>
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null));
  SharedPreferences.setMockInitialValues({'mac_first_run_done': true, ...saved});
  final prefs = await SharedPreferences.getInstance();
  final mac = FakeMacServer(macStatus(
      state: 'running',
      urls: ['http://192.168.1.20:18081'],
      folders: const [
        MacFolder(path: '/Users/me/Comics', online: true, hasComics: true)
      ]));
  final lcs = FakeLcs();
  late MacMenuActions actions;
  await t.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: <Object>[
      sharedPrefsProvider.overrideWithValue(prefs),
      connectivityProvider.overrideWith(_Online.new),
      macServerClientProvider.overrideWithValue(mac),
      apiClientProvider.overrideWithValue(lcs),
      scanStatusProvider.overrideWith(FakeScan.new),
      collectionsProvider.overrideWith(_Lists.new),
      smartFilterListProvider.overrideWith((ref) async => const <SmartFilter>[]),
      mirrorDbProvider.overrideWithValue(db),
      coversDirProvider.overrideWithValue(null),
      syncQueueProvider.overrideWithValue(null),
      syncEngineProvider.overrideWithValue(null),
      libraryFeaturesProvider.overrideWithValue(true),
      hiddenDestinationsProvider.overrideWithValue(const {}),
      activeSourceProvider.overrideWithValue(const ServerSource(
        id: 'mac',
        name: 'This Mac',
        type: SourceType.custom,
        baseUrl: 'http://127.0.0.1:18081',
        authType: AuthType.basic,
      )),
      ...extra,
    ].cast(),
    child: Consumer(builder: (_, ref, _) {
      final s = ref.watch(appSchemesProvider);
      return MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [RootRouteObserver()],
        theme: AppTheme.themeData(s.light),
        builder: (context, child) => Theme(
          data: lcsTheme(Theme.of(context), ShopColors.watch(ref, context)),
          child: MacTextSize(
            child: MacWindowClass(
              child: MacMenus(
                useMenuBar: false,
                child: ListenableBuilder(
                  listenable: atRootRoute,
                  builder: (_, _) => Consumer(builder: (_, ref, _) {
                    actions = macMenuActions(ref);
                    return child!;
                  }),
                ),
              ),
            ),
          ),
        ),
        home: const AppShell(),
      );
    }),
  ));
  await settle(t);
  return (
    c: ProviderScope.containerOf(t.element(find.byType(AppShell))),
    mac: mac,
    lcs: lcs,
    prefs: prefs,
    menus: () => actions,
  );
}

/// Lets the library in memory answer, and what moves come to rest.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(pumpEventQueue);
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Closed by hand as well: in a widget test drift's own close never gets its
/// turn, and the run can crash.
MirrorDatabase memory() {
  final file = sql.sqlite3.openInMemory();
  addTearDown(file.close);
  final db = MirrorDatabase(NativeDatabase.opened(file));
  addTearDown(db.close);
  return db;
}

Future<void> closeWindow(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 12));
}
