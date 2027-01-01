// Times LCS's window with 10,000 series and 200,000 comics, all of them made up:
// opening Series, and each letter typed in its search. It is left out of the
// everyday run, because it takes about half a minute:
//
//   flutter test --dart-define=LARGE=true test/mac/large_library_test.dart
//
// The numbers are for this machine and a debug build, which is slower than the
// app itself; compare them with a run before a change.
import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/library_provider.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/mirror_provider.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/series_selection.dart';
import 'package:comic_reader_app/screens/library_screen.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/services/mirror/mirror_database.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens/mac_first_run_fakes.dart';
import '../widgets/desktop_series_detail_test.dart' as d;

const _large = bool.fromEnvironment('LARGE');
const _seriesCount = 10000, _each = 20;

class _Net extends ConnectivityNotifier {
  @override
  bool build() => true;
}

class _Mac extends MacServerNotifier {
  @override
  MacServerStatus? build() => macStatus();
}

const _first = ['Iron', 'Silver', 'Night', 'Star', 'Ghost', 'Red', 'Lost', //
  'Winter', 'Thunder', 'Paper'];
const _second = ['Harbor', 'Riders', 'Detective', 'Garden', 'Machine', //
  'Hunters', 'Kingdom', 'Letters', 'Signal', 'Parade'];
const _people = ['Ada Moreno', 'Ben Okafor', 'Chloé Marchand', 'Dan Whitlock', //
  'Emi Tanaka', 'Farid Nasser', 'Greta Holm', 'Hugo Alvarez'];

Future<void> _fill(MirrorDatabase db) => db.transaction(() async {
      for (var s = 0; s < _seriesCount; s++) {
        final name = '${_first[s % 10]} ${_second[s ~/ 10 % 10]} ${s ~/ 100}';
        await db.customStatement(
            'INSERT INTO series_rows (id, updated_at, payload) VALUES (?, ?, ?)', [
          's$s', '2026-12-01T00:00:00Z', //
          jsonEncode({
            'id': 's$s', 'name': name, 'folder_path': '/c/$name', //
            'cover_url': '', 'issue_count': _each,
            'publisher': 'Publisher ${s % 40}', 'year': 1960 + s % 60,
            'writer': _people[s % 8], 'penciller': _people[s ~/ 8 % 8],
            'genres': ['Adventure', if (s.isEven) 'Mystery'],
            'created_at': '2026-01-01T00:00:00Z',
            'updated_at': '2026-12-01T00:00:00Z',
            'description': 'A long made up description. ' * 12,
          }),
        ]);
      }
      // The issues in one statement: what is measured is reading them.
      await db.customStatement('''
        WITH RECURSIVE n(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM n
          WHERE x + 1 < ${_seriesCount * _each})
        INSERT INTO issue_rows (id, series_id, position, payload)
        SELECT 's' || (x / $_each) || '-' || (x % $_each), 's' || (x / $_each),
          x % $_each, json_object(
            'id', 's' || (x / $_each) || '-' || (x % $_each),
            'name', 'Comic ' || printf('%03d', x % $_each + 1) || ' (Digital).cbz',
            'number', '' || (x % $_each + 1), 'title', 'The Tale of Night ' || x,
            'writer', 'Ada Moreno, Ben Okafor', 'penciller', 'Emi Tanaka',
            'cover_url', '', 'file_size', 40000000, 'cover_date', '2016-05')
        FROM n''');
      await db.customStatement('''
        INSERT INTO progress_rows (comic_id, current_page, total_pages, updated_at)
        SELECT id, 24, 24, '2026-11-01T00:00:00Z' FROM issue_rows
        WHERE substr(series_id, 2) % 5 = 0''');
      await db.setSyncState('last_server_time', '1');
    });

