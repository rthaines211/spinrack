// The search and Just In of the LCS window, over the app's own copy of the
// library.
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/models/sync_response.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../privacy/privacy_fakes.dart';

Map<String, dynamic> _series(String id, String name,
        List<Map<String, dynamic>> issues,
        {String? writer, String created = '2020-01-01T00:00:00Z'}) =>
    {
      'id': id, 'name': name, 'folder_path': '/c/$name', 'cover_url': '', //
      'issue_count': issues.length, 'writer': writer, 'created_at': created,
      'updated_at': '2026-12-31T00:00:00Z', 'issues': issues,
    };

Map<String, dynamic> _issue(String id, String number,
        {String? title, String? writer, String? added, bool annual = false}) =>
    {
      'id': id, 'name': '$id.cbz', 'cover_url': '', 'status': 'unread', //
      'number': annual ? '' : number, 'title': ?title, 'writer': ?writer,
      'added_at': ?added,
      if (annual) ...{'annual': true, 'annual_number': number},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MirrorDatabase db;
  late ProviderContainer c;

  setUp(() async {
    isMac = true;
    db = MirrorDatabase(NativeDatabase.memory());
    await db.applySync(SyncResponse.fromJson({
      'server_time': 1,
      'series': [
        _series('bat', 'Batman', [
          _issue('b1', '1', title: 'The Long Halloween'),
          _issue('b2', '2', writer: 'Jeph Loeb'),
          _issue('ba', '1', added: '2026-12-30T10:00:00Z', annual: true),
        ], writer: 'Tom King [40724]'),
        _series('ast', 'Astérix', [_issue('a1', '1')]),
        _series('akira', 'アキラ', [
          _issue('k1', '1', added: '2026-12-29T00:00:00Z'),
        ], created: '2026-12-29T00:00:00Z'),
      ],
      'progress': const [],
      'series_ids': ['bat', 'ast', 'akira'],
      'progress_ids': const [],
    }));
    SharedPreferences.setMockInitialValues(sourcePrefs(const [lcs]));
    final prefs = await SharedPreferences.getInstance();
    c = ProviderContainer(retry: (_, _) => null, overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      mirrorDbProvider.overrideWithValue(db),
      macNoFoldersProvider.overrideWithValue(false),
    ]);
  });
  tearDown(() async {
    c.dispose();
    await db.close();
    isMac = false;
  });

  Future<List<String>> search(String typed) async {
    c.read(libraryFilterProvider.notifier).setQuery(typed);
    c.listen(libraryProvider, (_, _) {});
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return [for (final s in c.read(libraryProvider).value!) s.id];
  }

  for (final (typed, id) in [
    ('batman', 'bat'), ('tom king', 'bat'), ('long hallo', 'bat'), //
    ('loeb', 'bat'), ('batmna', 'bat'), ('asterix', 'ast'), ('アキラ', 'akira'),
  ]) {
    test('"$typed" finds $id', () async {
      expect(await search(typed), [id]);
    });
  }

  test('it says which issue, and when it is only close', () async {
    await search('halloween');
    var found = c.read(librarySearchProvider)!;
    expect(found.close, false);
    expect(found.inIssues['bat']!.label, '#1 · The Long Halloween');
    await search('haloween');
    found = c.read(librarySearchProvider)!;
    expect(found.close, true);
    expect(await search('nothing like it'), isEmpty);
  });

  test('the iPad looks in the names, as before', () async {
    isMac = false;
    expect(await search('tom king'), isEmpty);
    expect(await search('asterix'), isEmpty);
    expect(await search('bat'), ['bat']);
  });

  test('just in: a new annual puts its series first', () async {
    c.listen(justInProvider, (_, _) {});
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect([for (final j in c.read(justInProvider)) (j.series.id, j.news)],
        [('bat', 'Annual 1'), ('akira', null), ('ast', null)]);
  });

  test('just in: ties go by name', () {
    Series s(String name) => Series.fromJson(
        {'id': name, 'name': name, 'created_at': '2026-12-29T00:00:00Z'});
    expect([for (final j in justIn([s('The Boys'), s('Zorro'), s('Étoile')], const {})) j.series.name],
        ['The Boys', 'Étoile', 'Zorro']);
  });
}
