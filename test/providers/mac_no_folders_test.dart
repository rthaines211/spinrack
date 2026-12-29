import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/mac_first_run_fakes.dart';

const _folder = MacFolder(path: '/lib', online: true, hasComics: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  // The server stops with its last folder, so no sync ever tells the mirror
  // that the series are gone.
  test('removing the only folder takes its series off the shelves', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = MirrorDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.healMissingSeries([
      {'id': 's1', 'name': 'Saga', 'folder_path': '/lib/Saga', 'issues': []},
    ]);
    final mac = FakeMacServer(macStatus(folders: [_folder]));
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      macServerClientProvider.overrideWithValue(mac),
      mirrorDbProvider.overrideWithValue(db),
    ]);
    addTearDown(c.dispose);
    c.listen(macServerProvider, (_, _) {});
    c.listen(allSeriesProvider, (_, _) {});
    c.listen(libraryProvider, (_, _) {});
    c.listen(desktopSeriesProvider, (_, _) {});
    List<String> names() => [for (final s in c.read(allSeriesProvider)) s.name];
    List<String>? shelves() =>
        c.read(libraryProvider).value?.map((s) => s.name).toList();
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    await settle(() => shelves()?.isNotEmpty ?? false);
    expect(names(), ['Saga']);
    expect(shelves(), ['Saga']);
    c.read(desktopSeriesProvider.notifier).open('s1');

    await mac.removeFolder('/lib');
    await settle(() => shelves()?.isEmpty ?? false);
    expect(names(), isEmpty);
    expect(shelves(), isEmpty);
    expect(c.read(desktopSeriesProvider), isNull);

    // Added again, they're back before the scan is done.
    mac.push(macStatus(folders: [_folder]));
    await settle(() => shelves()?.isNotEmpty ?? false);
    expect(shelves(), ['Saga']);
  });
}