void main() {
  if (_large) {
    LiveTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
        LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  }
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  testWidgets('10,000 series and 200,000 comics', (t) async {
    t.view.physicalSize = const Size(1280, 860);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // In a file and off the UI isolate, as in the app.
    final dir = Directory.systemTemp.createTempSync('large_library');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = MirrorDatabase(
        NativeDatabase.createInBackground(File('${dir.path}/mirror.sqlite')));
    await t.runAsync(() => _fill(db));
    final overrides = await d.detailOverrides(d.series(d.threeIssues),
        lists: false,
        extra: [
          connectivityProvider.overrideWith(_Net.new),
          isCustomSourceProvider.overrideWithValue(true),
          macServerProvider.overrideWith(_Mac.new),
          macNoFoldersProvider.overrideWithValue(false),
          syncEngineProvider.overrideWithValue(null),
          mirrorDbProvider.overrideWithValue(db),
        ]);

    /// Real time until [done] is so and on screen.
    Future<int> time(void Function() start, bool Function() done) async {
      final all = Stopwatch()..start();
      start();
      while (!done()) {
        if (all.elapsed > const Duration(seconds: 60)) fail('never done');
        await t.pump();
      }
      await t.pump();
      return all.elapsedMilliseconds;
    }

    late ProviderContainer c;
    final app = ProviderScope(
      retry: (_, _) => null,
      overrides: overrides.cast(),
      child: const MaterialApp(home: LibraryScreen()),
    );
    await t.pumpWidget(const SizedBox());
    final sw = Stopwatch()..start();
    await t.pumpWidget(app);
    c = ProviderScope.containerOf(t.element(find.byType(LibraryScreen)));
    c.read(navigationProvider.notifier).go(NavDestination.library);
    await time(() {}, () => c.read(shelfSeriesProvider)?.length == _seriesCount);
    debugPrint('LCS just started, until Series is on screen: ${sw.elapsedMilliseconds} ms');

    // Each with a frame, which a debug build takes most of. One of them also
    // waits for the issues of every comic to be read.
    Future<void> type(String text, int found) async {
      final took = await time(
          () => t.testTextInput.enterText(text),
          () =>
              c.read(libraryFilterProvider).query == text &&
              !c.read(libraryProvider).isLoading &&
              c.read(shelfSeriesProvider)?.length == found);
      debugPrint('typing "$text": $took ms, $found series');
    }

    await t.showKeyboard(find.byType(EditableText).first);
    const all = _seriesCount;
    // The people of a comic count too, so Greta Holm and Emi Tanaka's are here.
    await type('g', 5586);
    await type('gh', all ~/ 5); // Night and Ghost
    for (final text in ['gho', 'ghos', 'ghost']) {
      await type(text, all ~/ 10);
    }
    await type('ghost ga', all ~/ 100);
    await type('ghost garden', all ~/ 100);
    await type('ghost garden 7', all ~/ 100);
    await type('moreno', all);
    await type('tale of night 77', 101);
    await type('gohst gardne', all ~/ 100);
    await type('', all);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));

    // The search alone, without the covers a debug build is slow to draw: this
    // is what grows with the library.
    await t.runAsync(() async {
      final c = ProviderContainer(
          retry: (_, _) => null, overrides: overrides.cast());
      // The sidebar has the library by the time Series is opened.
      c.listen(mirrorLibraryProvider, (_, _) {});
      await c.read(mirrorLibraryProvider.future);
      final opening = Stopwatch()..start();
      c.listen(libraryProvider, (_, _) {});
      await c.read(libraryProvider.future);
      debugPrint('Series, once the library is read: '
          '${opening.elapsedMilliseconds} ms');
      final search = c.read(libraryFilterProvider.notifier);
      Future<int> ready(String text, bool Function() done) async {
        final sw = Stopwatch()..start();
        search.setQuery(text);
        while (c.read(libraryProvider).isLoading || !done()) {
          await Future<void>.delayed(Duration.zero);
          if (sw.elapsed > const Duration(seconds: 30)) fail('"$text" never done');
        }
        return sw.elapsedMilliseconds;
      }

      await ready('tale of night 77',
          () => c.read(libraryProvider).value?.length == 101);
      var slowest = 0;
      for (final text in [
        for (var i = 1; i <= 'ghost garden 7'.length; i++)
          'ghost garden 7'.substring(0, i),
        'm', 'mo', 'moreno', 'tale of night 77', 'gohst gardne', 'zzzz', '', //
      ]) {
        final took = await ready(text, () => true);
        debugPrint('search "$text": $took ms');
        if (took > slowest) slowest = took;
      }
      debugPrint('search, the slowest: $slowest ms');
      expect(slowest, lessThan(100));
      c.dispose();
      await db.close();
    });
  }, skip: !_large, timeout: const Timeout(Duration(minutes: 5)));
}
