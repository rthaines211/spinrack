// Smart lists in the Mac's window: Sort, Filter and Search work in them, and
// they follow what is read.
import 'dart:convert';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/library_filter.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/app_breadcrumbs.dart';
import 'package:comic_reader_app/providers/cache_providers.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/app_logger.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:comic_reader_app/services/mirror/sync_progress.dart';
import 'package:comic_reader_app/widgets/series_action_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../privacy/privacy_fakes.dart';

/// An LCS with one list, Unread, over the seeded library.
class _Lcs {
  final read = <String>{};
  int asked = 0;
  bool down = false;

  Future<http.Response> answer(http.Request r) async {
    if (down) return http.Response('{"error":"internal"}', 500);
    if (r.url.path == '/reading/batch' && r.method == 'PUT') {
      for (final i in jsonDecode(r.body)['items'] as List) {
        if (i['current_page'] >= i['total_pages']) read.add(i['comic_id']);
      }
    } else if (r.url.path == '/reading/batch') {
      read.removeAll((jsonDecode(r.body)['comic_ids'] as List).cast<String>());
    } else if (r.url.path.startsWith('/reading/')) {
      final sent = jsonDecode(r.body);
      if (sent['current_page'] >= sent['total_pages']) {
        read.add(r.url.pathSegments.last);
      }
    } else if (r.url.path == '/smart-filters/1/series') {
      asked++;
      return http.Response(
          jsonEncode([
            for (final id in ['akira', 'bone', 'monstress', 'saga'])
              if (!read.any((c) => c.startsWith(id)))
                {'id': id, 'name': id, 'cover_url': '', 'issue_count': 2},
          ]),
          200);
    }
    return http.Response('{}', 200);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MirrorDatabase db;
  late _Lcs server;
  late ProviderContainer c;

  setUp(() async {
    isMac = true;
    await AppLogger.init(logDirFactory: () async => null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    db = MirrorDatabase(NativeDatabase.memory());
    await seedLibrary(db);
    server = _Lcs();
    SharedPreferences.setMockInitialValues(sourcePrefs(const [lcs]));
    final prefs = await SharedPreferences.getInstance();
    c = ProviderContainer(retry: (_, _) => null, overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      mirrorDbProvider.overrideWithValue(db),
      macNoFoldersProvider.overrideWithValue(false),
      syncQueueProvider.overrideWithValue(null),
      syncEngineProvider.overrideWithValue(null),
      connectivityProvider.overrideWith(OnlineNet.new),
      apiClientProvider.overrideWith((ref) => ApiClient(
          baseUrl: 'http://lcs',
          deviceId: 't',
          httpClient: MockClient(server.answer),
          onProgressSaved: () =>
              ref.read(progressSavedProvider.notifier).add())),
    ]);
  });
  tearDown(() async {
    c.dispose();
    await db.close();
    isMac = false;
    AppLogger.resetForTest();
  });

  Future<void> open() async {
    c.listen(shownSmartFilterProvider(1), (_, _) {});
    c.listen(mirrorLibraryProvider, (_, _) {}); // as the sidebar does
    await c.read(mirrorLibraryProvider.future);
    await c.read(smartFilterSeriesProvider(1).future);
  }

  String shown() =>
      c.read(shownSmartFilterProvider(1)).value!.map((s) => s.id).join(' ');

  Future<void> refreshed() =>
      Future<void>.delayed(const Duration(milliseconds: 450));

  Future<void> finish(String id) async {
    final detail = await db.watchSeriesDetail(id).first;
    await setSeriesReadState(c.read, detail!, read: true);
  }

  test('sort, filter and search all change what it shows', () async {
    await open();
    final filters = c.read(libraryFilterProvider.notifier);
    expect(shown(), 'akira bone monstress saga');
    filters.setOrder('desc');
    expect(shown(), 'saga monstress bone akira');
    // The server's answer has no publisher or date: the mirror does.
    filters.show(const LibraryFilter(sort: 'recent', order: 'desc'));
    expect(shown(), startsWith('monstress akira'));
    filters.show(const LibraryFilter(publishers: ['Image']));
    expect(shown(), 'monstress saga');
    filters.setQuery('SAG');
    expect(shown(), 'saga');
    // The sidebar's reading views don't reach into a list.
    filters.show(const LibraryFilter(status: 'completed'));
    expect(shown(), 'akira bone monstress saga');
  });

  test('on the iPad it stays as the server sent it', () async {
    isMac = false;
    await open();
    c.read(libraryFilterProvider.notifier)
      ..setOrder('desc')
      ..setQuery('saga');
    expect(shown(), 'akira bone monstress saga');
    await finish('saga');
    await refreshed();
    expect(server.asked, 1);
  });

  test('a series marked as read leaves an Unread list, and Undo returns it',
      () async {
    await open();
    final before = await db.watchSeriesDetail('bone').first;
    await finish('bone');
    // Never blank in between.
    expect(shown(), 'akira bone monstress saga');
    await refreshed();
    expect(shown(), 'akira monstress saga');
    await restoreSeriesReadState(c.read, before!, read: true);
    await refreshed();
    // Its first issue is half read again, so nothing in it is finished.
    server.read.removeWhere((id) => id == 'bone-1');
    c.read(progressSavedProvider.notifier).add();
    await refreshed();
    expect(shown(), 'akira bone monstress saga');
  });

  test('reading: page turns wait, and closing the reader brings it up to date',
      () async {
    await open();
    final reader = c.read(appBreadcrumbsProvider.notifier)
      ..readerOpened(comicId: 'saga-1', totalPages: 20, initialPage: 18);
    final api = c.read(apiClientProvider);
    await api.updateProgress(
        comicId: 'saga-1', currentPage: 19, totalPages: 20);
    await api.updateProgress(
        comicId: 'saga-1', currentPage: 20, totalPages: 20);
    await refreshed();
    expect(server.asked, 1);
    reader.readerClosed();
    await refreshed();
    expect(server.asked, 2);
    expect(shown(), 'akira bone monstress');
  });

  test('a comic finished on another device leaves with the next sync',
      () async {
    await open();
    server.read.add('akira-1');
    final sync = c.read(syncProgressProvider.notifier);
    sync.apply((_) => SyncProgress.start());
    sync.apply((p) => p.next(stage: SyncStage.done));
    await refreshed();
    expect(shown(), 'bone monstress saga');
  });

  test('when asking again fails, the list stays', () async {
    await open();
    server.down = true;
    c.read(progressSavedProvider.notifier).add();
    await refreshed();
    expect(server.asked, 1);
    expect(shown(), 'akira bone monstress saga');
  });

  test('new rules show at once in the open list', () async {
    await open();
    server.read.add('saga-1');
    await c.read(smartFilterNotifierProvider.notifier).update(
        1,
        SmartFilter(
            id: 1,
            name: 'x',
            icon: '',
            color: '',
            conditions: const [],
            position: 0,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026)));
    await refreshed();
    expect(shown(), 'akira bone monstress');
  });
}
