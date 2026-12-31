import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/library_filter.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => isMac = false);

  Future<ProviderContainer> launch() async {
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider
          .overrideWithValue(await SharedPreferences.getInstance()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  (String, String) sorted(ProviderContainer c) {
    final f = c.read(libraryFilterProvider);
    return (f.sort, f.order);
  }

  test('the Mac opens Series sorted as it was left, with nothing filtered',
      () async {
    isMac = true;
    SharedPreferences.setMockInitialValues({});
    var c = await launch();
    expect(sorted(c), ('name', 'asc'));
    c.read(libraryFilterProvider.notifier)
      ..setSort('recent')
      ..setOrder('desc')
      ..setQuery('saga')
      ..setWriter('Tom King');
    c = await launch();
    expect(sorted(c), ('recent', 'desc'));
    expect(c.read(libraryFilterProvider).narrows, isFalse);
  });

  test('a saved sort that makes no sense is passed over', () async {
    isMac = true;
    SharedPreferences.setMockInitialValues({
      'mac_series_sort': ['recent'],
    });
    expect(sorted(await launch()), ('name', 'asc'));
  });

  test('SpinRack still starts at Name', () async {
    SharedPreferences.setMockInitialValues({
      'mac_series_sort': ['recent', 'desc'],
    });
    final c = await launch();
    expect(sorted(c), ('name', 'asc'));
    c.read(libraryFilterProvider.notifier).setSort('year');
    expect(sorted(await launch()), ('name', 'asc'));
  });

  test('a sort hides nothing; a search or a filter does', () {
    expect(const LibraryFilter(sort: 'year', status: 'unread').narrows, isFalse);
    expect(const LibraryFilter(query: ' ').narrows, isTrue);
    expect(const LibraryFilter(yearMin: 1990).narrows, isTrue);
  });
}
