import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/collection.dart';
import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/providers/collection_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_history_provider.dart';
import 'package:comic_reader_app/providers/mac_library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Collections extends CollectionsNotifier {
  @override
  Future<List<Collection>> build() async =>
      [Collection(id: 7, name: 'x', createdAt: DateTime(0), updatedAt: DateTime(0))];
}

class _Hidden extends Notifier<Set<NavDestination>> {
  @override
  Set<NavDestination> build() => const {};
  void hide(NavDestination d) => state = {d};
}

final _hidden =
    NotifierProvider<_Hidden, Set<NavDestination>>(_Hidden.new);

void main() {
  late ProviderContainer c;
  setUp(() async {
    isMac = true;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      hiddenDestinationsProvider.overrideWith((ref) => ref.watch(_hidden)),
      macNoFoldersProvider.overrideWithValue(false),
      collectionsProvider.overrideWith(_Collections.new),
      smartFilterListProvider.overrideWith((ref) async => const []),
      allSeriesProvider.overrideWithValue([
        for (final id in ['a', 'b'])
          Series.fromJson({'id': id, 'name': id, 'cover_url': ''}),
      ]),
    ]);
    c.listen(macHistoryProvider, (_, _) {});
    c.listen(smartFilterListProvider, (_, _) {}); // as the sidebar does
    await c.read(collectionsProvider.future);
    await c.read(smartFilterListProvider.future);
  });
  tearDown(() {
    c.dispose();
    isMac = false;
  });

  // Listeners hear of a run of changes once, after it.
  Future<void> then() => Future<void>.delayed(Duration.zero);
  void page(NavDestination d) => c.read(navigationProvider.notifier).go(d);
  void series(String? id) => id == null
      ? c.read(desktopSeriesProvider.notifier).close()
      : c.read(desktopSeriesProvider.notifier).open(id);
  LibraryFilterNotifier filters() => c.read(libraryFilterProvider.notifier);
  MacHistoryNotifier history() => c.read(macHistoryProvider.notifier);
  int backs() => c.read(macHistoryProvider).back.length;
  int forwards() => c.read(macHistoryProvider).forward.length;

  test('one click that changes several things is one step', () async {
    page(NavDestination.library);
    filters().setStatus('all');
    series('a');
    await then();
    expect(backs(), 1);
    history().back();
    expect(c.read(navigationProvider), NavDestination.server);
    await then();
    expect((backs(), forwards()), (0, 1));
    history().forward();
    await then();
    expect(c.read(desktopSeriesProvider), 'a');
    expect((backs(), forwards()), (1, 0));
  });

  test('back from a link brings the series and the old filters back', () async {
    page(NavDestination.library);
    filters()
      ..setStatus('unread')
      ..setQuery('moth')
      ..setSort('year');
    await then();
    series('a');
    await then();
    series(null);
    filters()
      ..setStatus('all')
      ..setQuery('')
      ..setWriter('Tom King');
    await then();
    history().back();
    final f = c.read(libraryFilterProvider);
    expect(c.read(desktopSeriesProvider), 'a');
    expect((f.status, f.query, f.writer, f.sort), ('unread', 'moth', null, 'year'));
    await then();
    history().forward();
    expect(c.read(libraryFilterProvider).writer, 'Tom King');
    expect(c.read(desktopSeriesProvider), isNull);
  });

  test('typing and filtering are no steps of their own', () async {
    page(NavDestination.library);
    await then();
    for (final q in ['s', 'sa', 'sag']) {
      filters().setQuery(q);
      await then();
    }
    filters().setPublisher('DC');
    await then();
    expect(backs(), 1);
    // And going back later finds the shelves as they were left.
    series('a');
    await then();
    history().back();
    expect(c.read(libraryFilterProvider).query, 'sag');
    expect(c.read(libraryFilterProvider).publisher, 'DC');
  });

  test('Esc from a series is a step back, not a new one', () async {
    page(NavDestination.library);
    await then();
    series('a');
    await then();
    series(null);
    await then();
    expect((backs(), forwards()), (1, 1));
    history().back();
    expect(c.read(navigationProvider), NavDestination.server);
  });

  test('going somewhere new forgets forward', () async {
    page(NavDestination.library);
    await then();
    history().back();
    await then();
    page(NavDestination.review);
    await then();
    expect((backs(), forwards()), (1, 0));
  });

  test('places that are gone are passed over', () async {
    page(NavDestination.library);
    series('gone');
    await then();
    c.read(activeCollectionProvider.notifier).select(8); // deleted
    series(null);
    await then();
    c.read(activeCollectionProvider.notifier).select(null);
    c.read(librarySmartFilterProvider.notifier).select(3); // deleted
    await then();
    c.read(librarySmartFilterProvider.notifier).clear();
    page(NavDestination.review);
    await then();
    c.read(_hidden.notifier).hide(NavDestination.review);
    page(NavDestination.library);
    c.read(activeCollectionProvider.notifier).select(7);
    await then();
    expect(backs(), greaterThan(3));
    history().back();
    await then();
    expect(c.read(navigationProvider), NavDestination.server);
    expect(backs(), 0);
    history().forward();
    expect(c.read(activeCollectionProvider), 7);
  });
}
